#pragma once

#include <qjsvalue.h>
#include <qlist.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qvariant.h>

#include <atomic>
#include <memory>

class QJSEngine;
class QQmlEngine;
class QFutureWatcherBase;
class QTimer;

namespace caelestia4::native {

// Background and text colour of rectangles in an image file: a bit-exact port of scripts/images/text_color.py
// applied to each crop, without forking magick and python per rect. The file is decoded once on QtConcurrent's
// pool and kept in a small process-wide cache keyed on {canonical path, mtime, size}, because the screen
// translator rewrites its screenshot at the same path every time. Callbacks always run later, on the GUI thread.
class ColourSampler : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool available READ available CONSTANT)

public:
    explicit ColourSampler(QJSEngine* engine, QObject* parent = nullptr);
    ~ColourSampler() override;

    static ColourSampler* create(QQmlEngine* qmlEngine, QJSEngine* jsEngine);

    [[nodiscard]] static bool available();

    // rects: [{x, y, width, height}] in image pixels. callback(ok, results), results index-aligned with rects:
    // {valid, background: "#rrggbb", text: "#rrggbb"}. ok=false when the image cannot be read.
    Q_INVOKABLE void sample(const QString& path, const QVariantList& rects, const QJSValue& callback);

    // How bright a wallpaper is, place by place (services/WallpaperTone.qml): a grid of at most 64 cells along the
    // picture's long side, each with the WCAG relative luminance (0 to 1) of its pixels: their mean, and the 10th and
    // 90th percentile. callback(ok, {width, height, cols, rows, mean, low, high}): width and height are the picture's
    // size the right way up, the lists go row by row. ok=false, and an empty object, when it cannot be read. Unlike
    // sample() this reads the picture as the wallpaper is drawn: turned as its EXIF says, transparency on black.
    Q_INVOKABLE void toneGrid(const QString& path, const QJSValue& callback);

private:
    QJSEngine* m_engine;
    // Shared with the workers, so a sample still running when this object goes away stops at the next row
    std::shared_ptr<std::atomic_bool> m_cancelled;
    QTimer* m_idleTimer;
    QList<QFutureWatcherBase*> m_watchers;
};

} // namespace caelestia4::native
