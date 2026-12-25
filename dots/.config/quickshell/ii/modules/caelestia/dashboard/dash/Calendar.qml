pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.components.effects
import qs.modules.caelestia.adapters
import qs.services as E4 // caelestia4: Translation (dates in the language's own order), CalendarEvents
import qs.modules.common as E4C // caelestia4: keep (calendar.lunarDates and weekNumbers)
import "../../../../services/calendar/days.js" as Days

CustomMouseArea {
    id: root

    required property ScreenState screenState

    property date currentDate: screenState.dashboardDate
    readonly property int currMonth: currentDate.getMonth()
    readonly property int currYear: currentDate.getFullYear()
    readonly property int nonAnimCurrMonth: screenState.dashboardDate.getMonth()
    readonly property int nonAnimCurrYear: screenState.dashboardDate.getFullYear()

    readonly property int animDirection: screenState.dashboardDate > currentDate ? -1 : 1
    property real animTranslate
    property real animOpacity: 1

    // caelestia4: events, holidays and lunar dates (services/CalendarEvents.qml). A click on a day, or Enter on the one
    // the arrow keys chose, opens it in this same card (CalendarDay), which keeps its size
    property string selectedDay // "yyyy-MM-dd"; "" until a day was chosen
    property bool dayOpen
    readonly property bool lunarDates: E4C.Config.options.calendar.lunarDates
    readonly property bool weekNumbers: E4C.Config.options.calendar.weekNumbers

    function openDay(day: string): void {
        selectedDay = day;
        dayOpen = true;
    }

    function closeDay(): void {
        dayOpen = false;
        monthArea.forceActiveFocus();
    }

    // Chooses the day so many days on, and shows its month
    function moveDay(days: int): void {
        selectedDay = selectedDay ? Days.step(selectedDay, days) : E4.CalendarEvents.today();
        const [y, m] = Days.parse(selectedDay);
        if (y !== nonAnimCurrYear || m !== nonAnimCurrMonth + 1)
            screenState.dashboardDate = new Date(y, m - 1, 1);
    }

    function onWheel(event: WheelEvent): void {
        if (dayOpen)
            return;
        if (event.angleDelta.y > 0)
            screenState.dashboardDate = new Date(nonAnimCurrYear, nonAnimCurrMonth - 1, 1);
        else if (event.angleDelta.y < 0)
            screenState.dashboardDate = new Date(nonAnimCurrYear, nonAnimCurrMonth + 1, 1);
    }

    anchors.left: parent.left
    anchors.right: parent.right
    implicitHeight: inner.implicitHeight + inner.anchors.margins * 2

    acceptedButtons: Qt.MiddleButton
    onClicked: {
        if (!root.dayOpen)
            root.screenState.dashboardDate = new Date();
    }

    // caelestia4: dashboardDate is set when the shell starts, so a shell that ran into a new month opened on the old one
    Component.onCompleted: {
        const now = new Date();
        if (nonAnimCurrMonth !== now.getMonth() || nonAnimCurrYear !== now.getFullYear())
            screenState.dashboardDate = now;
    }

    Anim {
        id: trOutAnim

        running: false
        target: root
        property: "animTranslate"
        to: root.Tokens.padding.extraLarge * root.animDirection
        type: Anim.FastSpatial
    }

    Behavior on currentDate {
        SequentialAnimation {
            ParallelAnimation {
                ScriptAction {
                    script: Qt.callLater(() => trOutAnim.start())
                }
                Anim {
                    target: root
                    property: "animOpacity"
                    to: 0
                    type: Anim.FastEffects
                }
            }
            ScriptAction {
                script: {
                    trOutAnim.complete();
                    root.animTranslate = root.Tokens.padding.extraLarge * -root.animDirection;
                }
            }
            PropertyAction {}
            ParallelAnimation {
                Anim {
                    target: root
                    property: "animTranslate"
                    to: 0
                    type: Anim.DefaultSpatial
                }
                Anim {
                    target: root
                    property: "animOpacity"
                    to: 1
                    type: Anim.DefaultEffects
                }
            }
        }
    }

    ColumnLayout {
        id: inner

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.extraSmall

        // caelestia4: still there under an open day, so the card stays as large as it is
        opacity: root.dayOpen ? 0 : 1
        enabled: !root.dayOpen

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        RowLayout {
            id: monthNavigationRow

            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            IconButton {
                isRound: true
                icon: "chevron_left"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
                padding: Tokens.padding.small
                onClicked: root.screenState.dashboardDate = new Date(root.nonAnimCurrYear, root.nonAnimCurrMonth - 1, 1)
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                implicitWidth: monthYearDisplay.implicitWidth + Tokens.padding.large * 2
                implicitHeight: monthYearDisplay.implicitHeight + Tokens.padding.extraSmall * 2

                StateLayer {
                    color: Colours.palette.m3primary
                    radius: pressed ? Tokens.rounding.small : height / 2
                    disabled: {
                        const now = new Date();
                        return root.nonAnimCurrMonth === now.getMonth() && root.nonAnimCurrYear === now.getFullYear();
                    }
                    onClicked: root.screenState.dashboardDate = new Date()

                    Behavior on radius {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                StyledText {
                    id: monthYearDisplay

                    opacity: root.animOpacity
                    transform: Translate {
                        x: root.animTranslate
                    }

                    anchors.centerIn: parent
                    // caelestia4: not grid.title, which is always month then year ("12月 2026") and misses some language changes
                    text: E4.Translation.formatDate(new Date(root.currYear, root.currMonth, 1), "monthYear")
                    color: Colours.palette.m3primary
                    font: Tokens.font.title.builders.small.capitalisation(Font.Capitalize).build()
                }
            }

            IconButton {
                isRound: true
                icon: "chevron_right"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
                padding: Tokens.padding.small
                onClicked: root.screenState.dashboardDate = new Date(root.nonAnimCurrYear, root.nonAnimCurrMonth + 1, 1)
            }
        }

        DayOfWeekRow {
            id: daysRow

            Layout.fillWidth: true
            Layout.leftMargin: weekColumn.space
            locale: grid.locale

            delegate: StyledText {
                required property var model

                horizontalAlignment: Text.AlignHCenter
                text: model.shortName
                font: Tokens.font.body.builders.small.weight(Font.Medium).build()
                color: (model.day === 0 || model.day === 6) ? Colours.palette.m3tertiary : Colours.palette.m3onSurface
            }
        }

        Item {
            id: monthArea

            Layout.fillWidth: true
            Layout.leftMargin: weekColumn.space
            // caelestia4: six rows of its cells: the grid's own height doesn't follow a cell that grows (lunar dates)
            readonly property real cellHeight: grid.contentItem.children.find(c => c.day)?.implicitHeight ?? 0
            implicitHeight: cellHeight * 6 + grid.spacing * 5

            // caelestia4: Tab comes here, the arrow keys choose a day, Enter opens it
            activeFocusOnTab: true
            Accessible.role: Accessible.Table
            Accessible.name: monthYearDisplay.text
            Keys.onLeftPressed: root.moveDay(-1)
            Keys.onRightPressed: root.moveDay(1)
            Keys.onUpPressed: root.moveDay(-7)
            Keys.onDownPressed: root.moveDay(7)
            Keys.onReturnPressed: root.openDay(root.selectedDay || E4.CalendarEvents.today())
            Keys.onEnterPressed: root.openDay(root.selectedDay || E4.CalendarEvents.today())

            opacity: root.animOpacity
            transform: Translate {
                x: root.animTranslate
            }

            // caelestia4: the number of each row's week (calendar.weekNumbers), beside the grid
            Item {
                id: weekColumn

                readonly property real space: root.weekNumbers ? widest.implicitWidth + Tokens.spacing.small : 0

                x: -space
                width: space
                height: parent.height
                visible: root.weekNumbers

                StyledText {
                    id: widest

                    visible: false
                    text: grid.locale.toString(53)
                    font: Tokens.font.label.small
                }

                Repeater {
                    // The first day of each row
                    model: root.weekNumbers ? grid.contentItem.children.filter(c => c.day).filter((c, i) => i % 7 === 0) : []

                    StyledText {
                        required property Item modelData

                        y: modelData.y + (modelData.height - height) / 2
                        text: grid.locale.toString(Days.weekOfRow(modelData.day))
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        Accessible.ignored: true
                    }
                }
            }

            MonthGrid {
                id: grid

                month: root.currMonth
                year: root.currYear

                anchors.fill: parent

                spacing: 3
                locale: Tr.locale // upstream 4b1dae84: the shell's language, not the process locale

                delegate: Item {
                    id: dayItem

                    required property var model
                    // caelestia4: from the numbers, not model.date, which is another day where the clock is behind UTC
                    readonly property string day: Days.key(model.year, model.month + 1, model.day)
                    readonly property var holidays: E4.CalendarEvents.holidaysOn(day)
                    readonly property bool hasEvents: E4.CalendarEvents.eventsOn(day).length > 0

                    implicitWidth: implicitHeight
                    implicitHeight: number.implicitHeight + Tokens.padding.small + (root.lunarDates ? lunar.implicitHeight : 0)

                    Accessible.role: Accessible.Button
                    Accessible.name: E4.CalendarEvents.spoken(day)
                    Accessible.onPressAction: root.openDay(day)

                    StateLayer {
                        anchors.fill: undefined
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height + Tokens.padding.large)
                        height: parent.height
                        radius: height / 2
                        onClicked: root.openDay(dayItem.day)
                    }

                    // The day the arrow keys are on
                    StyledRect {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height + Tokens.padding.large)
                        height: parent.height
                        radius: height / 2
                        color: "transparent"
                        border.width: 2
                        border.color: Colours.palette.m3secondary
                        visible: monthArea.activeFocus && root.selectedDay === dayItem.day
                    }

                    StyledText {
                        id: lunar

                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: number.bottom
                        visible: root.lunarDates
                        text: root.lunarDates ? E4.CalendarEvents.lunarShort(dayItem.day) : ""
                        color: Colours.palette.m3outline
                        opacity: number.opacity
                        font: Tokens.font.label.small
                    }

                    StyledRect {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        visible: dayItem.hasEvents
                        width: 4
                        height: 4
                        radius: 2
                        color: Colours.palette.m3primary
                        opacity: number.opacity
                    }

                    StyledText {
                        id: number

                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Tokens.padding.small / 2

                        horizontalAlignment: Text.AlignHCenter
                        text: grid.locale.toString(dayItem.model.day)
                        color: {
                            // caelestia4: a day off, over the weekend's colour
                            if (dayItem.holidays.length > 0)
                                return Colours.palette.m3error;
                            if (Days.isWeekend(dayItem.day))
                                return Colours.palette.m3tertiary;

                            return Colours.palette.m3onSurfaceVariant;
                        }
                        opacity: dayItem.model.today || dayItem.model.month === grid.month ? 1 : 0.4
                        font: Tokens.font.body.small
                    }
                }
            }

            MaterialShape {
                id: todayIndicator

                readonly property Item todayItem: grid.contentItem.children.find(c => c.model.today) ?? null
                property Item today

                onTodayItemChanged: {
                    if (todayItem)
                        today = todayItem;
                }

                x: today ? today.x + (today.width - implicitWidth) / 2 : 0
                y: today ? today.y - Tokens.padding.extraSmall - 1 : 0

                implicitSize: today ? Math.max(today.implicitWidth, today.implicitHeight) + Tokens.padding.extraSmall * 2 : 0
                shape: MaterialShape.Sunny

                clip: true
                color: Colours.palette.m3primary

                opacity: todayItem ? 1 : 0

                Colouriser {
                    x: -todayIndicator.x
                    y: -todayIndicator.y

                    implicitWidth: grid.width
                    implicitHeight: grid.height

                    source: grid
                    sourceColor: Colours.palette.m3onSurface
                    colorizationColor: Colours.palette.m3onPrimary
                }
            }
        }
    }
    // caelestia4: a day, over the month
    Loader {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        active: root.dayOpen

        sourceComponent: CalendarDay {
            day: root.selectedDay
            onClosed: root.closeDay()
            onStepped: days => root.moveDay(days)
        }
    }
}
