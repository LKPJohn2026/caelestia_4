import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// caelestia4: one day of the desktop calendar, in place of its month: its holidays, its events and a line to add one, as
// in the dashboard's calendar (which can't be opened while a preset's end-4 bar is up). CalendarWidget opens it and
// closes it when the screen locks
ColumnLayout {
    id: root

    required property string day
    signal closed

    spacing: 4

    function add() {
        const error = CalendarEvents.add(root.day, input.text)
        errorText.text = CalendarEvents.errorText(error)
        if (!error) input.text = ""
    }

    function takeKeyboard() {
        input.forceActiveFocus()
    }

    Component.onCompleted: {
        input.text = CalendarEvents.drafts[root.day] ?? ""
        root.takeKeyboard()
    }

    CalendarDayRows {
        id: list
        day: root.day
    }

    component IconMark: MaterialSymbol {
        id: mark
        property string name
        signal clicked

        iconSize: Appearance.font.basePixelSize.normal
        color: Appearance.colors.colOnPrimaryContainer
        Accessible.role: Accessible.Button
        Accessible.name: mark.name
        Accessible.onPressAction: mark.clicked()

        MouseArea {
            anchors.fill: parent
            anchors.margins: -5
            cursorShape: Qt.PointingHandCursor
            onClicked: mark.clicked()
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        IconMark {
            text: "arrow_back"
            name: Translation.tr("Back to the month")
            onClicked: root.closed()
        }

        StyledText {
            Layout.fillWidth: true
            text: Translation.formatDate(CalendarEvents.dateOf(root.day), "weekdayMonthDayShort")
            font.pixelSize: Appearance.font.basePixelSize.small
            font.weight: Font.Medium
            color: Appearance.colors.colOnPrimaryContainer
            elide: Text.ElideRight
        }
    }

    StyledText {
        Layout.fillWidth: true
        visible: text !== ""
        text: CalendarEvents.holidaysOn(root.day).map(k => CalendarEvents.holidayName(k)).join(" · ")
        font.pixelSize: Appearance.font.basePixelSize.smaller
        color: Appearance.colors.colError
        elide: Text.ElideRight
    }

    StyledListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 4
        model: list.rows

        StyledText {
            anchors.centerIn: parent
            visible: list.rows.length === 0
            text: Translation.tr("No events")
            font.pixelSize: Appearance.font.basePixelSize.smaller
            color: Appearance.colors.colOnPrimaryContainer
            opacity: 0.6
        }

        delegate: RowLayout {
            id: row
            required property var modelData

            width: ListView.view.width
            spacing: 6

            StyledText {
                visible: !row.modelData.gone
                text: CalendarEvents.timeText(row.modelData.event)
                font.pixelSize: Appearance.font.basePixelSize.smaller
                font.weight: Font.Bold
                color: Appearance.colors.colPrimary
            }

            StyledText {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: row.modelData.gone ? Translation.tr("Event deleted") : row.modelData.event.title
                font.pixelSize: Appearance.font.basePixelSize.smaller
                color: Appearance.colors.colOnPrimaryContainer
                opacity: row.modelData.gone ? 0.6 : 1
                elide: Text.ElideRight
            }

            IconMark {
                Layout.rightMargin: 4
                text: row.modelData.gone ? "undo" : "delete"
                name: row.modelData.gone ? Translation.tr("Undo") : Translation.tr("Delete")
                onClicked: list.toggle(row.modelData)
            }
        }
    }

    StyledText {
        id: errorText
        Layout.fillWidth: true
        visible: text !== ""
        font.pixelSize: Appearance.font.basePixelSize.smaller
        color: Appearance.colors.colError
        elide: Text.ElideRight
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 32
        radius: Appearance.rounding.normal
        color: Appearance.colors.colSurfaceContainerLow

        TextField {
            id: input
            ContextMenu.menu: StyledTextEditMenu { editor: input }
            anchors.fill: parent
            leftPadding: 10
            rightPadding: 10
            topPadding: 0
            bottomPadding: 0
            verticalAlignment: TextInput.AlignVCenter
            font.pixelSize: Appearance.font.basePixelSize.smaller
            font.family: Appearance.font.family.main
            color: Appearance.colors.colOnSurface
            placeholderText: Translation.tr("Add an event, such as 14:00 dentist")
            placeholderTextColor: Appearance.colors.colOnSurfaceVariant
            background: null
            onTextChanged: CalendarEvents.setDraft(root.day, text)
            onTextEdited: errorText.text = ""
            // (a window clicked meanwhile took the keyboard)
            onPressed: GlobalStates.desktopWidgetKeyboardFocus = true
            onAccepted: root.add()
            Keys.onEscapePressed: {
                if (text) text = ""
                else root.closed()
            }
        }
    }
}
