// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/ClockWidgetPopup.qml; caelestia4 changes: the fork's bar popup (end4pc widgets), the date from the shell's clock, open to-dos counted once, the calendar's events and holidays (CalendarEvents)
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

// caelestia4: the clock's hover card: month, this week, the first open to-dos (this shell's Todo) and uptime. Its
// content exists only while it shows (StyledPopup is a LazyLoader).
StyledPopup {
    id: root
    readonly property var today: DateTime.clock.date
    // Todo.list is a plain JS array; the open items are counted once here, not in every binding below
    readonly property var openTodos: Todo.list.filter(t => !t.done)

    function usageColor(value) {
        if (value > 0.9) return Appearance.colors.colError
        if (value > 0.6) return Appearance.m3colors.m3tertiary
        return Appearance.colors.colPrimary
    }

    ColumnLayout {
        spacing: 8
        width: Appearance.scaled(340)

        Row {
            leftPadding: 5

            Repeater {
                // caelestia4: the year lighter than the month where it comes last ("December| 2026"). Japanese, Korean and
                // Chinese put it first, in one word with the month: one text
                model: {
                    const text = Translation.formatDate(root.today, "monthYear")
                    const m = /^(.+?)(\s*\d{4})$/.exec(text)
                    return m ? [m[1], m[2]] : [text]
                }
                delegate: StyledText {
                    required property string modelData
                    readonly property bool isYear: /^\s*\d{4}$/.test(modelData)
                    textFormat: Text.PlainText
                    text: modelData
                    font.pixelSize: Appearance.font.pixelSize.huge
                    font.weight: isYear ? Font.Normal : Font.Bold
                    color: isYear ? Appearance.colors.colOnSurfaceVariant : Appearance.colors.colOnLayer1
                }
            }
        }

        RowLayout {
            width: parent.width
            spacing: 4

            Repeater {
                model: 7
                delegate: Rectangle {
                    required property int index

                    readonly property var date: {
                        const today = root.today
                        // days since the week began, on the day the language starts it
                        const past = (today.getDay() - Translation.firstDayOfWeek + 7) % 7
                        const d = new Date(today)
                        d.setDate(today.getDate() - past + index)
                        return d
                    }
                    readonly property bool isToday: {
                        const t = root.today
                        return date.getDate()     === t.getDate() &&
                               date.getMonth()    === t.getMonth() &&
                               date.getFullYear() === t.getFullYear()
                    }

                    readonly property string day: CalendarEvents.dayOf(date)
                    readonly property bool holiday: CalendarEvents.holidaysOn(day).length > 0

                    Layout.fillWidth: true
                    implicitHeight: Appearance.scaled(56) // a layout takes a later change of implicitHeight, not of height
                    radius: Appearance.rounding.normal
                    color: isToday
                        ? Appearance.colors.colPrimaryContainer
                        : Appearance.colors.colSurfaceContainerHigh

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2

                        StyledText {
                            textFormat: Text.PlainText
                            Layout.alignment: Qt.AlignHCenter
                            text: Translation.formatDate(date, "weekdayNarrow")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: isToday
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colOnSurfaceVariant
                            font.weight: isToday ? Font.Bold : Font.Normal
                        }

                        StyledText {
                            textFormat: Text.PlainText
                            Layout.alignment: Qt.AlignHCenter
                            text: date.getDate()
                            font.pixelSize: isToday
                                ? Appearance.font.pixelSize.normal
                                : Appearance.font.pixelSize.small
                            font.weight: isToday ? Font.Bold : Font.Normal
                            color: holiday ? Appearance.colors.colError
                                : isToday
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colOnLayer1
                        }
                    }

                    // caelestia4: a day with events
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        visible: CalendarEvents.eventsOn(parent.day).length > 0
                        width: 4
                        height: 4
                        radius: 2
                        color: Appearance.colors.colPrimary
                    }
                }
            }
        }

        // caelestia4: what is left of today: its holiday and the next events
        Column {
            width: parent.width
            spacing: 2
            visible: CalendarEvents.ahead.length > 0

            Repeater {
                model: CalendarEvents.ahead.slice(0, 3)
                delegate: RowLayout {
                    required property var modelData
                    width: parent.width
                    spacing: 6

                    MaterialSymbol {
                        text: modelData.holiday ? "celebration" : "event"
                        iconSize: Appearance.font.pixelSize.normal
                        color: modelData.holiday ? Appearance.colors.colError : Appearance.colors.colPrimary
                    }

                    StyledText {
                        textFormat: Text.PlainText
                        visible: text !== ""
                        text: modelData.time
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    StyledText {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: modelData.title
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Row {
            width: parent.width
            spacing: 6

            Column {
                spacing: 2
                anchors.verticalCenter: parent.verticalCenter

                MaterialShapeWrappedMaterialSymbol {
                    shape: MaterialShape.Shape.Clover4Leaf
                    text: "checklist"
                    iconSize: Appearance.font.pixelSize.large
                    implicitSize: Appearance.scaled(36)
                    color: Appearance.colors.colPrimaryContainer
                    colSymbol: Appearance.colors.colPrimary
                }

                StyledText {
                    textFormat: Text.PlainText
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: `${root.openTodos.length}`
                    font.pixelSize: Appearance.font.pixelSize.huge
                    font.weight: Font.Bold
                    color: Appearance.colors.colPrimary
                }
            }

            Column {
                width: parent.width - Appearance.scaled(36) - 6
                spacing: 2

                Repeater {
                    id: todoRepeater
                    model: Math.min(3, root.openTodos.length)

                    delegate: Rectangle {
                        required property int index
                        readonly property var filteredList: root.openTodos
                        readonly property var todo: filteredList[filteredList.length - 1 - index]
                        readonly property int total: todoRepeater.count
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === total - 1
                        readonly property real bigRadius: Appearance.rounding.normal
                        readonly property real smallRadius: Appearance.rounding.unsharpenmore

                        width: parent.width
                        height: Appearance.scaled(32)
                        topLeftRadius:     isFirst ? bigRadius : smallRadius
                        topRightRadius:    isFirst ? bigRadius : smallRadius
                        bottomLeftRadius:  isLast  ? bigRadius : smallRadius
                        bottomRightRadius: isLast  ? bigRadius : smallRadius
                        color: Appearance.colors.colSurfaceContainerHigh

                        StyledText {
                            textFormat: Text.PlainText
                            anchors {
                                left: parent.left
                                leftMargin: 10
                                verticalCenter: parent.verticalCenter
                                right: parent.right
                                rightMargin: 10
                            }
                            text: `    ${todo.content} `
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: Appearance.scaled(64)
                    visible: root.openTodos.length === 0
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colSurfaceContainerHigh

                    StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("No pending tasks")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            implicitHeight: uptimeRow.implicitHeight // as tall as its text
            color: "transparent"

            RowLayout {
                id: uptimeRow
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    text: "timelapse"
                    iconSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    text: Translation.tr("System Uptime")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    text: "•"
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    textFormat: Text.PlainText
                    text: DateTime.uptime
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }
}