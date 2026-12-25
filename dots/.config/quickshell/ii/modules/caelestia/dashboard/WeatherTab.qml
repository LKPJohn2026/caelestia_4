import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import qs.modules.common.widgets as EW // caelestia4: end-4's tooltip
import qs.services as E4 // caelestia4: keep (Translation: hours in the chosen language)
import "../utils/hourly.js" as Hourly // caelestia4: which of the forecast's hours it is now

Item {
    id: root

    // caelestia4: how much of the dashboard's height isn't this page (Content.qml: the tab bar and the margins)
    property real chromeHeight: 0

    readonly property var today: Weather.forecast && Weather.forecast.length > 0 ? Weather.forecast[0] : null

    // caelestia4: Text size (Nexus) makes the texts larger; the fixed sizes grow with them, as far as the screen has room
    readonly property real textScale: Math.max(1, Math.min(Config.appearance.font.scale, (((QsWindow.window as QsWindow)?.width ?? Infinity) * 0.85) / 840))

    // caelestia4: the hourly forecast. The clock ticks each minute, but this changes once an hour. -1: no hour to show
    readonly property int firstHour: Hourly.firstIndex(Weather.hourlyForecast, Time.date.getTime())
    // The dashboard doesn't scroll, so on a screen that is too short for the row the page stays without it. Added up from
    // the parts: layout.implicitHeight depends on the answer
    readonly property bool hoursFit: {
        const parts = [header, bigInfo, details, hourlyTitle, hourlyCard, dailyTitle, daily];
        const height = parts.reduce((sum, p) => sum + p.implicitHeight, 0) + (parts.length - 1) * layout.spacing + hourlyTitle.Layout.topMargin + dailyTitle.Layout.topMargin;
        return height + chromeHeight <= ((QsWindow.window as QsWindow)?.height ?? Infinity) * 0.9;
    }
    readonly property bool showHours: firstHour >= 0 && hoursFit

    implicitWidth: Math.max(layout.implicitWidth > 800 ? layout.implicitWidth : 840, Math.round(840 * textScale))
    implicitHeight: layout.implicitHeight
    Component.onCompleted: Weather.reload()

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.medium

        RowLayout {
            id: header

            Layout.leftMargin: Tokens.padding.large
            Layout.rightMargin: Tokens.padding.large
            Layout.fillWidth: true

            Column {
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    text: Weather.city || Tr.tr("Loading...")
                    font: Tokens.font.body.builders.large.size(Tokens.font.headline.medium.pointSize).weight(Font.DemiBold).build()
                    color: Colours.palette.m3onSurface
                }

                StyledText {
                    text: Tr.formatDateTime(new Date(), Tr.trCtx("dddd, MMMM d", "date format")) // caelestia4: word order per language
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            Item {
                Layout.fillWidth: true
            }

            Row {
                spacing: Tokens.spacing.largeIncreased

                WeatherStat {
                    icon: "wb_twilight"
                    label: Tr.tr("Sunrise")
                    value: Weather.sunrise
                    colour: Colours.palette.m3tertiary
                }

                WeatherStat {
                    icon: "bedtime"
                    label: Tr.tr("Sunset")
                    value: Weather.sunset
                    colour: Colours.palette.m3tertiary
                }
            }
        }

        StyledRect {
            id: bigInfo

            Layout.fillWidth: true
            implicitHeight: bigInfoRow.implicitHeight + Tokens.padding.small

            radius: Tokens.rounding.extraLarge * 2
            color: Colours.tPalette.m3surfaceContainer

            RowLayout {
                id: bigInfoRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.largeIncreased

                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    text: Weather.icon
                    fontStyle: Tokens.font.icon.builders.extraLarge.scale(3).build()
                    color: Colours.palette.m3secondary
                    animate: true
                }

                ColumnLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: -Tokens.spacing.small

                    StyledText {
                        text: Weather.temp
                        font: Tokens.font.body.builders.large.size(Tokens.font.headline.medium.pointSize * 2).weight(Font.Medium).build()
                        color: Colours.palette.m3primary
                    }

                    StyledText {
                        Layout.leftMargin: Tokens.padding.extraSmall
                        text: Weather.description
                        font: Tokens.font.body.medium
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }

        RowLayout {
            id: details

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            DetailCard {
                icon: "water_drop"
                label: Tr.tr("Humidity")
                value: Strings.percent(Weather.humidity)
                colour: Colours.palette.m3secondary
            }
            DetailCard {
                icon: "thermostat"
                label: Tr.trCtx("Feels like", "apparent temperature")
                value: Weather.feelsLike
                colour: Colours.palette.m3primary
            }
            DetailCard {
                icon: "air"
                label: Tr.tr("Wind")
                value: Weather.windSpeed ? Tr.tr("%1 km/h").arg(Weather.windSpeed) : "--"
                colour: Colours.palette.m3tertiary
            }
        }

        // caelestia4: the next hours, with the chance of rain in each
        StyledText {
            id: hourlyTitle

            Layout.topMargin: Tokens.spacing.medium
            Layout.leftMargin: Tokens.padding.medium
            visible: root.showHours
            text: Tr.tr("Hourly forecast")
            font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
            color: Colours.palette.m3onSurface
        }

        StyledRect {
            id: hourlyCard

            Layout.fillWidth: true
            visible: root.showHours
            implicitHeight: hourlyRow.implicitHeight + Tokens.padding.medium * 2

            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainer

            HoverHandler {
                id: hourlyHover
            }

            EW.StyledToolTip {
                extraVisibleCondition: false
                alternativeVisibleCondition: hourlyHover.hovered
                text: Tr.tr("The percentage is the chance of rain in that hour")
            }

            Row {
                id: hourlyRow

                // As many hours as have room, all of one width: at least what "11 PM" and a drop with "100%" need
                readonly property real minCellWidth: Math.round(64 * root.textScale)

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.extraSmall

                Repeater {
                    id: hourlyRepeater

                    model: root.firstHour < 0 ? 0 : Math.max(0, Math.min(12, Weather.hourlyForecast.length - root.firstHour, Math.floor((hourlyRow.width + hourlyRow.spacing) / (hourlyRow.minCellWidth + hourlyRow.spacing))))

                    ColumnLayout {
                        id: hourItem

                        required property int index
                        // null for a moment when a new forecast has fewer hours than the last one
                        readonly property var hour: Weather.hourlyForecast[root.firstHour + index] ?? null
                        readonly property var chance: hour?.precipChance ?? null

                        width: (hourlyRow.width + hourlyRow.spacing) / hourlyRepeater.count - hourlyRow.spacing
                        spacing: Tokens.spacing.extraSmall

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            // A Date only to write the location's hour with: it isn't the moment itself
                            text: hourItem.index === 0 ? Tr.trCtx("Now", "forecast column") : hourItem.hour ? E4.Translation.formatHour(new Date(hourItem.hour.y, hourItem.hour.mo - 1, hourItem.hour.d, hourItem.hour.h)) : ""
                            font: Tokens.font.body.small
                            color: hourItem.index === 0 ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        }

                        MaterialIcon {
                            Layout.alignment: Qt.AlignHCenter
                            text: hourItem.hour?.icon ?? ""
                            fontStyle: Tokens.font.icon.large
                            color: Colours.palette.m3secondary
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Weather.formatTemp(hourItem.hour?.tempC, true)
                            font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                            color: Colours.palette.m3onSurface
                        }

                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: Tokens.spacing.extraSmall / 2
                            opacity: hourItem.chance === 0 ? 0.5 : 1 // the hours with rain stand out

                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "water_drop"
                                fontStyle: Tokens.font.icon.small
                                color: Colours.palette.m3primary
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: hourItem.chance === null ? "--" : Strings.percent(hourItem.chance)
                                font: Tokens.font.body.small
                                color: Colours.palette.m3onSurfaceVariant
                            }
                        }
                    }
                }
            }
        }

        StyledText {
            id: dailyTitle

            Layout.topMargin: Tokens.spacing.medium
            Layout.leftMargin: Tokens.padding.medium
            visible: forecastRepeater.count > 0
            text: Tr.tr("7-day forecast")
            font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
            color: Colours.palette.m3onSurface
        }

        RowLayout {
            id: daily

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            Repeater {
                id: forecastRepeater

                model: Weather.forecast

                StyledRect {
                    id: forecastItem

                    required property int index
                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: forecastItemColumn.implicitHeight + Tokens.padding.medium * 2

                    radius: Tokens.rounding.large
                    color: Colours.tPalette.m3surfaceContainer

                    ColumnLayout {
                        id: forecastItemColumn

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: forecastItem.index === 0 ? Tr.trCtx("Today", "forecast column") : Tr.formatDateTime(new Date(forecastItem.modelData.date), "ddd")
                            font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                            color: Colours.palette.m3primary
                        }

                        StyledText {
                            Layout.topMargin: -Tokens.spacing.extraSmall
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.formatDateTime(new Date(forecastItem.modelData.date), Tr.trCtx("MMM d", "date format"))
                            font: Tokens.font.body.small
                            opacity: 0.7
                            color: Colours.palette.m3onSurfaceVariant
                        }

                        MaterialIcon {
                            Layout.alignment: Qt.AlignHCenter
                            text: forecastItem.modelData.icon
                            fontStyle: Tokens.font.icon.extraLarge
                            color: Colours.palette.m3secondary
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: {
                                const min = Weather.formatTemp(forecastItem.modelData.minTempC, true);
                                const max = Weather.formatTemp(forecastItem.modelData.maxTempC, true);
                                return Tr.trCtx("%1 / %2", "min/max temperature").arg(min).arg(max);
                            }
                            font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                            color: Colours.palette.m3tertiary
                        }
                    }
                }
            }
        }
    }

    component DetailCard: StyledRect {
        id: detailRoot

        property string icon
        property string label
        property string value
        property color colour

        Layout.fillWidth: true
        Layout.preferredHeight: Math.max(60, detailRow.implicitHeight + Tokens.padding.small * 2) // caelestia4: two lines of a larger text or a taller script
        radius: Tokens.rounding.medium
        color: Colours.tPalette.m3surfaceContainer

        Row {
            id: detailRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: detailRoot.icon
                color: detailRoot.colour
                fontStyle: Tokens.font.icon.large
                anchors.verticalCenter: parent.verticalCenter
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                StyledText {
                    text: detailRoot.label
                    font: Tokens.font.body.small
                    opacity: 0.7
                    horizontalAlignment: Text.AlignLeft
                }
                StyledText {
                    text: detailRoot.value
                    font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                    horizontalAlignment: Text.AlignLeft
                }
            }
        }
    }

    component WeatherStat: Row {
        id: weatherStat

        property string icon
        property string label
        property string value
        property color colour

        spacing: Tokens.spacing.small

        MaterialIcon {
            text: weatherStat.icon
            fontStyle: Tokens.font.icon.extraLarge
            color: weatherStat.colour
        }

        Column {
            StyledText {
                text: weatherStat.label
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }
            StyledText {
                text: weatherStat.value
                font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                color: Colours.palette.m3onSurface
            }
        }
    }
}
