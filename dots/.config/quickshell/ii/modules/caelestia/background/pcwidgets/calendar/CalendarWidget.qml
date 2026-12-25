import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
;import qs.modules.common.functions
import qs.modules.common.widgets.widgetCanvas
import qs.modules.caelestia.background.pcwidgets
import "../../../../../services/calendar/days.js" as Days

AbstractBackgroundWidget {
    id: root
    configEntryName: "calendar"
    hoverEnabled: true

    readonly property real cardSpacing: 12
    readonly property real singleWidth: 132
    readonly property real cardHeight: 120

    readonly property real snapWidth1: singleWidth            
    readonly property real snapWidth2: singleWidth * 2 + cardSpacing  
    readonly property real snapWidth3: singleWidth * 3 + cardSpacing * 2

    property string sizeMode: root.configEntry.sizeMode ?? "2x2"

    property real widgetWidth: {
        switch (root.sizeMode) {
            case "1x1": return snapWidth1
            case "2x3": return snapWidth3
            default:    return snapWidth2
        }
    }

    function modeForWidth(value) {
        var mid1 = (snapWidth1 + snapWidth2) / 2
        if (value < mid1) return "1x1"
        return root.sizeMode === "1x2" ? "1x2" : "2x2"
    }

    readonly property real heightToggleFraction: 0.3
    readonly property real heightToggleDelta: (root.cardHeight * 2 + root.cardSpacing - root.cardHeight) * root.heightToggleFraction

    function modeForDrag(dx, dy, startWidth) {
        var mid1 = (root.snapWidth1 + root.snapWidth2) / 2
        var mid2 = (root.snapWidth2 + root.snapWidth3) / 2
        var newWidth = startWidth + dx

        if (newWidth < mid1) return "1x1"
        if (newWidth >= mid2) return "2x3"

        if (root.sizeMode === "1x1") {
            return dy > root.heightToggleDelta ? "2x2" : "1x2"
        }
        if (dy > root.heightToggleDelta) return "2x2"
        if (dy < -root.heightToggleDelta) return "1x2"
        return root.sizeMode === "2x3" ? "2x2" : root.sizeMode
    }

    property int monthShift: 0
    // caelestia4: the day follows the clock (new Date() alone stayed on the day the widget was made); the key changes
    // once a day, so the grid isn't rebuilt every minute
    readonly property string dayKey: Qt.formatDate(DateTime.clock.date, "yyyy-MM-dd")
    readonly property var today: {
        const p = dayKey.split("-").map(Number)
        return new Date(p[0], p[1] - 1, p[2])
    }
    // caelestia4: the week starts on the day the language starts it (0 = Sunday)
    readonly property int firstDay: Translation.firstDayOfWeek
    // 1 January 2023 was a Sunday
    readonly property var weekdayNames: [0, 1, 2, 3, 4, 5, 6].map(i => Translation.formatDate(new Date(2023, 0, 1 + (root.firstDay + i) % 7), "weekdayNarrow"))

    property var viewingDate: {
        let d = new Date(root.today)
        d.setDate(1)
        d.setMonth(d.getMonth() + monthShift)
        return d
    }

    function getMonthMatrix(date) {
        const year  = date.getFullYear()
        const month = date.getMonth()
        // caelestia4: every cell knows its date, the days of the months beside this one too
        const first = Days.number(year, month + 1, 1)
        const startOffset = ((first + 1) % 7 - root.firstDay + 7) % 7 // (first, not date: that can be any day of the month)
        let cells = []
        for (let i = 0; i < 42; i++) {
            const [y, m, d] = Days.date(first - startOffset + i)
            const key = Days.key(y, m, d)
            const currentMonth = m === month + 1
            cells.push({ key: key, day: d, currentMonth: currentMonth, isToday: currentMonth && key === root.dayKey })
        }

        let weeks = []
        for (let i = 0; i < cells.length; i += 7)
            weeks.push(cells.slice(i, i + 7))
        return weeks
    }

    function getCurrentWeek() {
        const matrix = getMonthMatrix(viewingDate)
        for (let w = 0; w < matrix.length; w++) {
            if (matrix[w].some(c => c.isToday)) return matrix[w]
        }
        return matrix[0]
    }

    property var weeks: getMonthMatrix(viewingDate)

    // caelestia4: a day that is open in place of the month (CalendarWidgetDay). Only in the two sizes that have room for it,
    // and never while the screen is locked: the widgets can show there, and what the events are is nobody else's business
    // (the dots and the holidays stay)
    property bool dayOpen: false
    property string shownDay: ""
    readonly property bool canOpenDay: (sizeMode === "2x2" || sizeMode === "2x3") && !GlobalStates.screenLocked
    onCanOpenDayChanged: if (!canOpenDay) dayOpen = false
    onDayOpenChanged: GlobalStates.desktopWidgetKeyboardFocus = dayOpen
    Component.onDestruction: if (root.dayOpen) GlobalStates.desktopWidgetKeyboardFocus = false

    // The day under a click. Asked here, as a MouseArea or a TapHandler in the cell would keep the widget from being
    // dragged by a day
    onClicked: mouse => {
        if (mouse.button !== Qt.LeftButton || (mouse.modifiers & Qt.ControlModifier)) return
        const cell = dayAt(card, mouse.x, mouse.y)
        if (cell) root.showDay(cell.key)
    }
    function dayAt(item, x, y) {
        if (!item.visible) return null
        if (item instanceof DayCell) return item.opens && item.contains(item.mapFromItem(root, x, y)) ? item : null
        for (const child of item.children) {
            const cell = dayAt(child, x, y)
            if (cell) return cell
        }
        return null
    }

    function showDay(key) {
        if (!root.canOpenDay) return
        root.shownDay = key
        root.dayOpen = true
        Qt.callLater(root.backToLine)
    }

    // A press on the widget takes the keyboard from the day's line, and a click selects the widget: the next Backspace,
    // meant for the text, would take the calendar off the desktop. So while a day is open neither stays (called later,
    // as AbstractWidget does its part in the click, which comes after the release)
    signal lineWanted
    onReleased: mouse => {
        if (root.dayOpen && mouse.button === Qt.LeftButton) Qt.callLater(root.backToLine)
    }
    function backToLine() {
        if (!root.dayOpen) return
        root.selected = false
        root.lineWanted()
    }

    implicitWidth:  card.implicitWidth
    implicitHeight: card.implicitHeight

    Behavior on widgetWidth {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    component DayCell: Rectangle {
        id: cell
        property int day: 0
        property bool currentMonth: true
        property bool isToday: false
        property bool bold: false
        // caelestia4: its date, a dot for its events, a day off in red. `opens`: a click opens it (the widget's onClicked)
        property string key: ""
        property bool opens: false
        readonly property bool hasEvents: key !== "" && CalendarEvents.eventsOn(key).length > 0
        readonly property bool holiday: key !== "" && CalendarEvents.holidaysOn(key).length > 0

        implicitWidth: 28
        implicitHeight: 28
        radius: 14
        color: isToday ? Appearance.colors.colPrimary : "transparent"

        Accessible.role: opens ? Accessible.Button : Accessible.StaticText
        Accessible.name: key !== "" ? CalendarEvents.spoken(key) : ""

        StyledText {
            anchors.centerIn: parent
            text: parent.day
            font.pixelSize: Appearance.font.basePixelSize.smaller
            font.weight: parent.bold || parent.isToday ? Font.Bold : Font.Normal
            color: parent.isToday
                ? Appearance.colors.colOnPrimary
                : parent.holiday ? Appearance.colors.colError
                : Appearance.colors.colOnPrimaryContainer
            opacity: parent.currentMonth ? 1.0 : 0.3
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 2
            visible: cell.hasEvents
            width: 4
            height: 4
            radius: 2
            color: cell.isToday ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
            opacity: cell.currentMonth ? 1.0 : 0.3
        }

        HoverHandler {
            enabled: cell.opens
            cursorShape: Qt.PointingHandCursor
        }
    }

    WidgetCard {
        id: card
        implicitWidth: root.widgetWidth
        implicitHeight: root.sizeMode === "1x1" ? root.cardHeight
                      : root.sizeMode === "1x2" ? root.cardHeight
                      : root.cardHeight * 2 + root.cardSpacing
        widget: root

        Loader {
            anchors.fill: parent
            sourceComponent: {
                if (root.sizeMode === "1x1") return oneByOneContent
                if (root.sizeMode === "1x2") return oneByTwoContent
                if (root.sizeMode === "2x3") return twoByThreeContent
                return twoByTwoContent
            }
        }

        // caelestia4: over the whole month in 2x2; 2x3 has it in place of its right part, below
        Loader {
            anchors { fill: parent; margins: 14 }
            active: root.dayOpen && root.sizeMode === "2x2"
            sourceComponent: dayPage
        }

        Component {
            id: dayPage
            CalendarWidgetDay {
                id: openDay
                day: root.shownDay
                onClosed: root.dayOpen = false

                Connections {
                    target: root
                    function onLineWanted() { openDay.takeKeyboard() }
                }
            }
        }

        // 1x1
        Component {
            id: oneByOneContent
            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding?.verylarge ?? 30
                color: "transparent"

                ColumnLayout {
                    anchors { fill: parent; margins: 0 }
                    spacing: 0

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: parent.height * 0.35
                        color: Appearance.colors.colPrimary
                        topLeftRadius: card.radius
                        topRightRadius: card.radius

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            StyledText {
                                text: Translation.locale.toString(root.today, "MMM").toUpperCase()
                                font.pixelSize: Appearance.font.basePixelSize.normal
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnPrimary
                            }
                            StyledText {
                                text: Translation.formatDate(root.today, "weekdayShort").toUpperCase()
                                font.pixelSize: Appearance.font.basePixelSize.normal
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnPrimary
                                opacity: 0.7
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        StyledText {
                            anchors.centerIn: parent
                            text: root.today.getDate()
                            font.pixelSize: 60
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }
            }
        }

        // 1x2
        Component {
            id: oneByTwoContent
            ColumnLayout {
                anchors { fill: parent; margins: 14 }
                spacing: 8

                Rectangle {
                    Layout.leftMargin: 3
                    implicitHeight: 28
                    implicitWidth: monthText.implicitWidth + 20
                    radius: Appearance.rounding.full
                    color: Appearance.colors.colPrimary

                    StyledText {
                        id: monthText
                        anchors.centerIn: parent
                        text: Translation.formatDate(root.today, "monthYear")
                        font.pixelSize: Appearance.font.basePixelSize.small
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnPrimary
                    }
                }

                Grid {
                    columns: 7
                    rowSpacing: 4
                    columnSpacing: 0
                    Layout.fillWidth: true
                    Layout.topMargin: 4

                    Repeater {
                        model: root.weekdayNames
                        delegate: Item {
                            implicitWidth: (card.implicitWidth - 28) / 7
                            implicitHeight: 20
                            StyledText {
                                anchors.centerIn: parent
                                text: modelData
                                font.pixelSize: Appearance.font.basePixelSize.smaller
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnPrimaryContainer
                                opacity: 0.5
                            }
                        }
                    }

                    Repeater {
                        model: root.getCurrentWeek()
                        delegate: Item {
                            required property var modelData
                            implicitWidth: (card.implicitWidth - 28) / 7
                            implicitHeight: 28

                            DayCell {
                                anchors.centerIn: parent
                                key: modelData.key
                                day: modelData.day
                                currentMonth: modelData.currentMonth
                                isToday: modelData.isToday
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }

        // 2x2
        Component {
            id: twoByTwoContent
            ColumnLayout {
                anchors { fill: parent; margins: 16 }
                spacing: 4
                visible: !root.dayOpen

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    StyledText {
                        Layout.fillWidth: true
                        font.pixelSize: Appearance.font.basePixelSize.normal
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnPrimaryContainer
                        text: Translation.formatDate(root.viewingDate, "monthYear")
                    }

                    Rectangle {
                        implicitWidth: 26; implicitHeight: 26; radius: 13
                        color: "transparent"
                        border.width: 1
                        border.color: Appearance.colors.colPrimary
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "chevron_left"
                            iconSize: Appearance.font.basePixelSize.normal
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.monthShift--
                        }
                    }

                    Rectangle {
                        implicitWidth: 26; implicitHeight: 26; radius: 13
                        color: "transparent"
                        border.width: 1
                        border.color: Appearance.colors.colPrimary
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "chevron_right"
                            iconSize: Appearance.font.basePixelSize.normal
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.monthShift++
                        }
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 4
                    Repeater {
                        model: root.weekdayNames
                        delegate: StyledText {
                            Layout.preferredWidth: 28
                            horizontalAlignment: Text.AlignHCenter
                            font.pixelSize: Appearance.font.basePixelSize.smaller
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnPrimaryContainer
                            opacity: 0.6
                            text: modelData
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.8)
                    radius: (Appearance.rounding?.verylarge ?? 30) - 8

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: -3

                        Repeater {
                            model: root.weeks
                            delegate: RowLayout {
                                required property var modelData
                                spacing: 4
                                Repeater {
                                    model: parent.modelData
                                    delegate: DayCell {
                                        required property var modelData
                                        day: modelData.day
                                        currentMonth: modelData.currentMonth
                                        isToday: modelData.isToday
                                        key: modelData.key
                                        opens: root.canOpenDay
                                        Accessible.onPressAction: root.showDay(key)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // 2x3
        Component {
            id: twoByThreeContent
            RowLayout {
                anchors { fill: parent; margins: 16 }
                spacing: 16

                ColumnLayout {
                    Layout.preferredWidth: 110
                    Layout.fillHeight: true
                    spacing: 2

                    MaterialShapeWrappedMaterialSymbol {
                        shape: MaterialShape.Shape.Gem
                        color: Appearance.colors.colPrimary
                        colSymbol: Appearance.colors.colOnPrimary
                        text: "calendar_month"
                        iconSize: 22
                        fill: 1
                        padding: 6
                        implicitWidth: 44
                        implicitHeight: 44
                    }

                    Item { Layout.fillHeight: true }

                    StyledText {
                        text: Translation.formatDate(root.today, "month").toUpperCase()
                        font.pixelSize: Appearance.font.basePixelSize.normal
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnPrimaryContainer
                        opacity: 0.6
                    }
                    StyledText {
                        text: Translation.formatDate(root.today, "weekday")
                        font.pixelSize: Appearance.font.basePixelSize.larger
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnPrimaryContainer
                        opacity: 0.8
                    }

                    StyledText {
                        text: root.today.getDate()
                        font.pixelSize: 66
                        font.weight: Font.Bold
                        color: Appearance.colors.colPrimary
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.8)
                    radius: (Appearance.rounding?.verylarge ?? 30) - 8

                    Loader {
                        anchors { fill: parent; margins: 10 }
                        active: root.dayOpen
                        sourceComponent: dayPage
                    }

                    ColumnLayout {
                        anchors { fill: parent; margins: 10 }
                        spacing: 4
                        visible: !root.dayOpen

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 10
                            spacing: 4
                            Repeater {
                                model: root.weekdayNames
                                delegate: StyledText {
                                    Layout.preferredWidth: 24
                                    horizontalAlignment: Text.AlignHCenter
                                    font.pixelSize: Appearance.font.basePixelSize.smaller
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnPrimaryContainer
                                    opacity: 0.6
                                    text: modelData
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillHeight: true
                            Layout.alignment: Qt.AlignHCenter
                            spacing: -3

                            Repeater {
                                model: root.getMonthMatrix(root.today)
                                delegate: RowLayout {
                                    required property var modelData
                                    spacing: 4
                                    Repeater {
                                        model: parent.modelData
                                        delegate: DayCell {
                                            required property var modelData
                                            day: modelData.day
                                            currentMonth: modelData.currentMonth
                                            isToday: modelData.isToday
                                            key: modelData.key
                                            opens: root.canOpenDay
                                            Accessible.onPressAction: root.showDay(key)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        ResizeHandler {
            anchorItem: card
            hoverActive: root.containsMouse
            locked: Config.options.background.widgetsLocked
            currentWidth: root.widgetWidth
            resizeMode: "diagonal"
            onResizedXY: (dx, dy, startWidth) => { root.sizeMode = root.modeForDrag(dx, dy, startWidth) }
            onResizeFinished: {
                root.configEntry.sizeMode = root.sizeMode
            }
        }
    }
}
