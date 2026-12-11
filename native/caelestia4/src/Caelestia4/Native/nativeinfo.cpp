#include "nativeinfo.hpp"

namespace caelestia4::native {

NativeInfo::NativeInfo(QObject* parent)
    : QObject(parent) {}

QString NativeInfo::version() {
    return QStringLiteral(CAELESTIA4_NATIVE_VERSION);
}

} // namespace caelestia4::native
