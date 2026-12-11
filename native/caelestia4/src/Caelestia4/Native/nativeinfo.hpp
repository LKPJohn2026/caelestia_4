#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>

namespace caelestia4::native {

// The module's own version, so QML (and a smoke test) can tell that Caelestia4.Native loaded
class NativeInfo : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString version READ version CONSTANT)

public:
    explicit NativeInfo(QObject* parent = nullptr);

    [[nodiscard]] static QString version();
};

} // namespace caelestia4::native
