pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: clockColumn
    spacing: 4

    property bool isVertical: Config.options.background.widgets.clock.digital.vertical
    property color colText: Config.options.background.widgets.clock.color !== ""
        ? Config.options.background.widgets.clock.color
        : Appearance.colors.colOnSecondaryContainer
    property var textHorizontalAlignment: Text.AlignHCenter

    // caelestia4: 午前 and 오전 in the time have a taller line and reach lower than digits and Latin letters: the time keeps
    // its height and the date below moves down, so they don't overlap
    readonly property bool cjkTime: /[\u3040-\u9fff\uac00-\ud7af]/.test(timeTextTop.text)

    readonly property var times: [timeTextTop, timeBottomLoader.item] // caelestia4: ClockBehindSubject

    // Time
    ClockText {
        id: timeTextTop
        Layout.preferredHeight: clockColumn.cjkTime ? timeMetrics.height : -1
        FontMetrics {
            id: timeMetrics
            font: timeTextTop.font
        }
        text: clockColumn.isVertical ? DateTime.hourStr : DateTime.time
        color: clockColumn.colText
        horizontalAlignment: Text.AlignHCenter
        font {
            pixelSize: Config.options.background.widgets.clock.digital.font.size
            weight: Config.options.background.widgets.clock.digital.font.weight
            family: Config.options.background.widgets.clock.digital.font.family
            variableAxes: ({
                "wdth": Config.options.background.widgets.clock.digital.font.width,
                "ROND": Config.options.background.widgets.clock.digital.font.roundness
            })
        }
    }

    Loader {
        id: timeBottomLoader
        Layout.topMargin: -40
        Layout.fillWidth: true
        active: clockColumn.isVertical
        visible: active
        sourceComponent: ClockText {
            id: timeTextBottom
            text: DateTime.minuteStr
            color: clockColumn.colText
            horizontalAlignment: clockColumn.textHorizontalAlignment
            font {
                pixelSize: timeTextTop.font.pixelSize
                weight: timeTextTop.font.weight
                family: timeTextTop.font.family
                variableAxes: timeTextTop.font.variableAxes
            }
        }
    }

    // Date
    ClockText {
        visible: Config.options.background.widgets.clock.digital.showDate
        Layout.topMargin: -20
        // (as padding, since the text's change animation puts it back at the y it was made at)
        topPadding: clockColumn.cjkTime ? Math.round(timeTextTop.font.pixelSize * 0.2) : 0
        Layout.fillWidth: true
        text: DateTime.longDate
        color: clockColumn.colText
        horizontalAlignment: clockColumn.textHorizontalAlignment
    }

    // Quote
    ClockText {
        visible: Config.options.background.widgets.clock.quote.enable && Config.options.background.widgets.clock.quote.text.length > 0
        font.pixelSize: Appearance.font.basePixelSize.normal
        text: Config.options.background.widgets.clock.quote.text
        textFormat: Text.PlainText // caelestia4: a quote from a preset or typed in; as rich text an <img> in it fetches any URL
        animateChange: false
        color: clockColumn.colText
        horizontalAlignment: clockColumn.textHorizontalAlignment
    }
}