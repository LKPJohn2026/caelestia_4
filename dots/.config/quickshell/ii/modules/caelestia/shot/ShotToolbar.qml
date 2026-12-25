pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.components.effects
import qs.modules.caelestia.regionSelector

// caelestia4: the tools for drawing on a screenshot. A line under them names the one under the pointer, with its key.
StyledRect {
    id: root

    required property string tool
    required property color ink
    required property int thickness // index in widths
    required property var inks
    required property var widths
    property bool canUndo
    property bool canRedo
    property bool busy
    property string message // in place of the names: something to be told
    property bool failed // it is an error
    property real available // the screen's width

    readonly property var tools: [
        {
            id: "move",
            icon: "arrow_selector_tool",
            key: "V",
            name: Tr.trCtx("Move", "drawing tool")
        },
        {
            id: "arrow",
            icon: "north_east",
            key: "A",
            name: Tr.trCtx("Arrow", "drawing tool")
        },
        {
            id: "box",
            icon: "crop_square",
            key: "B",
            name: Tr.trCtx("Box", "drawing tool")
        },
        {
            id: "pen",
            icon: "edit",
            key: "P",
            name: Tr.trCtx("Pen", "drawing tool")
        },
        {
            id: "mark",
            icon: "ink_highlighter",
            key: "H",
            name: Tr.trCtx("Highlighter", "drawing tool")
        },
        {
            id: "hide",
            icon: "visibility_off",
            key: "X",
            name: Tr.trCtx("Hide", "drawing tool"),
            says: Tr.tr("Covers the area for good: what is under it can't be recovered from the picture")
        },
        {
            id: "step",
            icon: "counter_1",
            key: "N",
            name: Tr.trCtx("Numbered step", "drawing tool")
        },
        {
            id: "text",
            icon: "title",
            key: "T",
            name: Tr.trCtx("Text", "drawing tool")
        }
    ]
    // Side by side when there is room, else one under the other
    readonly property bool wide: toolChips.implicitWidth + style.implicitWidth + actions.implicitWidth + groups.columnSpacing * 2 + Tokens.padding.large * 4 <= available
    readonly property string hint: {
        for (const group of [toolChips, style, actions])
            for (const item of group.children)
                if (item.hovered)
                    return item.name;
        return root.describe(tools.find(t => t.id === root.tool));
    }

    signal toolPicked(string tool)
    signal inkPicked(string ink)
    signal thicknessPicked(int index)
    signal undo
    signal redo
    signal pin
    signal save
    signal copy
    signal close

    function withKey(name: string, key: string): string {
        return Tr.trCtx("%1 (%2)", "drawing tool or button, and its key").arg(name).arg(key);
    }

    function describe(tool: var): string {
        return tool ? tool.says ?? root.withKey(tool.name, tool.key) : "";
    }

    implicitWidth: rows.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: rows.implicitHeight + Tokens.padding.small * 2
    radius: Tokens.rounding.large
    color: Colours.palette.m3surfaceContainer

    Elevation {
        anchors.fill: parent
        radius: parent.radius
        z: -1
        level: 2
    }

    // Not a click on the picture under it
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
    }

    component Dot: Item {
        id: dot

        property string name
        property bool checked
        property real size: 20
        property color color
        readonly property alias hovered: area.containsMouse

        signal clicked

        implicitWidth: 34
        implicitHeight: 34

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: dot.checked ? Colours.palette.m3primary : "transparent"
        }

        Rectangle {
            anchors.centerIn: parent
            width: dot.size
            height: dot.size
            radius: width / 2
            color: dot.color
            border.width: 1
            border.color: Colours.palette.m3outline
        }

        StateLayer {
            id: area

            radius: width / 2
            onClicked: dot.clicked()
        }
    }

    ColumnLayout {
        id: rows

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        GridLayout {
            id: groups

            Layout.alignment: Qt.AlignHCenter
            columns: root.wide ? 3 : 1
            columnSpacing: Tokens.spacing.large
            rowSpacing: Tokens.spacing.extraSmall

            RowLayout {
                id: toolChips

                Layout.alignment: Qt.AlignHCenter
                spacing: Tokens.spacing.extraSmall

                Repeater {
                    model: root.tools

                    ToolChip {
                        required property var modelData
                        readonly property string name: root.describe(modelData)

                        objectName: `shot-${modelData.id}`
                        icon: modelData.icon
                        checked: root.tool === modelData.id
                        onClicked: root.toolPicked(modelData.id)
                    }
                }
            }

            RowLayout {
                id: style

                Layout.alignment: Qt.AlignHCenter
                spacing: 0
                // Hide has neither: it can't be made see-through
                enabled: root.tool !== "hide" && root.tool !== "move"
                opacity: enabled ? 1 : 0.38

                Repeater {
                    model: root.inks

                    Dot {
                        required property var modelData

                        objectName: "shot-ink"
                        name: Tr.tr("Colour")
                        color: modelData
                        checked: Qt.colorEqual(root.ink, modelData)
                        onClicked: root.inkPicked(modelData)
                    }
                }

                Item {
                    implicitWidth: Tokens.spacing.medium
                }

                Repeater {
                    model: root.widths

                    Dot {
                        required property int index
                        required property var modelData

                        objectName: "shot-width"
                        name: Tr.tr("Line width")
                        size: 4 + modelData * 1.5
                        color: Colours.palette.m3onSurface
                        checked: root.thickness === index
                        onClicked: root.thicknessPicked(index)
                    }
                }
            }

            RowLayout {
                id: actions

                Layout.alignment: Qt.AlignHCenter
                spacing: Tokens.spacing.extraSmall
                enabled: !root.busy

                ToolChip {
                    readonly property string name: root.withKey(Tr.trCtx("Undo", "drawing"), "Ctrl+Z")

                    objectName: "shot-undo"
                    icon: "undo"
                    enabled: root.canUndo
                    opacity: enabled ? 1 : 0.38
                    onClicked: root.undo()
                }

                ToolChip {
                    readonly property string name: root.withKey(Tr.trCtx("Redo", "drawing"), "Ctrl+Shift+Z")

                    objectName: "shot-redo"
                    icon: "redo"
                    enabled: root.canRedo
                    opacity: enabled ? 1 : 0.38
                    onClicked: root.redo()
                }

                ToolChip {
                    readonly property string name: root.withKey(Tr.tr("Pin on the screen"), "Ctrl+P")

                    objectName: "shot-pin"
                    icon: "push_pin"
                    onClicked: root.pin()
                }

                ToolChip {
                    readonly property string name: root.withKey(Tr.trCtx("Save", "button"), "Ctrl+S")

                    objectName: "shot-save"
                    icon: "save"
                    onClicked: root.save()
                }

                ToolChip {
                    readonly property string name: root.withKey(Tr.tr("Copy the picture"), "Ctrl+C")

                    objectName: "shot-copy"
                    icon: "content_copy"
                    onClicked: root.copy()
                }

                ToolChip {
                    readonly property string name: root.withKey(Tr.tr("Close"), "Esc")

                    objectName: "shot-close"
                    icon: "close"
                    onClicked: root.close()
                }
            }
        }

        StyledText {
            objectName: "shot-hint"
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: groups.implicitWidth
            Layout.bottomMargin: Tokens.padding.extraSmall
            text: root.message || root.hint
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: root.message === "" ? Colours.palette.m3onSurfaceVariant : root.failed ? Colours.palette.m3error : Colours.palette.m3primary
            font: Tokens.font.label.medium
        }
    }
}
