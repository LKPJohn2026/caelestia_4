// caelestia4: the calendars built for real and used with a made-up mouse and keyboard (QtTest's events, sent to this
// window alone): the dashboard's card, the desktop widget and the end-4 bar's clock card. Each step waits for a state,
// never for a time. Run by run.sh; prints PASS/FAIL lines and "LOOP DONE fails=N"
import QtQuick
import QtTest
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets.widgetCanvas
import qs.modules.caelestia.background.pcwidgets.calendar
import qs.modules.caelestia.components
import qs.modules.caelestia.dashboard.dash as Dash
import qs.modules.end4pc.bar as Bar
import qs.services

ShellRoot {
    id: root

    property int fails: 0
    property int at: 0
    property int tries: 0
    property real cardHeight
    property real widgetX
    property bool clicked
    readonly property string today: CalendarEvents.today()

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }

    FloatingWindow {
        implicitWidth: 1000
        implicitHeight: 700

        Item {
            id: box
            anchors.fill: parent

            Item {
                width: 400
                height: card.implicitHeight
                Dash.Calendar {
                    id: card
                    screenState: ScreenState {}
                }
            }
            // (the desktop's: it has the keys that delete a selected widget. Below the dashboard's card)
            WidgetCanvas {
                anchors.fill: parent
                z: -1
                CalendarWidget {
                    id: widget
                    screenWidth: 1000
                    screenHeight: 700
                    scaledScreenWidth: 1000
                    scaledScreenHeight: 700
                    wallpaperScale: 1
                }
            }
            Item { id: clockCard }
            Bar.ClockWidgetPopup { id: popup }
        }
    }

    TestEvent { id: input }
    function click(item) {
        const p = item.mapToItem(box, item.width / 2, item.height / 2);
        input.mouseClick(box, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1);
    }
    function type(text) {
        for (const c of text) input.keyClickChar(c, Qt.NoModifier, -1);
        input.keyClick(Qt.Key_Return, Qt.NoModifier, -1);
    }
    function press(key) { input.keyClick(key, Qt.NoModifier, -1); }
    // Every visible item inside another that a test accepts
    function all(item, test) {
        if (!item.visible || item.opacity === 0) return [];
        const out = test(item) ? [item] : [];
        for (const c of item.children) out.push(...all(c, test));
        return out;
    }
    // (both calendars' cells know their day: the dashboard's as `day`, the widget's as `key`)
    function dashDay(day) { return all(card, i => i.day === day && i.hasEvents !== undefined)[0]; }
    function widgetDay(day) { return all(widget, i => i.key === day && i.opens !== undefined)[0]; }
    function shows(item, text) { return all(item, i => typeof i.text === "string" && i.text.includes(text)).length > 0; }
    function titles(day) { return CalendarEvents.eventsOn(day).map(e => e.title).join(); }

    // [what to wait for, what to do then]
    readonly property var steps: [
        [() => CalendarEvents.loaded && Config.ready && dashDay(today), () => {
            Config.options.calendar.holidays = "VN";
            cardHeight = card.implicitHeight;
            click(dashDay(today));
        }],
        [() => card.dayOpen, () => {
            check(card.selectedDay === today && card.implicitHeight === cardHeight, "dashboard: a click opens the day, in a card of the same size");
            type("9h abc");
            check(titles(today) === "abc", "a typed event is there");
            type("9h");
            check(titles(today) === "abc" && shows(card, "Write what the event is"), "a time alone isn't one, and it says so");
            press(Qt.Key_Escape);
            check(card.dayOpen, "Escape clears the line first");
            press(Qt.Key_Escape);
            check(!card.dayOpen, "then closes the day");
            press(Qt.Key_Right);
            press(Qt.Key_Down);
            press(Qt.Key_Return);
        }],
        [() => card.dayOpen, () => {
            check(CalendarEvents.dateOf(card.selectedDay) - CalendarEvents.dateOf(today) > 7.5 * 86400000, "the arrow keys choose another, Enter opens it");
            card.closeDay();
            // Tet 2026: its days in the month of the dashboard
            card.screenState.dashboardDate = new Date(2026, 1, 1);
        }],
        [() => dashDay("2026-02-17"), () => {
            const day = dashDay("2026-02-17"), other = dashDay("2026-02-10");
            check(day.holidays.join() === "tet1" && other.holidays.length === 0 && day.Accessible.name.includes("Tet: day 1"), "a holiday is marked and said");
            Config.options.calendar.lunarDates = true;
        }],
        [() => card.implicitHeight > cardHeight, () => {
            check(shows(dashDay("2026-02-17"), "1/1"), "lunar dates have room of their own");
            Config.options.calendar.weekNumbers = true;
            check(shows(card, "53") === false && all(card, i => i.modelData?.day && i.text).map(i => i.text).join() === "5,6,7,8,9,10", "week numbers");
        }],
        // ---- the desktop widget
        [() => widgetDay(today), () => {
            check(widgetDay(today).hasEvents, "widget: the same event is a dot there");
            // Any day of the month asks for the same grid (the wide size gives today), each day under its own weekday
            const grids = [1, 14, 25].map(d => widget.getMonthMatrix(new Date(2026, 11, d)));
            check(grids.every(g => g[0][0].key === grids[0][0][0].key) && grids[0][0].map(c => new Date(c.key).getUTCDay()).join() === [0, 1, 2, 3, 4, 5, 6].map(i => (widget.firstDay + i) % 7).join(), "every day stands under its weekday");
            Config.options.background.widgets.calendar.enable = true;
            click(widgetDay(today));
        }],
        [() => widget.dayOpen && !widget.selected, () => {
            check(widget.shownDay === today && shows(widget, "abc"), "a click opens the day with its event");
            check(GlobalStates.desktopWidgetKeyboardFocus, "and asks for the keyboard");
            for (const c of "10h secretx") input.keyClickChar(c, Qt.NoModifier, -1);
            // The day's name at the top, then the card's edge
            click(all(widget, i => i.text === Translation.formatDate(CalendarEvents.dateOf(today), "weekdayMonthDayShort"))[0]);
            clicked = true;
        }],
        [() => clicked && !widget.selected, () => {
            press(Qt.Key_Backspace);
            check(Config.options.background.widgets.calendar.enable && CalendarEvents.drafts[today] === "10h secret", "a click beside the line leaves it the keyboard: Backspace takes a letter, not the widget");
            input.mouseClick(widget, 4, widget.height / 2, Qt.LeftButton, Qt.ControlModifier, -1);
        }],
        [() => !widget.selected, () => {
            press(Qt.Key_Return);
            check(titles(today) === "abc,secret", "a typed event is there");
            GlobalStates.screenLocked = true;
            check(!widget.dayOpen && !GlobalStates.desktopWidgetKeyboardFocus, "locking closes it");
        }],
        [() => widgetDay(today), () => {
            check(!shows(widget, "secret") && widgetDay(today).hasEvents, "locked: a dot, no titles");
            click(widgetDay(today));
            widget.showDay(today);
            check(!widget.dayOpen, "locked: no day opens");
            GlobalStates.screenLocked = false;
            // A drag that begins on a day
            widgetX = widget.x;
            const p = widgetDay(today).mapToItem(box, 14, 14);
            input.mousePress(box, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1);
            for (let i = 1; i <= 12; i++) input.mouseMove(box, p.x + i * 10, p.y, -1, Qt.LeftButton, Qt.NoModifier);
            check(widget.dragging, "a day can be dragged by");
            input.mouseRelease(box, p.x + 120, p.y, Qt.LeftButton, Qt.NoModifier, -1);
            check(widget.x > widgetX + 50 && !widget.dayOpen, "which moves the widget, and opens nothing");
            widget.sizeMode = "2x3";
        }],
        [() => widgetDay(today), () => { widget.showDay(today); }],
        [() => widget.dayOpen && shows(widget, "secret"), () => {
            check(shows(widget, String(new Date().getDate())), "2x3: the day is beside the date");
            widget.sizeMode = "1x2";
            check(!widget.dayOpen, "1x2: too small for a day");
        }],
        [() => widgetDay(today), () => { check(widgetDay(today).hasEvents, "1x2: the week has the dots too"); }],
        // ---- the end-4 bar's clock card
        [() => popup.contentItem, () => {
            clockCard.children = [popup.contentItem];
            CalendarEvents.add(today, "all day");
        }],
        [() => shows(clockCard, "all day"), () => {
            check(shows(clockCard, "23:59") === false, "clock card: today's events");
            CalendarEvents.add(today, "23:59 late");
            check(CalendarEvents.ahead.filter(a => !a.holiday).map(a => a.title).slice(-1)[0] === "late", "the last one of the day comes last");
        }]
    ]

    Timer {
        interval: 20
        running: true
        repeat: true
        // A made-up key or click lets other events in, this timer's too: never a step inside a step
        property bool inStep: false
        onTriggered: {
            if (inStep)
                return;
            inStep = true;
            try {
                turn();
            } finally {
                inStep = false;
            }
        }
        function turn(): void {
            if (root.at === root.steps.length || root.tries > 1500) {
                if (root.at < root.steps.length) root.check(false, `step ${root.at} never came`);
                console.log(`LOOP DONE fails=${root.fails}`);
                Qt.quit();
                return;
            }
            root.tries += 1;
            if (!root.steps[root.at][0]()) return;
            root.tries = 0;
            root.at += 1;
            root.steps[root.at - 1][1]();
        }
    }
}
