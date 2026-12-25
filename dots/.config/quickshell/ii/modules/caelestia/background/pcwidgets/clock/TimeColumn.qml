pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick

Column {
    id: root
    // caelestia4: the AM/PM marker above the time in the languages that say it first
    readonly property var timeParts: Translation.timeParts(DateTime.clock.date)
    property list<string> clockNumbers: {
        const numbers = [DateTime.hourStr, DateTime.minuteStr];
        if (!root.timeParts.marker)
            return numbers;
        return root.timeParts.markerFirst ? [root.timeParts.marker].concat(numbers) : numbers.concat([root.timeParts.marker]);
    }
    property bool isEnabled: Config.options.background.widgets.clock.cookie.timeIndicators
    property color color: Appearance.colors.colOnSecondaryContainer

    property bool hourMarksEnabled: Config.options.background.widgets.clock.cookie.hourMarks
    readonly property var times: [...children].filter(c => c.text !== undefined) // caelestia4: ClockBehindSubject
    spacing: -16

    Repeater {
        model: root.clockNumbers

        delegate: StyledText {
            required property string modelData
            text: modelData.padStart(2, "0")
            property bool isAmPm: !text.match(/\d{2}/i)
            property real numberSizeWithoutGlow: isAmPm ? 26 : 68
            property real numberSizeWithGlow: isAmPm ? 20 : 40
            property real numberSize: root.hourMarksEnabled ? numberSizeWithGlow : numberSizeWithoutGlow

            anchors.horizontalCenter: root.horizontalCenter
            color: root.color
            font {
                family: Appearance.font.family.expressive
                weight: Font.Bold
                pixelSize: numberSize
            }

            Behavior on numberSize {
                animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
            }
        }
    }
}
