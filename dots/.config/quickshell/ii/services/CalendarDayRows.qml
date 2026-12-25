import QtQuick

// caelestia4: the events of one day as a list shows them (the dashboard's day and the desktop calendar's): one that was
// deleted keeps its place, for an Undo, until another day is shown
QtObject {
    id: root

    required property string day
    property var deleted: []

    // [{event, gone}], all day first, then by time
    readonly property var rows: {
        const ids = deleted.map(e => e.id);
        const all = [...CalendarEvents.eventsOn(day).filter(e => !ids.includes(e.id)), ...deleted];
        return all.sort((a, b) => a.time < b.time ? -1 : a.time > b.time ? 1 : 0).map(event => ({
                    event,
                    gone: ids.includes(event.id)
                }));
    }

    function toggle(row: var): void {
        if (row.gone) {
            deleted = deleted.filter(e => e.id !== row.event.id);
            CalendarEvents.restore(row.event);
        } else {
            deleted = [...deleted, row.event];
            CalendarEvents.remove(row.event.id);
        }
    }

    // (only when there is one: `rows` reads the day, and would be told to begin again while it does)
    onDayChanged: {
        if (deleted.length > 0)
            deleted = [];
    }
}
