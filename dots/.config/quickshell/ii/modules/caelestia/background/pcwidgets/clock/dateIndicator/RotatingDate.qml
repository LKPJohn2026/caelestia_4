pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick

Item {
    id: root

    property string style: Config.options.background.widgets.clock.cookie.dateStyle
    property color color: Appearance.colors.colOnSecondaryContainer
    property string dateText: Translation.locale.toString(DateTime.clock.date, "ddd dd")
    // caelestia4: each character's own place on the ring, in degrees: 12 for a letter or a digit, 20 for a Chinese,
    // Japanese or Korean character, which is as wide as it is high and overlapped its neighbour at 12
    readonly property var layoutAngles: {
        const at = [];
        let sum = 0;
        for (let i = 0; i < root.dateText.length; i++) {
            const w = /[\u1100-\u11ff\u2e80-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uff60]/.test(root.dateText.charAt(i)) ? 20 : 12;
            at.push(sum + w / 2 - 6);
            sum += w;
        }
        return { at: at, total: sum };
    }
    
    readonly property int clockSecond: DateTime.clock.seconds
    readonly property string dialStyle: Config.options.background.widgets.clock.cookie.dialNumberStyle
    readonly property bool timeIndicators: Config.options.background.widgets.clock.cookie.timeIndicators

    property real radius: style === "border" ? 90 : 0
    Behavior on radius {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    rotation: {
        if (!Config.options.time.secondPrecision) return 0
        else return (360 / 60 * clockSecond) + 180 - root.layoutAngles.total / 2
    }

    Repeater {
        model: root.dateText.length 

        delegate: Text {
            required property int index
            property real angle: (root.layoutAngles.at[index] ?? 0) * Math.PI / 180 - Math.PI / 2
            x: root.width / 2 + root.radius * Math.cos(angle) - width / 2
            y: root.height / 2 + root.radius * Math.sin(angle) - height / 2
            rotation: angle * 180 / Math.PI + 90

            color: root.color
            font {
                family: Appearance.font.family.title
                pixelSize: 30
                variableAxes: Appearance.font.variableAxes.title
            }

            text: root.dateText.charAt(index)
        }
    }
}
