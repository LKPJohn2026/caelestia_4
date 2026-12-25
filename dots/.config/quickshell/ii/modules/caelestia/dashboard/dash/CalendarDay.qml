pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs.services as E4 // caelestia4: keep

// caelestia4: one day of the dashboard's calendar, in place of the month: its holidays, its events and a line to add one.
// The line is kept while the dashboard closes and opens again (CalendarEvents.drafts). An event that was deleted stays in
// its place with Undo until another day is shown
Item {
    id: root

    required property string day
    property var deleted: []

    readonly property var holidays: E4.CalendarEvents.holidaysOn(day)
    readonly property string lunar: E4.CalendarEvents.country === "VN" ? E4.CalendarEvents.lunarText(day) : ""
    readonly property var rows: {
        const gone = deleted.map(e => e.id);
        const all = [...E4.CalendarEvents.eventsOn(day).filter(e => !gone.includes(e.id)), ...deleted];
        return all.sort((a, b) => a.time < b.time ? -1 : a.time > b.time ? 1 : 0);
    }

    signal closed
    signal stepped(days: int)

    function add(): void {
        const error = E4.CalendarEvents.add(day, input.text);
        input.errorText = E4.CalendarEvents.errorText(error);
        input.isError = error !== "";
        if (!error)
            input.text = "";
    }

    onDayChanged: {
        deleted = [];
        input.isError = false;
        input.text = E4.CalendarEvents.drafts[day] ?? "";
    }
    Component.onCompleted: {
        input.text = E4.CalendarEvents.drafts[day] ?? "";
        input.forceActiveFocus();
    }

    // (in the line, Escape clears it first)
    Keys.onEscapePressed: root.closed()

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.extraSmall

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            IconButton {
                isRound: true
                icon: "arrow_back"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
                padding: Tokens.padding.small
                Accessible.name: E4.Translation.tr("Back to the month")
                onClicked: root.closed()
            }

            Column {
                Layout.fillWidth: true

                StyledText {
                    width: parent.width
                    text: E4.Translation.formatDate(E4.CalendarEvents.dateOf(root.day), "weekdayMonthDayShort") // (the long form was cut before the day's number)
                    color: Colours.palette.m3primary
                    font: Tokens.font.title.small
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    visible: text !== ""
                    text: root.lunar
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            IconButton {
                isRound: true
                icon: "chevron_left"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
                padding: Tokens.padding.small
                Accessible.name: E4.Translation.tr("Previous day")
                onClicked: root.stepped(-1)
            }

            IconButton {
                isRound: true
                icon: "chevron_right"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
                padding: Tokens.padding.small
                Accessible.name: E4.Translation.tr("Next day")
                onClicked: root.stepped(1)
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            visible: text !== ""
            text: root.holidays.map(k => E4.CalendarEvents.holidayName(k)).join(" · ")
            color: Colours.palette.m3error
            font: Tokens.font.label.medium
            elide: Text.ElideRight
        }

        StyledListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: root.rows

            StyledText {
                anchors.centerIn: parent
                visible: root.rows.length === 0
                text: E4.Translation.tr("No events")
                color: Colours.palette.m3outline
            }

            delegate: RowLayout {
                id: row

                required property var modelData
                readonly property bool gone: root.deleted.some(e => e.id === modelData.id)

                width: ListView.view.width
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.leftMargin: Tokens.padding.small
                    visible: !row.gone
                    text: E4.CalendarEvents.timeText(row.modelData)
                    color: Colours.palette.m3primary
                    font: Tokens.font.label.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: row.gone ? Tokens.padding.small : 0
                    text: row.gone ? E4.Translation.tr("Event deleted") : row.modelData.title
                    color: row.gone ? Colours.palette.m3outline : Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                IconButton {
                    type: IconButton.Text
                    icon: row.gone ? "undo" : "delete"
                    font: Tokens.font.icon.small
                    padding: Tokens.padding.extraSmall
                    Accessible.name: row.gone ? E4.Translation.tr("Undo") : E4.Translation.tr("Delete")
                    onClicked: {
                        const event = row.modelData;
                        if (row.gone) {
                            root.deleted = root.deleted.filter(e => e.id !== event.id);
                            E4.CalendarEvents.restore(event);
                        } else {
                            root.deleted = [...root.deleted, event];
                            E4.CalendarEvents.remove(event.id);
                        }
                    }
                }
            }
        }

        StyledTextField {
            id: input

            Layout.fillWidth: true
            verticalPadding: Tokens.padding.small
            placeholderText: E4.Translation.tr("Add an event, such as 14:00 dentist")
            onTextChanged: E4.CalendarEvents.setDraft(root.day, text)
            onAccepted: root.add()
            Keys.onEscapePressed: {
                if (text)
                    text = "";
                else
                    root.closed();
            }
        }
    }
}
