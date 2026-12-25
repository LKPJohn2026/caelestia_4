pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.caelestia.background.pcwidgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    property color colText: Appearance.colors.colOnSurface
    property color colAccent: Appearance.colors.colPrimary // caelestia4: the script variant's weekday, on the wallpaper too
    readonly property string variant: Config.options.background.widgets.clock.daily.variant
    readonly property date now: DateTime.clock.date
    // caelestia4: a script face for the greeting and the weekday. "cursive" is whatever fontconfig picks (here a font
    // without Latin letters). It isn't slanted on top: a script face has no use for it, and Chinese, Japanese and
    // Korean have no italic
    readonly property string scriptFont: "Pacifico"

    // caelestia4: the full stop is only for names that end in a letter ("Thursday.", but 木曜日 and 12月)
    function withStop(name: string): string {
        return /[.\u3040-\u9fff\uac00-\ud7af]$/.test(name) ? name : name + ".";
    }
    readonly property string greeting: {
        const h = DateTime.hour24;
        if (h < 6) return Translation.tr("Good night");
        if (h < 12) return Translation.tr("Good morning");
        if (h < 19) return Translation.tr("Good afternoon");
        return Translation.tr("Good evening");
    }
    readonly property string weatherLine: {
        const d = Weather.data;
        if (!d?.temp) return "";
        return Translation.tr("Currently %1 with humidity %2 and wind %3.").arg(d.temp).arg(d.humidity ?? "").arg(d.wind ?? "");
    }
    readonly property string batteryLine: Battery.available ? Translation.tr("Battery %1% left").arg(Math.round(Battery.percentage * 100)) : ""
    readonly property string weatherIcon: Icons.getWeatherIcon(Weather.data.wCode) ?? "cloud"

    readonly property var times: [loader.item?.time] // caelestia4: ClockBehindSubject

    implicitWidth: loader.item?.implicitWidth ?? 0
    implicitHeight: loader.item?.implicitHeight ?? 0

    Loader {
        id: loader
        sourceComponent: {
            switch (root.variant) {
            case "morning": return morning;
            case "script": return script;
            case "bold": return bold;
            default: return badge;
            }
        }
    }

    component Txt: ClockText {
        Layout.fillWidth: false
        Layout.alignment: Qt.AlignVCenter
        color: root.colText
    }

    component Badge: MaterialShapeWrappedMaterialSymbol {
        shape: MaterialShape.Shape.Cookie12Sided
        color: Appearance.colors.colSecondaryContainer
        colSymbol: Appearance.colors.colOnSecondaryContainer
        text: root.weatherIcon
        fill: 1
        padding: 10
    }

    component TimePill: Rectangle {
        readonly property alias label: timeLabel
        implicitWidth: timeLabel.implicitWidth + 56
        implicitHeight: 52
        radius: height / 2
        color: Appearance.colors.colSecondaryContainer
        StyledText {
            id: timeLabel
            anchors.centerIn: parent
            text: DateTime.time
            color: Appearance.colors.colOnSecondaryContainer
            font {
                pixelSize: Appearance.font.basePixelSize.larger
                weight: 600
            }
        }
    }

    component Rule: Rectangle {
        implicitWidth: 90
        implicitHeight: 2
        color: root.colText
        opacity: 0.6
    }

    Component {
        id: badge
        ColumnLayout {
            readonly property Item time: pill.label
            spacing: 14
            Badge {
                Layout.preferredWidth: 130
                Layout.preferredHeight: 130
                iconSize: 64
                padding: 20
                implicitWidth: 130
                implicitHeight: 130
            }
            RowLayout {
                spacing: 10
                Txt {
                    text: Translation.locale.toString(root.now, "dd")
                    font {
                        pixelSize: 64
                        weight: 500
                    }
                }
                ColumnLayout {
                    spacing: -4
                    Txt {
                        text: Translation.formatDate(root.now, "weekdayShort")
                        font.pixelSize: 20
                    }
                    Txt {
                        text: Translation.locale.toString(root.now, "MMMM")
                        font.pixelSize: 20
                    }
                }
            }
            Txt {
                text: root.greeting
                font {
                    pixelSize: 38
                    weight: 300
                }
            }
            ColumnLayout {
                Layout.maximumWidth: 320
                spacing: 4
                visible: root.weatherLine.length > 0
                Txt {
                    text: Weather.data?.description ?? ""
                    font {
                        pixelSize: Appearance.font.basePixelSize.larger
                        weight: 500
                    }
                }
                Txt {
                    Layout.preferredWidth: 320
                    text: root.weatherLine
                    wrapMode: Text.WordWrap
                    font.pixelSize: Appearance.font.basePixelSize.normal
                }
            }
            RowLayout {
                spacing: 10
                Badge {
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: Appearance.colors.colPrimaryContainer
                    colSymbol: Appearance.colors.colOnPrimaryContainer
                    iconSize: 22
                    padding: 10
                    implicitWidth: 52
                    implicitHeight: 52
                }
                TimePill {
                    id: pill
                }
            }
        }
    }

    Component {
        id: morning
        ColumnLayout {
            readonly property Item time: morningTime
            spacing: 10
            Txt {
                text: root.greeting
                font {
                    pixelSize: 56
                    weight: 300
                    family: root.scriptFont
                }
            }
            Txt {
                Layout.preferredWidth: 300
                Layout.fillWidth: false
                wrapMode: Text.WordWrap
                // caelestia4: all four at once, not arg() after arg(): Japanese and Chinese have the day right after the
                // month ("%3%2日"), and the day's "24" put there first would make "%324", which arg() reads as %32
                text: {
                    // Simplified Chinese's long month is in characters: 十二月24日. Its short one is 12月
                    const month = Translation.locale.toString(root.now, Translation.locale.name.startsWith("zh") ? "MMM" : "MMMM");
                    const parts = [Translation.formatDate(root.now, "weekday"), Translation.locale.toString(root.now, "d"), month, Weather.data?.description ?? ""];
                    return Translation.tr("Today, it's %1 %2 of %3 with %4").replace(/%([1-4])/g, (m, i) => parts[i - 1]).toUpperCase();
                }
                font {
                    pixelSize: 26
                    weight: 700
                }
            }
            Rule {}
            Txt {
                visible: root.batteryLine.length > 0
                text: root.batteryLine
                font.pixelSize: Appearance.font.basePixelSize.small
            }
            RowLayout {
                spacing: 10
                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: Appearance.colors.colPrimaryContainer
                    colSymbol: Appearance.colors.colOnPrimaryContainer
                    text: "schedule"
                    iconSize: 16
                    padding: 6
                    implicitWidth: 28
                    implicitHeight: 28
                }
                Txt {
                    id: morningTime
                    // caelestia4: a marker such as 午後 stays in one piece
                    text: DateTime.time.toUpperCase().split("").join(" ").replace(/([\u3040-\u9fff\uac00-\ud7af]) (?=[\u3040-\u9fff\uac00-\ud7af])/g, "$1")
                    font {
                        pixelSize: Appearance.font.basePixelSize.larger
                        weight: 600
                        letterSpacing: 3
                    }
                }
            }
        }
    }

    Component {
        id: script
        ColumnLayout {
            readonly property Item time: scriptTime
            spacing: 12
            RowLayout {
                spacing: 10
                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: Appearance.colors.colSecondaryContainer
                    colSymbol: Appearance.colors.colOnSecondaryContainer
                    text: "schedule"
                    iconSize: 22
                    padding: 8
                    implicitWidth: 40
                    implicitHeight: 40
                }
                Txt {
                    id: scriptTime
                    text: DateTime.time
                    font {
                        pixelSize: 28
                        weight: 600
                    }
                }
            }
            Txt {
                text: root.withStop(Translation.formatDate(root.now, "weekday"))
                color: root.colAccent
                font {
                    pixelSize: 84
                    weight: 400
                    family: root.scriptFont
                }
            }
            Rectangle {
                implicitWidth: dateLabel.implicitWidth + 28
                implicitHeight: 32
                radius: Appearance.rounding.small
                color: Appearance.colors.colSecondaryContainer
                StyledText {
                    id: dateLabel
                    anchors.centerIn: parent
                    // caelestia4: that order and its full stop are English; the others write the date their own way
                    text: Translation.languageCode.startsWith("en") ? Translation.locale.toString(root.now, "MMM. dd, yyyy") : Translation.formatPattern(root.now, "d MMM yyyy")
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }
            Txt {
                Layout.preferredWidth: 300
                Layout.fillWidth: false
                visible: root.weatherLine.length > 0
                wrapMode: Text.WordWrap
                text: root.weatherLine
                font.pixelSize: Appearance.font.basePixelSize.normal
            }
        }
    }

    Component {
        id: bold
        Rectangle {
            readonly property Item time: boldTime
            implicitWidth: 300
            implicitHeight: boldColumn.implicitHeight + 48
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colPrimary
            ColumnLayout {
                id: boldColumn
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: 24
                }
                spacing: 0
                StyledText {
                    text: Translation.locale.toString(root.now, "dd")
                    color: Appearance.colors.colOnPrimary
                    font {
                        pixelSize: Appearance.font.basePixelSize.normal
                        weight: 700
                    }
                }
                StyledText {
                    id: monthLabel
                    // caelestia4: a longer name ("thg 12.") shrinks to the card
                    Layout.fillWidth: true
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 40
                    text: root.withStop(Translation.locale.toString(root.now, "MMM"))
                    color: Appearance.colors.colOnPrimary
                    font {
                        pixelSize: 96
                        weight: 900
                        // caelestia4: "12" as bold as the 月 beside it, which comes from a font without axes
                        variableAxes: /[\u3040-\u9fff\uac00-\ud7af]/.test(monthLabel.text) ? Object.assign({}, Appearance.font.variableAxes.main, { wght: 900 }) : Appearance.font.variableAxes.main
                    }
                }
                StyledText {
                    text: Translation.tr("Today's %1").arg(Translation.formatDate(root.now, "weekday"))
                    color: Appearance.colors.colOnPrimary
                    font {
                        pixelSize: Appearance.font.basePixelSize.larger
                        weight: 700
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap // caelestia4: a long description left the card
                    text: (Weather.data?.temp ?? "") + " " + (Weather.data?.description ?? "")
                    color: Appearance.colors.colOnPrimary
                    opacity: 0.8
                }
                RowLayout {
                    spacing: 12
                    StyledText {
                        id: boldTime
                        text: DateTime.time
                        color: Appearance.colors.colOnPrimary
                        opacity: 0.8
                    }
                    Rectangle {
                        implicitWidth: 40
                        implicitHeight: 2
                        color: Appearance.colors.colOnPrimary
                    }
                }
            }
        }
    }
}
