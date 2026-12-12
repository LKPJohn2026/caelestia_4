#pragma once

#include <qcolor.h>
#include <qlist.h>
#include <qobject.h>
#include <qqmlengine.h>

namespace caelestia::shell::blobs {

class BlobShape;
class BlobInvertedRect;

class BlobGroup : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal smoothing READ smoothing WRITE setSmoothing NOTIFY smoothingChanged)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged)
    Q_PROPERTY(bool cornerFill READ cornerFill WRITE setCornerFill NOTIFY cornerFillChanged)
    // caelestia4: SDF drop shadow drawn by the blob shader (replaces a layer + MultiEffect shadow). Transparent (the
    // default) means no shadow, and then nothing changes for the group.
    Q_PROPERTY(QColor shadowColor READ shadowColor WRITE setShadowColor NOTIFY shadowColorChanged)
    Q_PROPERTY(qreal shadowSize READ shadowSize WRITE setShadowSize NOTIFY shadowSizeChanged)

public:
    explicit BlobGroup(QObject* parent = nullptr);
    ~BlobGroup() override;

    [[nodiscard]] qreal smoothing() const;
    void setSmoothing(qreal s);

    [[nodiscard]] QColor color() const;
    void setColor(const QColor& c);

    [[nodiscard]] bool cornerFill() const;
    void setCornerFill(bool e);

    // caelestia4: SDF drop shadow
    [[nodiscard]] QColor shadowColor() const;
    void setShadowColor(const QColor& c);
    [[nodiscard]] qreal shadowSize() const;
    void setShadowSize(qreal s);
    // caelestia4: how far the shadow reaches past the shapes: shadowSize when it is visible, else 0
    [[nodiscard]] qreal shadowReach() const;

    void addShape(BlobShape* shape);
    void removeShape(BlobShape* shape);

    void setInvertedRect(BlobInvertedRect* rect);
    void clearInvertedRect(BlobInvertedRect* rect);

    [[nodiscard]] const QList<BlobShape*>& shapes() const;
    [[nodiscard]] BlobInvertedRect* invertedRect() const;

    void markDirty();
    void markShapeDirty(BlobShape* source);
    void markPaintDirty(); // caelestia4: re-upload uniforms only (no polish), for shadow colour changes
    void ensurePhysicsUpdated();

signals:
    void smoothingChanged();
    void colorChanged();
    void cornerFillChanged();
    void shadowColorChanged(); // caelestia4
    void shadowSizeChanged();  // caelestia4

private:
    qreal m_smoothing = 32.0;
    QColor m_color{ 0x44, 0x88, 0xff };
    bool m_cornerFill = true;
    QColor m_shadowColor{ Qt::transparent }; // caelestia4
    qreal m_shadowSize = 16.0;               // caelestia4
    QList<BlobShape*> m_shapes;
    BlobInvertedRect* m_invertedRect = nullptr;
    bool m_physicsUpdated = false;
};

} // namespace caelestia::shell::blobs
