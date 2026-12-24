pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.common as E4C // caelestia4: keep (desktopWeather setting)
import qs.services as E4 // caelestia4: the language's time order

Item {
    id: root

    required property Item wallpaper
    required property real absX
    required property real absY

    property real clockScale: Config.background.desktopClock.scale
    readonly property bool bgEnabled: Config.background.desktopClock.background.enabled
    readonly property bool blurEnabled: bgEnabled && Config.background.desktopClock.background.blur && !GameMode.enabled
    readonly property bool invertColors: Config.background.desktopClock.invertColors
    readonly property bool useLightSet: Colours.light ? !invertColors : invertColors
    readonly property color safePrimary: useLightSet ? Colours.palette.m3primaryContainer : Colours.palette.m3primary
    readonly property color safeSecondary: useLightSet ? Colours.palette.m3secondaryContainer : Colours.palette.m3secondary
    readonly property color safeTertiary: useLightSet ? Colours.palette.m3tertiaryContainer : Colours.palette.m3tertiary
    // caelestia4: weather beside the date (end-4's desktop weather widget, Caelestia style). Settings > Desktop.
    readonly property bool showWeather: E4C.Config.options.caelestia.desktopWeather
    // caelestia4: Japanese, Korean and Chinese put 午後 / 오후 before the time
    readonly property bool markerFirst: E4.Translation.timeParts(Time.date).markerFirst
    // caelestia4: letter spacing is for Latin names in capitals; Chinese, Japanese and Korean characters already fill
    // their cells, and spread out they look scattered
    readonly property real nameSpacing: /^(ja|ko|zh)/.test(Tr.locale.name) ? 0 : 1

    implicitWidth: layout.implicitWidth + (Tokens.padding.large * 4 * root.clockScale)
    implicitHeight: layout.implicitHeight + (Tokens.padding.extraLargeIncreased * root.clockScale)

    Item {
        id: clockContainer

        anchors.fill: parent

        layer.enabled: Config.background.desktopClock.shadow.enabled
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Colours.palette.m3shadow
            shadowOpacity: Config.background.desktopClock.shadow.opacity
            shadowBlur: Config.background.desktopClock.shadow.blur
        }

        Loader {
            asynchronous: true
            anchors.fill: parent
            active: root.blurEnabled

            sourceComponent: MultiEffect {
                source: ShaderEffectSource {
                    sourceItem: root.wallpaper
                    sourceRect: Qt.rect(root.absX, root.absY, root.width, root.height)
                }
                maskSource: backgroundPlate
                maskEnabled: true
                blurEnabled: true
                blur: 1
                blurMax: 64
                autoPaddingEnabled: false
            }
        }

        StyledRect {
            id: backgroundPlate

            visible: root.bgEnabled
            anchors.fill: parent
            radius: Tokens.rounding.extraLarge * root.clockScale
            opacity: Config.background.desktopClock.background.opacity
            color: Colours.palette.m3surface

            layer.enabled: root.blurEnabled
        }

        RowLayout {
            id: layout

            anchors.centerIn: parent
            spacing: Tokens.spacing.large * root.clockScale

            RowLayout {
                spacing: Tokens.spacing.small

                AmPm {
                    active: Units.twelveHourClock && root.markerFirst
                }

                StyledText {
                    text: Time.hourStr
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).weight(Font.Bold).build()
                    color: root.safePrimary
                }

                StyledText {
                    text: ":"
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).build()
                    color: root.safeTertiary
                    opacity: 0.8
                    Layout.topMargin: -Tokens.padding.large * 1.5 * root.clockScale
                }

                StyledText {
                    text: Time.minuteStr
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * 3 * root.clockScale).weight(Font.Bold).build()
                    color: root.safeSecondary
                }

                AmPm {
                    active: Units.twelveHourClock && !root.markerFirst
                }
            }

            StyledRect {
                Layout.fillHeight: true
                Layout.preferredWidth: 4 * root.clockScale
                Layout.topMargin: Tokens.spacing.large * root.clockScale
                Layout.bottomMargin: Tokens.spacing.large * root.clockScale
                radius: Tokens.rounding.full
                color: root.safePrimary
                opacity: 0.8
            }

            ColumnLayout {
                spacing: 0

                StyledText {
                    text: Time.format("MMMM").toUpperCase()
                    font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize * root.clockScale).letterSpacing(4 * root.nameSpacing).weight(Font.Bold).build()
                    color: root.safeSecondary
                }

                StyledText {
                    text: Time.format("dd")
                    font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * root.clockScale).letterSpacing(2).weight(Font.Medium).build()
                    color: root.safePrimary
                }

                StyledText {
                    text: Time.format("dddd")
                    font: Tokens.font.clock.size(Tokens.font.body.large.pointSize * root.clockScale).letterSpacing(2 * root.nameSpacing).build()
                    color: root.safeSecondary
                }
            }

            // caelestia4: weather (Caelestia's Weather service; location / units in Settings > Apps > Weather)
            StyledRect {
                visible: root.showWeather
                Layout.fillHeight: true
                Layout.preferredWidth: 4 * root.clockScale
                Layout.topMargin: Tokens.spacing.large * root.clockScale
                Layout.bottomMargin: Tokens.spacing.large * root.clockScale
                radius: Tokens.rounding.full
                color: root.safePrimary
                opacity: 0.8
            }

            RowLayout {
                visible: root.showWeather
                spacing: Tokens.spacing.medium * root.clockScale

                MaterialIcon {
                    text: Weather.icon
                    color: root.safeTertiary
                    fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.6 * root.clockScale).build()
                }

                ColumnLayout {
                    spacing: 0

                    StyledText {
                        text: Weather.temp
                        font: Tokens.font.clock.size(Tokens.font.headline.medium.pointSize * root.clockScale).weight(Font.Bold).build()
                        color: root.safePrimary
                    }

                    StyledText {
                        text: Weather.description
                        font: Tokens.font.clock.size(Tokens.font.body.large.pointSize * root.clockScale).letterSpacing(root.nameSpacing).build()
                        color: root.safeSecondary
                    }

                    StyledText {
                        visible: !!Weather.city
                        text: Weather.city
                        font: Tokens.font.clock.size(Tokens.font.body.medium.pointSize * root.clockScale).build()
                        color: root.safeSecondary
                        opacity: 0.8
                    }
                }
            }
        }
    }

    // caelestia4: the service only refreshes when something asks (dashboard open, shell start); keep it current here
    Timer {
        running: root.showWeather
        interval: 30 * 60 * 1000
        repeat: true
        onTriggered: Weather.reload()
    }

    // caelestia4: the AM/PM marker, before or after the time (see markerFirst)
    component AmPm: Loader {
        asynchronous: true
        Layout.alignment: Qt.AlignTop
        Layout.topMargin: Tokens.padding.large * 1.4 * root.clockScale
        visible: active

        sourceComponent: StyledText {
            text: Time.amPmStr
            font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize * root.clockScale).build()
            color: root.safeSecondary
        }
    }

    Behavior on clockScale {
        Anim {}
    }

    Behavior on implicitWidth {
        Anim {
            type: Anim.StandardSmall
        }
    }
}
