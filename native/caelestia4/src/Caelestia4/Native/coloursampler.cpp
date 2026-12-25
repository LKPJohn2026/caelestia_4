#include "coloursampler.hpp"

#include <qdatetime.h>
#include <qelapsedtimer.h>
#include <qfileinfo.h>
#include <qfuturewatcher.h>
#include <qhash.h>
#include <qimage.h>
#include <qimagereader.h>
#include <qjsengine.h>
#include <qloggingcategory.h>
#include <qmutex.h>
#include <qqmlengine.h>
#include <qrect.h>
#include <qsize.h>
#include <qtconcurrentrun.h>
#include <qtimer.h>
#include <qwaitcondition.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <utility>
#include <vector>

namespace caelestia4::native {

Q_LOGGING_CATEGORY(lcColourSampler, "caelestia4.native.coloursampler", QtWarningMsg)

namespace {

constexpr int k_cacheSize = 2;
constexpr qint64 k_idleMs = 30000;
constexpr int k_toneCells = 64;
constexpr int k_toneSide = 512; // pixels the long side is read at: 8 for each cell
constexpr size_t k_toneCacheSize = 8;
// Keeps x + width inside int for QRect; far beyond any image QImageReader would decode
constexpr double k_coordLimit = 1073741824.0; // 2^30

struct SampleRect {
    bool valid = false;
    QRect rect;
};

struct RectColours {
    bool valid = false;
    std::array<int, 3> background{};
    std::array<int, 3> text{};
};

struct SampleResult {
    bool ok = false;
    std::vector<RectColours> rects;
};

struct ToneGrid {
    bool ok = false;
    QSize size; // of the whole picture, the right way up
    int cols = 0;
    int rows = 0;
    std::vector<double> mean;
    std::vector<double> low;
    std::vector<double> high;
};

struct CacheKey {
    QString path;
    qint64 mtime = 0;
    qint64 size = 0;

    bool operator==(const CacheKey& other) const = default;
};

size_t qHash(const CacheKey& key, size_t seed = 0) {
    return qHashMulti(seed, key.path, key.mtime, key.size);
}

CacheKey keyFor(const QString& path) {
    const QFileInfo info(path);
    if (!info.isFile())
        return {};
    return { .path = info.canonicalFilePath(), .mtime = info.lastModified().toMSecsSinceEpoch(), .size = info.size() };
}

// cv2.imdecode(IMREAD_COLOR) semantics, which text_color.py sees: alpha dropped without blending (never through a
// premultiplied format), palette and grey expanded to RGB, 16-bit channels reduced by dropping the low byte (libpng's
// png_set_strip_16). EXIF orientation is not applied, matching the renderer and magick's crop. Returns ARGB32 with
// straight RGB, or a null image.
QImage decode(const QString& path) {
    QImageReader reader(path);
    reader.setAutoTransform(false);
    const QImage raw = reader.read();
    if (raw.isNull()) {
        qCDebug(lcColourSampler) << "cannot decode" << path << reader.errorString();
        return {};
    }
    qCDebug(lcColourSampler) << "decoded" << path << raw.size() << raw.format();

    if (raw.depth() <= 32 && raw.format() != QImage::Format_Grayscale16)
        return raw.convertToFormat(QImage::Format_ARGB32);

    // Qt rounds when it narrows 16-bit channels; libpng truncates
    const QImage wide = raw.convertToFormat(QImage::Format_RGBA64);
    QImage out(wide.size(), QImage::Format_ARGB32);
    if (out.isNull())
        return {};
    for (int y = 0; y < wide.height(); ++y) {
        const auto* src = reinterpret_cast<const QRgba64*>(wide.constScanLine(y));
        auto* dst = reinterpret_cast<QRgb*>(out.scanLine(y));
        for (int x = 0; x < wide.width(); ++x)
            dst[x] = qRgb(src[x].red() / 256, src[x].green() / 256, src[x].blue() / 256);
    }
    return out;
}

// Process-wide: every engine (and every concurrent sample) shares the decoded images. A decode in flight is
// shared too, so N samples of a file that is not cached yet decode it once.
class ImageCache {
public:
    static ImageCache& instance() {
        static ImageCache s_cache;
        return s_cache;
    }

    QImage acquire(const QString& path) {
        const CacheKey key = keyFor(path);
        if (key.path.isEmpty())
            return {};

        QMutexLocker lock(&m_mutex);
        for (auto it = m_entries.begin(); it != m_entries.end(); ++it) {
            if (it->key == key) {
                it->lastUse.start();
                // most recent first
                std::rotate(m_entries.begin(), it, it + 1);
                return m_entries.front().image;
            }
        }
        if (const auto pending = m_pending.value(key)) {
            while (!pending->done)
                m_cond.wait(&m_mutex);
            return pending->image;
        }

        const auto pending = std::make_shared<Pending>();
        m_pending.insert(key, pending);
        lock.unlock();

        QImage image = decode(path);
        // Rewritten while it was being read: hand the pixels to the callers that asked, but do not cache them under
        // a key that no longer describes the file
        const bool unchanged = keyFor(path) == key;

        lock.relock();
        m_pending.remove(key);
        pending->image = image;
        pending->done = true;
        if (!image.isNull() && unchanged) {
            Entry entry{ .key = key, .image = image, .lastUse = {} };
            entry.lastUse.start();
            m_entries.insert(m_entries.begin(), std::move(entry));
            if (m_entries.size() > k_cacheSize)
                m_entries.resize(k_cacheSize);
        }
        m_cond.wakeAll();
        return image;
    }

    // Returns how long until the next remaining entry goes idle, or -1 when nothing is left
    qint64 dropIdle(qint64 idleMs) {
        const QMutexLocker lock(&m_mutex);
        std::erase_if(m_entries, [idleMs](const Entry& e) {
            return e.lastUse.hasExpired(idleMs);
        });
        qint64 remaining = -1;
        for (const auto& e : m_entries) {
            const qint64 left = std::max<qint64>(idleMs - e.lastUse.elapsed(), 1);
            remaining = remaining < 0 ? left : std::min(remaining, left);
        }
        return remaining;
    }

private:
    struct Entry {
        CacheKey key;
        QImage image;
        QElapsedTimer lastUse;
    };

    struct Pending {
        bool done = false;
        QImage image;
    };

    QMutex m_mutex;
    QWaitCondition m_cond;
    std::vector<Entry> m_entries;
    QHash<CacheKey, std::shared_ptr<Pending>> m_pending;
};

// np.median(...).astype(int) of non-negative ints: the mean of the middle two, truncated
int medianOfCounts(const std::array<qint64, 256>& counts, qint64 total) {
    const qint64 lowRank = (total - 1) / 2;
    const qint64 highRank = total / 2;
    int low = -1;
    qint64 seen = 0;
    for (int v = 0; v < 256; ++v) {
        seen += counts[static_cast<size_t>(v)];
        if (low < 0 && seen > lowRank)
            low = v;
        if (seen > highRank)
            return (low + v) / 2;
    }
    return 255;
}

int medianOf4(std::array<int, 4> v) {
    std::ranges::sort(v);
    return (v[1] + v[2]) / 2;
}

// np.percentile(d, 95) (method "linear": index (n-1)*0.95 and numpy's _lerp) over d = sqrt(sq), turned back into
// an integer test: the smallest squared distance whose sqrt reaches the threshold (sqrt is monotonic), so that
// sq >= result is exactly d >= threshold. Reorders sq.
std::uint32_t thresholdSq(std::vector<std::uint32_t>& sq) {
    const size_t n = sq.size();
    const double index = static_cast<double>(n - 1) * 0.95;
    const auto lo = static_cast<size_t>(std::floor(index));
    const size_t hi = std::min(lo + 1, n - 1);
    const double t = index - static_cast<double>(lo);
    const auto loIt = sq.begin() + static_cast<std::ptrdiff_t>(lo);
    std::ranges::nth_element(sq, loIt);
    const std::uint32_t loSq = *loIt;
    const std::uint32_t hiSq = hi == lo ? loSq : *std::min_element(loIt + 1, sq.end());
    const double a = std::sqrt(static_cast<double>(loSq));
    const double b = std::sqrt(static_cast<double>(hiSq));
    const double diff = b - a;
    const double threshold = t >= 0.5 ? b - diff * (1 - t) : a + diff * t;

    auto minSq = static_cast<std::uint32_t>(std::max(0.0, std::ceil(threshold * threshold)));
    while (minSq > 0 && std::sqrt(static_cast<double>(minSq - 1)) >= threshold)
        --minSq;
    while (std::sqrt(static_cast<double>(minSq)) < threshold)
        ++minSq;
    return minSq;
}

// text_color.py on the crop r (already inside the image). Returns false when cancelled.
bool sampleRect(const QImage& image, const QRect& r, const std::atomic_bool& cancelled, RectColours& out) {
    const int w = r.width();
    const int h = r.height();
    const auto row = [&](int y) {
        return reinterpret_cast<const QRgb*>(image.constScanLine(r.y() + y)) + r.x();
    };
    // 1. background: per-channel median of the four corners
    const QRgb tl = row(0)[0];
    const QRgb tr = row(0)[w - 1];
    const QRgb bl = row(h - 1)[0];
    const QRgb br = row(h - 1)[w - 1];
    const std::array<int, 3> bg = { medianOf4({ qRed(tl), qRed(tr), qRed(bl), qRed(br) }),
        medianOf4({ qGreen(tl), qGreen(tr), qGreen(bl), qGreen(br) }),
        medianOf4({ qBlue(tl), qBlue(tr), qBlue(bl), qBlue(br) }) };

    const auto distanceSq = [&bg](QRgb p) {
        const int dr = qRed(p) - bg[0];
        const int dg = qGreen(p) - bg[1];
        const int db = qBlue(p) - bg[2];
        return static_cast<std::uint32_t>(dr * dr + dg * dg + db * db);
    };

    // 2. squared distances: integers, so the order matches numpy's sqrt'ed float64 values exactly
    const auto n = static_cast<size_t>(w) * static_cast<size_t>(h);
    std::vector<std::uint32_t> sq(n);
    size_t i = 0;
    for (int y = 0; y < h; ++y) {
        if (cancelled.load(std::memory_order_relaxed))
            return false;
        const QRgb* line = row(y);
        for (int x = 0; x < w; ++x)
            sq[i++] = distanceSq(line[x]);
    }

    const std::uint32_t minSq = thresholdSq(sq);

    // 4. text: per-channel median of the pixels at or past the threshold, white when there are none
    std::array<std::array<qint64, 256>, 3> counts{};
    qint64 total = 0;
    for (int y = 0; y < h; ++y) {
        if (cancelled.load(std::memory_order_relaxed))
            return false;
        const QRgb* line = row(y);
        for (int x = 0; x < w; ++x) {
            const QRgb p = line[x];
            if (distanceSq(p) < minSq)
                continue;
            ++counts[0][static_cast<size_t>(qRed(p))];
            ++counts[1][static_cast<size_t>(qGreen(p))];
            ++counts[2][static_cast<size_t>(qBlue(p))];
            ++total;
        }
    }

    out.valid = true;
    out.background = bg;
    for (size_t c = 0; c < 3; ++c)
        out.text[c] = total == 0 ? 255 : medianOfCounts(counts[c], total);
    return true;
}

SampleResult run(
    const QString& path, const std::vector<SampleRect>& rects, const std::shared_ptr<std::atomic_bool>& cancelled) {
    SampleResult result;
    result.rects.resize(rects.size());
    if (cancelled->load())
        return result;

    const QImage image = ImageCache::instance().acquire(path);
    if (image.isNull())
        return result;
    result.ok = true;

    const QRect bounds = image.rect();
    for (size_t i = 0; i < rects.size(); ++i) {
        if (!rects[i].valid)
            continue;
        // magick -crop clamps to the image the same way; a rect that misses it would be a 1x1 "missed" image
        const QRect r = rects[i].rect.intersected(bounds);
        if (r.isEmpty())
            continue;
        if (!sampleRect(image, r, *cancelled, result.rects[i]))
            break;
    }
    return result;
}

// The picture as the wallpaper is drawn, small: turned as EXIF says (sample() leaves that out on purpose) and with
// transparent pixels on black, which is what premultiplied colours are. fullSize: its own size, the right way up.
QImage decodeForTone(const QString& path, QSize& fullSize) {
    QImageReader reader(path);
    reader.setAutoTransform(true);

    // The reader scales before it turns the picture, so this is the size as stored; not every format tells it
    const QSize stored = reader.size();
    const bool turned = reader.transformation().testFlag(QImageIOHandler::TransformationRotate90);
    const auto small = [](const QSize& size) {
        return size.scaled(k_toneSide, k_toneSide, Qt::KeepAspectRatio).expandedTo(QSize(1, 1));
    };
    if (stored.isValid() && std::max(stored.width(), stored.height()) > k_toneSide)
        reader.setScaledSize(small(stored));

    QImage image = reader.read();
    if (image.isNull()) {
        qCDebug(lcColourSampler) << "cannot decode for its tones" << path << reader.errorString();
        return {};
    }
    qCDebug(lcColourSampler) << "decoded for its tones" << path << stored << image.size();

    if (stored.isValid()) {
        fullSize = turned ? stored.transposed() : stored;
    } else {
        fullSize = image.size();
        if (std::max(image.width(), image.height()) > k_toneSide)
            image = image.scaled(small(fullSize), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    }
    return image.convertToFormat(QImage::Format_ARGB32_Premultiplied);
}

// sRGB's transfer curve (WCAG 2's relative luminance), for each 8-bit value
const std::array<double, 256>& linearValues() {
    static const std::array<double, 256> s_values = [] {
        std::array<double, 256> values{};
        for (size_t i = 0; i < values.size(); ++i) {
            const double v = static_cast<double>(i) / 255.0;
            values[i] = v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4);
        }
        return values;
    }();
    return s_values;
}

ToneGrid readToneGrid(const QString& path, const std::atomic_bool& cancelled) {
    ToneGrid grid;
    const QImage image = decodeForTone(path, grid.size);
    if (image.isNull())
        return grid;

    const int w = image.width();
    const int h = image.height();
    const int longSide = std::max(w, h);
    const int cells = std::min(k_toneCells, longSide);
    const auto cellsFor = [cells, longSide](int side) {
        return std::max(1, static_cast<int>(std::lround(static_cast<double>(cells) * side / longSide)));
    };
    grid.cols = cellsFor(w);
    grid.rows = cellsFor(h);

    const auto& linear = linearValues();
    const auto value = [&linear](int channel) {
        return linear[static_cast<size_t>(channel)];
    };
    std::vector<double> pixels;
    for (int row = 0; row < grid.rows; ++row) {
        if (cancelled.load(std::memory_order_relaxed))
            return grid;
        const int top = row * h / grid.rows;
        const int bottom = (row + 1) * h / grid.rows;
        for (int col = 0; col < grid.cols; ++col) {
            const int left = col * w / grid.cols;
            const int right = (col + 1) * w / grid.cols;
            pixels.clear();
            double sum = 0;
            for (int y = top; y < bottom; ++y) {
                const auto* line = reinterpret_cast<const QRgb*>(image.constScanLine(y));
                for (int x = left; x < right; ++x) {
                    const QRgb p = line[x];
                    pixels.push_back(0.2126 * value(qRed(p)) + 0.7152 * value(qGreen(p)) + 0.0722 * value(qBlue(p)));
                    sum += pixels.back();
                }
            }
            std::ranges::sort(pixels);
            const auto percentile = [&pixels](double p) {
                return pixels[static_cast<size_t>(std::lround(p * static_cast<double>(pixels.size() - 1)))];
            };
            grid.mean.push_back(sum / static_cast<double>(pixels.size()));
            grid.low.push_back(percentile(0.1));
            grid.high.push_back(percentile(0.9));
        }
    }
    grid.ok = true;
    return grid;
}

// The last few grids (a few tens of KB each), process-wide and by {path, mtime, size} like the images above: a wallpaper
// asked for again, at every lock say, costs a look at its file, and one rewritten in place is read again. Two workers
// that miss the same file both read it, which only wastes the second read: WallpaperTone.qml doesn't ask twice.
class ToneCache {
public:
    static ToneCache& instance() {
        static ToneCache s_cache;
        return s_cache;
    }

    ToneGrid acquire(const QString& path, const std::atomic_bool& cancelled) {
        const CacheKey key = keyFor(path);
        if (key.path.isEmpty())
            return {};
        {
            const QMutexLocker lock(&m_mutex);
            const auto it = std::ranges::find(m_entries, key, &Entry::key);
            if (it != m_entries.end()) {
                std::rotate(m_entries.begin(), it, it + 1); // most recent first
                return m_entries.front().grid;
            }
        }

        ToneGrid grid = readToneGrid(path, cancelled);
        // Rewritten while it was being read: not under a key that no longer describes the file
        if (!grid.ok || keyFor(path) != key)
            return grid;
        const QMutexLocker lock(&m_mutex);
        m_entries.insert(m_entries.begin(), Entry{ .key = key, .grid = grid });
        if (m_entries.size() > k_toneCacheSize)
            m_entries.resize(k_toneCacheSize);
        return grid;
    }

private:
    struct Entry {
        CacheKey key;
        ToneGrid grid;
    };

    QMutex m_mutex;
    std::vector<Entry> m_entries;
};

ToneGrid runTone(const QString& path, const std::shared_ptr<std::atomic_bool>& cancelled) {
    return cancelled->load() ? ToneGrid{} : ToneCache::instance().acquire(path, *cancelled);
}

// One rect from QML. magick's geometry parsing is the reference: x and y truncate toward zero, width and height
// round half up. Non-finite values or a size that rounds to <= 0 are invalid; magick would read a 0 width as
// "the full width" and reject a negative one.
SampleRect parseRect(const QVariant& value) {
    const QVariantMap map = value.toMap();
    std::array<double, 4> v{};
    const std::array<QString, 4> keys = { QStringLiteral("x"), QStringLiteral("y"), QStringLiteral("width"),
        QStringLiteral("height") };
    for (size_t i = 0; i < 4; ++i) {
        const auto it = map.constFind(keys[i]);
        if (it == map.constEnd())
            return {};
        bool ok = false;
        v[i] = it->toDouble(&ok);
        if (!ok || !std::isfinite(v[i]))
            return {};
    }
    const auto clampCoord = [](double d) {
        return static_cast<int>(std::clamp(d, -k_coordLimit, k_coordLimit));
    };
    const int x = clampCoord(std::trunc(v[0]));
    const int y = clampCoord(std::trunc(v[1]));
    const int w = clampCoord(std::floor(v[2] + 0.5));
    const int h = clampCoord(std::floor(v[3] + 0.5));
    if (w <= 0 || h <= 0)
        return {};
    return { .valid = true, .rect = QRect(x, y, w, h) };
}

QString hex(const std::array<int, 3>& rgb) {
    return QString::asprintf("#%02x%02x%02x", rgb[0], rgb[1], rgb[2]);
}

} // namespace

ColourSampler::ColourSampler(QJSEngine* engine, QObject* parent)
    : QObject(parent)
    , m_engine(engine)
    , m_cancelled(std::make_shared<std::atomic_bool>(false))
    , m_idleTimer(new QTimer(this)) {
    // Decoded images are dropped once nobody has sampled them for a while (a screenshot is about 15 MB as ARGB32)
    m_idleTimer->setSingleShot(true);
    // caelestia4: a coarse timer may fire a few hundred ms early, before the entry counts as idle; precise keeps the
    // drop on time, and the re-arm below still guarantees it happens whatever the timer accuracy
    m_idleTimer->setTimerType(Qt::PreciseTimer);
    m_idleTimer->setInterval(static_cast<int>(k_idleMs));
    connect(m_idleTimer, &QTimer::timeout, this, [this] {
        // Anything still cached was used more recently than the timeout implies (early fire, or another engine's
        // sampler touched it): try again once the next entry would be idle, so nothing is pinned until the next sample
        const qint64 remaining = ImageCache::instance().dropIdle(k_idleMs);
        if (remaining > 0)
            m_idleTimer->start(static_cast<int>(remaining));
    });
}

ColourSampler::~ColourSampler() {
    // Running samples stop at their next row; wait so no worker outlives the engine it was started for
    m_cancelled->store(true);
    for (auto* watcher : std::as_const(m_watchers)) {
        watcher->disconnect(this);
        watcher->waitForFinished();
    }
}

ColourSampler* ColourSampler::create(QQmlEngine* qmlEngine, QJSEngine* jsEngine) {
    Q_UNUSED(qmlEngine)
    return new ColourSampler(jsEngine);
}

bool ColourSampler::available() {
    return true;
}

void ColourSampler::sample(const QString& path, const QVariantList& rects, const QJSValue& callback) {
    // Inputs are copied here, on the GUI thread; the worker never reads this object
    std::vector<SampleRect> parsed;
    parsed.reserve(static_cast<size_t>(rects.size()));
    for (const auto& r : rects)
        parsed.push_back(parseRect(r));

    auto* watcher = new QFutureWatcher<SampleResult>(this);
    m_watchers.append(watcher);
    // QFutureWatcher reports through posted events, so the callback never runs inside sample()
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, callback] {
        m_watchers.removeOne(watcher);
        watcher->deleteLater();
        const SampleResult result = watcher->result();
        m_idleTimer->start(static_cast<int>(k_idleMs));
        if (!m_engine || !callback.isCallable())
            return;

        QJSValue list = m_engine->newArray(static_cast<uint>(result.rects.size()));
        for (size_t i = 0; i < result.rects.size(); ++i) {
            const RectColours& rc = result.rects[i];
            QJSValue obj = m_engine->newObject();
            obj.setProperty(QStringLiteral("valid"), rc.valid);
            obj.setProperty(QStringLiteral("background"), rc.valid ? hex(rc.background) : QString());
            obj.setProperty(QStringLiteral("text"), rc.valid ? hex(rc.text) : QString());
            list.setProperty(static_cast<quint32>(i), obj);
        }
        const auto ret = callback.call({ QJSValue(result.ok), list });
        if (ret.isError())
            qCWarning(lcColourSampler) << "callback threw:" << ret.toString();
    });
    watcher->setFuture(QtConcurrent::run(&run, path, std::move(parsed), m_cancelled));
}

void ColourSampler::toneGrid(const QString& path, const QJSValue& callback) {
    auto* watcher = new QFutureWatcher<ToneGrid>(this);
    m_watchers.append(watcher);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, callback] {
        m_watchers.removeOne(watcher);
        watcher->deleteLater();
        const ToneGrid grid = watcher->result();
        if (!m_engine || !callback.isCallable())
            return;

        QJSValue obj = m_engine->newObject();
        if (grid.ok) {
            const auto list = [this](const std::vector<double>& values) {
                QJSValue array = m_engine->newArray(static_cast<uint>(values.size()));
                for (size_t i = 0; i < values.size(); ++i)
                    array.setProperty(static_cast<quint32>(i), values[i]);
                return array;
            };
            obj.setProperty(QStringLiteral("width"), grid.size.width());
            obj.setProperty(QStringLiteral("height"), grid.size.height());
            obj.setProperty(QStringLiteral("cols"), grid.cols);
            obj.setProperty(QStringLiteral("rows"), grid.rows);
            obj.setProperty(QStringLiteral("mean"), list(grid.mean));
            obj.setProperty(QStringLiteral("low"), list(grid.low));
            obj.setProperty(QStringLiteral("high"), list(grid.high));
        }
        const auto ret = callback.call({ QJSValue(grid.ok), obj });
        if (ret.isError())
            qCWarning(lcColourSampler) << "callback threw:" << ret.toString();
    });
    watcher->setFuture(QtConcurrent::run(&runTone, path, m_cancelled));
}

} // namespace caelestia4::native
