#include "settingsfile.hpp"

#include <qdatetime.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qloggingcategory.h>
#include <qsavefile.h>
#include <qthread.h>

#include <utility>

#include "util/i18n.hpp"

namespace {

Q_LOGGING_CATEGORY(lcSettingsFile, "caelestia.settings.file", QtInfoMsg)

} // namespace

namespace caelestia::shell::settings {

using Qt::StringLiterals::operator""_s;
using util::i18n::mark;

namespace {

// Max retries for loads which fail due to malformed JSON, e.g. partial writes
constexpr int k_maxLoadRetries = 3;

// caelestia4: as SettingsFile::load reads one
std::optional<QJsonValue> parse(const QByteArray& data) {
    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(data, &error);
    if (error.error != QJsonParseError::NoError)
        return std::nullopt;
    return doc.isObject() ? QJsonValue(doc.object()) : QJsonValue(doc.array());
}

QByteArray contents(const QString& path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

} // namespace

SettingsFile::SettingsFile(bool watch, QString path, QObject* parent)
    : QObject(parent)
    , m_path(std::move(path))
    , m_watcher(watch ? new QFileSystemWatcher(this) : nullptr)
    , m_saveDebounce(new QTimer(this))
    , m_loadDebounce(watch ? new QTimer(this) : nullptr)
    , m_loadRetries(0) {
    m_saveDebounce->setSingleShot(true);
    m_saveDebounce->setInterval(500); // Save at most once every 500ms

    if (!watch)
        return;

    m_loadDebounce->setSingleShot(true);
    m_loadDebounce->setInterval(50); // Coalesce watcher events within 50ms
    QObject::connect(m_loadDebounce, &QTimer::timeout, this, &SettingsFile::onLoadDebounced);

    QObject::connect(m_watcher, &QFileSystemWatcher::fileChanged, this, &SettingsFile::onFileChanged);
    QObject::connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, &SettingsFile::onDirChanged);

    initWatcher();
}

SettingsFile::~SettingsFile() {
    writeNow();
}

std::optional<QJsonValue> SettingsFile::read() const {
    return m_lastData;
}

void SettingsFile::write(const QJsonValue& json) {
    m_pendingWrite = json;
    save();
}

void SettingsFile::onFileChanged() {
    initWatcher(); // Re-add path in case the file was replaced
    scheduleLoad();
}

void SettingsFile::onDirChanged() {
    // Ignore if the file is already watched
    if (m_watcher->files().contains(m_path))
        return;

    initWatcher();

    if (QFile::exists(m_path))
        scheduleLoad();
}

void SettingsFile::initWatcher() {
    if (!m_watcher)
        return;

    const QFileInfo info(m_path);
    const auto dir = info.absolutePath();

    if (QDir(dir).exists() && !m_watcher->directories().contains(dir))
        m_watcher->addPath(dir);

    if (info.exists() && !m_watcher->files().contains(m_path))
        m_watcher->addPath(m_path);
}

void SettingsFile::scheduleLoad() {
    // Ignore if not watching or a load is already pending
    if (!m_loadDebounce || m_loadDebounce->isActive())
        return;

    m_loadRetries = 0;
    m_loadDebounce->start();
}

void SettingsFile::onLoadDebounced() {
    const auto isFinalTry = m_loadRetries >= k_maxLoadRetries;

    if (load(isFinalTry) == LoadResult::ParseError && !isFinalTry) {
        // Likely a partial write, retry after another debounce
        ++m_loadRetries;
        qCDebug(lcSettingsFile, "Retrying load of %s (%d/%d)", qUtf8Printable(m_path), m_loadRetries, k_maxLoadRetries);
        m_loadDebounce->start();
    }
}

SettingsFile::LoadResult SettingsFile::load(bool reportErrors) {
    // caelestia4: also when there is no file yet: one made later is not what the shell started with
    const bool firstLoad = std::exchange(m_firstLoad, false);
    QFile file(m_path);

    if (!file.exists()) {
        if (m_lastData) {
            m_lastData = std::nullopt;
            emit changed();
            return LoadResult::Changed;
        }
        return LoadResult::Unchanged;
    }

    if (!file.open(QIODevice::ReadOnly)) {
        qCWarning(lcSettingsFile, "Failed to open %s for reading: %s", qUtf8Printable(m_path),
            qUtf8Printable(file.errorString()));
        emit readFailed(mark(u"Failed to open: %1"_s, { file.errorString() }));
        return LoadResult::Error;
    }

    auto data = file.readAll();
    file.close();

    // caelestia4: a file that can't be parsed while the shell starts: another program may be in the middle of writing
    // it, so it is read again a few times (later loads retry in onLoadDebounced), then its last good copy is back
    if (firstLoad) {
        for (int i = 0; i < k_maxLoadRetries && !parse(data); ++i) {
            QThread::msleep(50);
            data = contents(m_path);
        }
        if (!parse(data) && restoreGoodCopy())
            return LoadResult::Changed;
    }

    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(data, &error);

    if (error.error != QJsonParseError::NoError) {
        if (reportErrors) {
            qCWarning(lcSettingsFile, "Failed to parse %s as JSON: %s", qUtf8Printable(m_path),
                qUtf8Printable(error.errorString()));
            // caelestia4: the line instead of Qt's own message, which is English in every language. (error.offset
            // counts bytes, so a column would be wrong in a file with other letters than English ones)
            const auto line = data.left(error.offset).count('\n') + 1;
            emit readFailed(mark(u"The file has a mistake on line %1"_s, { QString::number(line) }));
        } else {
            qCDebug(lcSettingsFile, "Failed to parse %s as JSON: %s", qUtf8Printable(m_path),
                qUtf8Printable(error.errorString()));
        }
        return LoadResult::ParseError;
    }

    const auto json = doc.isObject() ? QJsonValue(doc.object()) : QJsonValue(doc.array());

    if (json == m_lastData)
        return LoadResult::Unchanged;

    keepGoodCopy(data);

    // Clear pending write, stuff loaded from file should take precedence
    m_pendingWrite = std::nullopt;

    m_lastData = json;
    emit changed();

    qCDebug(lcSettingsFile) << "Read JSON from" << m_path;
    qCDebug(lcSettingsFile) << " " << json;

    return LoadResult::Changed;
}

void SettingsFile::save() {
    if (!m_pendingWrite)
        return;

    if (m_saveDebounce->isActive()) {
        // Queue save for debounce end
        QObject::connect(m_saveDebounce, &QTimer::timeout, this, &SettingsFile::save,
            // NOLINTNEXTLINE(clang-analyzer-optin.core.EnumCastOutOfRange) ConnectionType is OR-able by design
            static_cast<Qt::ConnectionType>(Qt::UniqueConnection | Qt::SingleShotConnection));
        return;
    }

    // Debounce regardless of whether the save actually succeeded
    m_saveDebounce->start();
    writeNow();
}

void SettingsFile::writeNow() {
    if (!m_pendingWrite)
        return;

    const auto json = *m_pendingWrite;
    const auto data = (json.isObject() ? QJsonDocument(json.toObject()) : QJsonDocument(json.toArray())).toJson();
    m_pendingWrite = std::nullopt;

    const auto dir = QFileInfo(m_path).absolutePath();

    if (!QDir().mkpath(dir)) {
        qCWarning(lcSettingsFile) << "Failed to create dir" << dir;
        emit writeFailed(mark(u"Failed to create parent directory"_s));
        return;
    }

    keepDamaged(); // caelestia4

    // Write atomically
    QSaveFile file(m_path);

    if (!file.open(QIODevice::WriteOnly)) {
        qCWarning(lcSettingsFile, "Failed to open %s for writing: %s", qUtf8Printable(m_path),
            qUtf8Printable(file.errorString()));
        emit writeFailed(mark(u"Failed to open: %1"_s, { file.errorString() }));
        return;
    }

    file.write(data);

    if (!file.commit()) {
        qCWarning(lcSettingsFile, "Failed to write %s: %s", qUtf8Printable(m_path), qUtf8Printable(file.errorString()));
        emit writeFailed(mark(u"Failed to write: %1"_s, { file.errorString() }));
        return;
    }

    m_lastData = json;
    keepGoodCopy(data);
    qCDebug(lcSettingsFile) << "Saved" << m_path;

    initWatcher(); // The file may have just been created, or replaced by the rename
}

// caelestia4: a settings file that is cut short (a crash, a full disk) or has a mistake in it reads as no settings at
// all, and the next change used to write only itself over the user's whole file. Now such a file is copied beside itself
// before anything replaces it, and when it is found damaged while the shell starts, the last copy that could be read
// goes back in its place. The shell does the same for its own JSON files (modules/common/SettingsFile.qml), with the
// copies in the same folder
QString SettingsFile::goodCopyPath() const {
    auto state = qEnvironmentVariable("XDG_STATE_HOME");
    if (state.isEmpty())
        state = QDir::homePath() + u"/.local/state"_s;
    auto name = QFileInfo(m_path).absoluteFilePath();
    return state + u"/caelestia4/settings-copies/"_s + name.replace(u'/', u'%');
}

void SettingsFile::keepGoodCopy(const QByteArray& data) const {
    // What only lives until logout has nothing to go back to
    const auto runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (!runtime.isEmpty() && m_path.startsWith(runtime + u'/'))
        return;

    const auto path = goodCopyPath();
    if (contents(path) == data)
        return;

    QSaveFile file(path);
    if (!QDir().mkpath(QFileInfo(path).absolutePath()) || !file.open(QIODevice::WriteOnly)) {
        qCWarning(lcSettingsFile, "Failed to keep a copy of %s", qUtf8Printable(m_path));
        return;
    }
    file.setPermissions(QFile::permissions(m_path));
    file.write(data);
    if (!file.commit())
        qCWarning(lcSettingsFile, "Failed to keep a copy of %s", qUtf8Printable(m_path));
}

// Copies the file beside itself when it can't be parsed
void SettingsFile::keepDamaged() const {
    const auto data = contents(m_path);
    if (data.isEmpty() || parse(data))
        return;

    const auto base = m_path + u".broken-"_s + QDateTime::currentDateTime().toString(u"yyyyMMdd-hhmmss"_s);
    auto copy = base;
    for (int i = 2; QFile::exists(copy); ++i)
        copy = base + u'-' + QString::number(i);
    if (QFile::copy(m_path, copy))
        qCWarning(lcSettingsFile, "%s can't be parsed: kept as %s", qUtf8Printable(m_path), qUtf8Printable(copy));
    else
        qCWarning(lcSettingsFile, "Failed to keep the damaged %s", qUtf8Printable(m_path));
}

bool SettingsFile::restoreGoodCopy() {
    const auto good = parse(contents(goodCopyPath()));
    if (!good)
        return false;

    m_lastData = good;
    m_pendingWrite = good;
    writeNow(); // keeps the damaged file first
    qCWarning(lcSettingsFile, "%s was damaged: its last good copy is back", qUtf8Printable(m_path));
    emit changed();
    emit readFailed(mark(u"The last good settings are back"_s));
    return true;
}

} // namespace caelestia::shell::settings
