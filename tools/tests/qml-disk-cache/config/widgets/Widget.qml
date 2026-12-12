import QtQuick
import qs.lib
import "../lib/maths.js" as Maths

QtObject {
    readonly property real token: Store.token
    readonly property int sum: Maths.sum(Store.value, 40)
}
