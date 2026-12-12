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

private:
    QJSEngine* m_engine;
    // Shared with the workers, so a sample still running when this object goes away stops at the next row
    std::shared_ptr<std::atomic_bool> m_cancelled;
    QTimer* m_idleTimer;
    QList<QFutureWatcherBase*> m_watchers;
};

} // namespace caelestia4::native
