pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs.services as E4 // caelestia4: keep (Translation: times in the chosen language)

// caelestia4: the popout of the bar's AI limits icon (adapters/AiLimits.qml): each limit of the Claude and Codex plans,
// how much of it is used, when it resets, and a mark where an even use would be by now
ColumnLayout {
    id: root

    required property PopoutState popouts
    // (This stays made after it closes, until another popout opens)
    readonly property bool open: popouts.hasCurrent && popouts.currentName === "ailimits"

    function colourOf(percent: int): color {
        const level = AiLimits.levelOf(percent);
        return level === "high" ? Colours.palette.m3error : level === "warn" ? Colours.palette.m3tertiary : Colours.palette.m3primary;
    }

    spacing: Tokens.spacing.medium

    onOpenChanged: {
        if (open)
            AiLimits.opened();
    }
    Component.onCompleted: {
        if (open)
            AiLimits.opened();
    }

    // Its icon is gone then
    Connections {
        function onPercentChanged(): void {
            if (AiLimits.percent < 0 && root.open)
                root.popouts.hasCurrent = false;
        }

        target: AiLimits
    }

    // The marks move on
    Timer {
        interval: 60000
        repeat: true
        running: root.open
        onTriggered: AiLimits.nowS = Date.now() / 1000
    }

    Repeater {
        model: ScriptModel {
            values: AiLimits.services.filter(s => s.error !== "notInstalled")
        }

        ColumnLayout {
            id: service

            required property var modelData

            Layout.preferredWidth: Math.round(280 * Math.max(1, Config.appearance.font.scale))
            spacing: Tokens.spacing.small

            StyledText {
                text: service.modelData.name
                font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }

            Repeater {
                // (the same lines stay as the time moves on: made again, the bars would grow from nothing every minute)
                model: ScriptModel {
                    values: AiLimits.windowsOf(service.modelData)
                }

                ColumnLayout {
                    id: limit

                    required property var modelData
                    readonly property string name: AiLimits.windowName(modelData)
                    readonly property string used: Tr.tr("%1% used").arg(modelData.percent)
                    readonly property string reset: AiLimits.resetText(modelData)

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.medium

                        StyledText {
                            Layout.fillWidth: true
                            text: limit.name
                            elide: Text.ElideRight
                        }

                        StyledText {
                            text: limit.used
                            color: root.colourOf(limit.modelData.percent)
                        }
                    }

                    StyledProgressBar {
                        id: bar

                        readonly property real pace: AiLimits.pace(limit.modelData)

                        objectName: "aiLimitBar"
                        Layout.fillWidth: true
                        Layout.topMargin: Tokens.spacing.extraSmall
                        Layout.bottomMargin: Tokens.spacing.extraSmall
                        value: limit.modelData.percent / 100
                        fgColour: root.colourOf(limit.modelData.percent)
                        Accessible.role: Accessible.ProgressBar
                        Accessible.name: `${service.modelData.name}, ${limit.name}`
                        Accessible.description: limit.reset ? Tr.trCtx("%1. %2", "two sentences").arg(limit.used).arg(limit.reset) : limit.used

                        Rectangle {
                            visible: bar.pace >= 0
                            x: Math.round((bar.width - width) * bar.pace)
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            height: bar.height + 6
                            radius: 1
                            color: Colours.palette.m3onSurface
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: text
                        text: limit.reset
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: text
                text: service.modelData.problem
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }

            StyledText {
                Layout.fillWidth: true
                text: service.modelData.asking ? Tr.tr("Checking…") : service.modelData.checkedMs > 0 ? Tr.trCtx("Checked at %1", "a time, or a day and a time").arg(E4.Translation.formatDayTime(new Date(service.modelData.checkedMs))) : ""
                visible: text
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }
        }
    }

    StyledText {
        Layout.preferredWidth: Math.round(280 * Math.max(1, Config.appearance.font.scale))
        text: Tr.tr("The mark on a bar shows where even use would be by now")
        color: Colours.palette.m3outline
        font: Tokens.font.label.small
        wrapMode: Text.WordWrap
    }

    IconTextButton {
        type: IconTextButton.Tonal
        verticalPadding: Tokens.padding.extraSmall
        icon: "refresh"
        text: Tr.tr("Check now")
        disabled: AiLimits.asking
        onClicked: AiLimits.check()
    }
}
