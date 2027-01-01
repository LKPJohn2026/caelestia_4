// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DocktoPanel.qml; caelestia4 changes: reads end4pc.bar and end4pc.dock and End4PcAppearance, launches only through TaskbarApps (AppLauncher, installed desktop entry), no fuzzy entry lookup, pins without an entry hidden, a right click opens the dock's menu (no pin or unpin at once), reorder through DockPins and pin and unpin through that menu (kept per preset), PcRippleButton, no style editor
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Widgets

// caelestia4: the bar item "docktoPanel": the dock's apps inside the bar (pinned apps, a separator, then apps with an
// open window). It reads the preset's dock pins (end4pc.dock.pinnedApps) whether or not the dock itself is on.
// - Pins are untrusted preset input: only pins TaskbarApps shows are drawn (an installed desktop entry, or a window of
//   that app open); hidden ones stay in the list and keep their place when the shown ones are dragged. Starting an
//   app is only TaskbarApps.launch (AppLauncher with the installed entry); a pin is never run as a command and no
//   entry is guessed from its name (critique D1).
// - Right click opens the dock's menu for that app (widgets/DockContextMenu.qml: new window, move to a workspace, pin
//   or unpin, close), for a pinned and for a running app; pinning is only in that menu. Drag reorders. Pins and their
//   order go through DockPins: shown at once and kept for the preset in use (preset-import --set-pins). When they can
//   only change for now, or an app cannot be pinned (no installed entry: its pin would be hidden), DockPins' toast
//   says why.
// - The menu behaves as a tray icon's on this bar (SysTray.qml), by the same means: this item is
//   PopoutControl.openTray while it is open, and hears of a press on the bar through barPressed.
// - The fork's right-press-and-hold opened its bar style editor, which writes the config; not ported (plan D5).
Item {
    id: root

    property real iconSize:      Appearance.scaled(23)
    property real btnSize:       Appearance.scaled(28)
    property real btnSpacing:    Appearance.scaled(2)
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool isMaterial:  Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property var pinnedApps: Config.options.end4pc.dock.pinnedApps
    property var activeUnpinned: TaskbarApps.apps.filter(
        a => !a.pinned && a.appId !== "SEPARATOR" && a.toplevels.length > 0
    )
    // The pins drawn: once each (TaskbarApps.keyOf: one app, whatever the pin calls it), and only those TaskbarApps shows as
    // pinned. Plain loops: pinnedApps is a Qt sequence.
    readonly property var shownPins: {
        const shown = new Set();
        const apps = TaskbarApps.apps;
        for (let i = 0; i < apps.length; i++) {
            if (apps[i].pinned)
                shown.add(apps[i].appId);
        }
        const out = [];
        const seen = new Set();
        const n = root.pinnedApps?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const key = TaskbarApps.keyOf(root.pinnedApps[i]);
            if (shown.has(key) && !seen.has(key)) {
                seen.add(key);
                out.push(root.pinnedApps[i]);
            }
        }
        return out;
    }
    property bool showSeparator: _workOrder.length > 0 && activeUnpinned.length > 0
    property var  _workOrder:            shownPins.slice()

    property bool dragging: false
    property bool _suppressTranslateAnim: false
    property int dragSourceIndex: -1
    property int _dragTargetIndex: -1
    property real dragCursorX: 0
    property real dragStartCursorX: 0
    property real slotWidth: root.btnSize + root.btnSpacing

    Layout.fillHeight: !vertical
    Layout.fillWidth: vertical

    function _getPinnedItemWrapper(index) {
        return pinnedRepeater.itemAt(index)
    }

    function _getPinnedItemWidth(index) {
        var wrapper = _getPinnedItemWrapper(index)
        return wrapper ? (root.vertical ? wrapper.height : wrapper.width) : root.btnSize
    }

    function _getMaxDragOffset(index) {
        var count = _workOrder.length
        if (count <= 1) return { left: 0, right: 0 }
        var left = 0, right = 0
        for (var i = 0; i < count; i++) {
            var w = _getPinnedItemWidth(i) + root.btnSpacing
            if (i < index) left += w
            else if (i > index) right += w
        }
        return { left: -left, right: right }
    }

    function _recomputeDragTarget() {
        if (!dragging) {
            _dragTargetIndex = dragSourceIndex
            return
        }

        var count = _workOrder.length
        if (count <= 1) {
            _dragTargetIndex = dragSourceIndex
            return
        }

        var delta = dragCursorX - dragStartCursorX
        var draggedCenter = delta
        var target = dragSourceIndex

        if (delta > 0) {
            var pos = 0
            for (var i = dragSourceIndex + 1; i < count; ++i) {
                pos += (_getPinnedItemWidth(i - 1) + root.btnSpacing) / 2
                pos += (_getPinnedItemWidth(i) + root.btnSpacing) / 2

                if (draggedCenter >= pos)
                    target = i
                else
                    break
            }
        } else if (delta < 0) {
            var pos = 0
            for (var i = dragSourceIndex - 1; i >= 0; --i) {
                pos -= (_getPinnedItemWidth(i + 1) + root.btnSpacing) / 2
                pos -= (_getPinnedItemWidth(i) + root.btnSpacing) / 2

                if (draggedCenter <= pos)
                    target = i
                else
                    break
            }
        }

        _dragTargetIndex = target
    }

    function _startPinnedItemDrag(index) {
        menu.close()
        _suppressTranslateAnim = true
        dragSourceIndex = index
        _dragTargetIndex = index
        slotWidth = root.btnSize + root.btnSpacing
        dragStartCursorX = 0
        dragCursorX = 0
        dragging = true
        Qt.callLater(function() { _suppressTranslateAnim = false })
    }

    function _endPinnedItemDrag() {
        _suppressTranslateAnim = true

        var src = dragSourceIndex
        var tgt = _dragTargetIndex

        if (dragging &&
            src >= 0 &&
            tgt >= 0 &&
            src < _workOrder.length &&
            tgt < _workOrder.length &&
            src !== tgt) {

            var arr = _workOrder.slice()

            var item = arr[src]
            arr.splice(src, 1)
            arr.splice(tgt, 0, item)

            _workOrder = arr
            root.commitOrder()
        }

        dragging = false
        dragSourceIndex = -1
        _dragTargetIndex = -1
        dragCursorX = 0
        dragStartCursorX = 0

        Qt.callLater(function() {
            _suppressTranslateAnim = false
        })
    }

    function _cancelPinnedDrag() {
        _suppressTranslateAnim = true
        dragging = false
        dragSourceIndex = -1
        _dragTargetIndex = -1
        Qt.callLater(function() { _suppressTranslateAnim = false })
    }

    // Not while a drag is under way: the dragged order is the one shown until it is dropped
    onShownPinsChanged: {
        if (!dragging)
            _workOrder = shownPins.slice()
    }

    implicitWidth:  vertical
        ? (isMaterial ? End4PcAppearance.verticalBarWidth : End4PcAppearance.verticalBarWidth - Appearance.scaled(10))
        : pill.implicitWidth
    implicitHeight: vertical
        ? pill.implicitHeight
        : End4PcAppearance.barHeight

    function swapSlots(from, to) {
        if (from === to) return
        if (from < 0 || from >= _workOrder.length) return
        if (to   < 0 || to   >= _workOrder.length) return
        let arr = _workOrder.slice()
        let tmp = arr[from]; arr[from] = arr[to]; arr[to] = tmp
        _workOrder = arr
    }

    // The whole pin list with the shown pins in _workOrder's order: each place a shown pin held takes the next one of
    // the new order, hidden pins stay where they were. DockPins shows it at once and keeps it for the preset.
    function commitOrder() {
        const newOrder = _workOrder.slice()
        const shownKeys = new Set()
        for (let i = 0; i < newOrder.length; i++)
            shownKeys.add(TaskbarApps.keyOf(newOrder[i]))
        const full = []
        let next = 0
        const n = root.pinnedApps?.length ?? 0
        for (let i = 0; i < n; i++) {
            const pin = root.pinnedApps[i]
            const key = TaskbarApps.keyOf(pin)
            if (!shownKeys.has(key)) {
                full.push(pin)
            } else if (next < newOrder.length) {
                full.push(newOrder[next])
                next++
                shownKeys.delete(key) // a repeated pin keeps only its first place
            }
        }
        DockPins.setPins(full)
    }

    // caelestia4: one menu for the whole list, as the dock has, and not one per icon: the running apps' icons are all
    // made again when any window opens or closes, and a menu of an icon's own would go with it. It opens away from the
    // bar's edge, and the bar's window is in its grab, so that a press on the bar reaches the button there
    DockContextMenu {
        id: menu
        edge: BarControl.barEdge
        iconsWindow: root.QsWindow.window
        screen: root.QsWindow.window?.screen ?? null
        // Top to bottom and left to right keep this bar: the menu would hang on the wrong side of it
        onEdgeChanged: menu.close()
    }
    // While it is open no popout of Caelestia's and no menu of the tray opens beside it, and an auto-hiding bar stays
    // shown (PopoutControl.openTray, as the tray)
    readonly property bool menuOpen: menu.isOpen
    onMenuOpenChanged: {
        if (root.menuOpen) PopoutControl.openTray = root
        else if (PopoutControl.openTray === root) PopoutControl.openTray = null
    }
    // The app went (its last window closed, and it is not pinned): its menu goes too. Later, not here: closing clears
    // what this was read from, which is a binding loop. By a timer of this item's own: a delayed call would still
    // run after the bar took this item down in the same moment
    readonly property bool menuAppGone: menu.isOpen && menu.appToplevel === null
    onMenuAppGoneChanged: if (root.menuAppGone) menuAppGoneTimer.restart()
    Timer {
        id: menuAppGoneTimer
        interval: 0
        onTriggered: if (root.menuAppGone) menu.close()
    }
    // Escape closes it, as on the dock. There the keyboard can only be on the menu; here the bar's window is in the
    // grab too and may be the one that has it, and then the menu's own handler never hears the key
    Shortcut {
        sequence: "Escape"
        enabled: menu.isOpen
        onActivated: menu.close()
    }
    function isMenuOf(appId) {
        return menu.isOpen && TaskbarApps.keyOf(menu.appId) === TaskbarApps.keyOf(appId)
    }
    // A right click on an icon (`button` is its place in the list): its menu, or away with it when it is open already.
    // A window that names no app has none: there is no entry to start or pin, and no app to find its windows by
    function toggleMenu(button, appId) {
        if (!appId) return
        if (root.isMenuOf(appId)) menu.close()
        else menu.open(button, appId)
    }
    // The bar was pressed at that place of its window while the menu is open (PopoutControl.pressed, before the item
    // there hears of it): the menu closes, as with a press outside. Not on the icon whose menu it is: that icon's own
    // click decides (closed here, a right click would open it again)
    function barPressed(window, x, y) {
        if (window !== root.QsWindow?.window) return
        for (const icons of [pinnedRepeater, activeRepeater]) {
            for (let i = 0; i < icons.count; i++) {
                const icon = icons.itemAt(i)
                if (icon && root.isMenuOf(icon.appId) && icon.contains(icon.mapFromItem(null, x, y))) return
            }
        }
        menu.close()
    }

    Rectangle {
        id: pill
        anchors.centerIn: parent
        color: "transparent"
        radius: Appearance.rounding.full

        implicitWidth: root.isMaterial && !root.vertical
            ? flow.implicitWidth + Appearance.scaled(10)
            : root.vertical
                ? (root.isMaterial ? Appearance.scaled(32) : End4PcAppearance.verticalBarWidth - Appearance.scaled(10))
                : flow.implicitWidth + Appearance.scaled(4)

        implicitHeight: root.isMaterial && root.vertical
            ? flow.implicitHeight + Appearance.scaled(10)
            : root.isMaterial
                ? Appearance.scaled(32)
                : root.vertical
                    ? flow.implicitHeight + Appearance.scaled(4)
                    : End4PcAppearance.barHeight

        Behavior on implicitWidth {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
        Behavior on implicitHeight {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        Flow {
            id: flow
            anchors.centerIn: parent
            flow:    root.vertical ? Flow.TopToBottom : Flow.LeftToRight
            spacing: root.btnSpacing

            Repeater {
                id: pinnedRepeater
                model: root._workOrder.length

                delegate: Item {
                    id: slotItem
                    required property int index

                    property string appId:        root._workOrder[index] ?? ""
                    property var    appEntry:     {
                        const key = TaskbarApps.keyOf(slotItem.appId)
                        return TaskbarApps.apps.find(a => a.appId === key) ?? null
                    }
                    // Installed entry by exact id or StartupWMClass only; re-read when entries change
                    readonly property var deskEntry: {
                        void DesktopEntries.applications.values
                        return TaskbarApps.desktopEntryFor(slotItem.appId)
                    }
                    property bool   appActive:    appEntry?.toplevels?.find(t => t.activated) !== undefined
                    property int    _lastFocused: -1

                    readonly property bool isDragged: root.dragging && index === root.dragSourceIndex
                    readonly property real dragTranslate: {
                        if (!root.dragging) return 0
                        if (isDragged) {
                            var raw = root.dragCursorX - root.dragStartCursorX
                            var maxOff = root._getMaxDragOffset(index)
                            var clamped = Math.max(maxOff.left, Math.min(maxOff.right, raw))
                            return clamped
                        }
                        var src = root.dragSourceIndex
                        var tgt = root._dragTargetIndex
                        var idx = index
                        var sw = root.slotWidth
                        if (src < tgt && idx > src && idx <= tgt) return -sw
                        if (src > tgt && idx >= tgt && idx < src) return sw
                        return 0
                    }

                    z: isDragged ? 100 : 0
                    opacity: isDragged ? 0.85 : 1
                    scale: isDragged ? 1.05 : 1

                    Behavior on opacity {
                        enabled: !root._suppressTranslateAnim
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }
                    Behavior on scale {
                        enabled: !root._suppressTranslateAnim
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }

                    transform: Translate {
                        x: root.vertical ? 0 : slotItem.dragTranslate
                        y: root.vertical ? slotItem.dragTranslate : 0
                        Behavior on x {
                            enabled: !slotItem.isDragged && !root._suppressTranslateAnim
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on y {
                            enabled: !slotItem.isDragged && !root._suppressTranslateAnim
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                    }

                    width:  root.btnSize
                    height: root.btnSize

                    DragHandler {
                        id: dragHandler
                        target: null
                        grabPermissions: PointerHandler.CanTakeOverFromAnything

                        onActiveChanged: {
                            if (active) {
                                root._startPinnedItemDrag(index)
                                var pos = root.vertical ? centroid.scenePosition.y : centroid.scenePosition.x
                                root.dragStartCursorX = pos
                                root.dragCursorX = pos
                            } else {
                                if (root.dragging) {
                                    root._endPinnedItemDrag()
                                }
                            }
                        }

                        onCentroidChanged: {
                            if (!active || !root.dragging) return
                            var pos = root.vertical ? centroid.scenePosition.y : centroid.scenePosition.x
                            root.dragCursorX = pos
                            root._recomputeDragTarget()
                        }
                    }

                    PcRippleButton {
                        anchors.fill: parent
                        buttonRadius: Appearance.rounding.small
                        hoverEnabled: true

                        onClicked: {
                            if (root.dragging) return
                            menu.close()
                            const entry = slotItem.appEntry
                            if (!entry || entry.toplevels.length === 0) {
                                TaskbarApps.launch(slotItem.appId)
                                return
                            }
                            const next = (slotItem._lastFocused + 1) % entry.toplevels.length
                            slotItem._lastFocused = next
                            entry.toplevels[next].activate()
                        }
                        middleClickAction: () => { menu.close(); TaskbarApps.launch(slotItem.appId) }
                        altAction:         () => { root.toggleMenu(slotItem, slotItem.appId) }

                        contentItem: Item {
                            anchors.centerIn: parent

                            IconImage {
                                id: pinnedIcon
                                anchors.centerIn: parent
                                source: IconPath.appIconPath(slotItem.appId)
                                implicitSize: root.iconSize
                            }

                            Loader {
                                active: Config.options.end4pc.dock.monochromeIcons
                                anchors.fill: pinnedIcon
                                sourceComponent: Item {
                                    Desaturate {
                                        id: desat; visible: false
                                        anchors.fill: parent
                                        source: pinnedIcon; desaturation: 0.8
                                    }
                                    ColorOverlay {
                                        anchors.fill: desat; source: desat
                                        color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.8)
                                    }
                                }
                            }

                            Flow {
                                flow: root.vertical ? Flow.TopToBottom : Flow.LeftToRight
                                spacing: Appearance.scaled(2)
                                anchors {
                                    left:   root.vertical ? pinnedIcon.right    : undefined
                                    top:    root.vertical ? undefined            : pinnedIcon.bottom
                                    leftMargin:  root.vertical ? 1 : 0
                                    topMargin:   root.vertical ? 0 : 1
                                    horizontalCenter: root.vertical ? undefined : parent.horizontalCenter
                                    verticalCenter:   root.vertical ? parent.verticalCenter : undefined
                                }
                                Repeater {
                                    model: Math.min(slotItem.appEntry?.toplevels?.length ?? 0, 3)
                                    delegate: Rectangle {
                                        required property int index
                                        radius: Appearance.rounding.full
                                        implicitWidth:  root.vertical
                                            ? Appearance.scaled(2)
                                            : (slotItem.appEntry?.toplevels?.length ?? 0) <= 3 ? Appearance.scaled(4) : Appearance.scaled(2)
                                        implicitHeight: root.vertical
                                            ? ((slotItem.appEntry?.toplevels?.length ?? 0) <= 3 ? Appearance.scaled(4) : Appearance.scaled(2))
                                            : Appearance.scaled(2)
                                        color: slotItem.appActive
                                            ? Appearance.colors.colPrimary
                                            : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.4)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                width:   root.vertical ? root.btnSize          : (root.showSeparator ? (1 + root.btnSpacing * 3) : 0)
                height:  root.vertical ? (root.showSeparator ? (1 + root.btnSpacing * 3) : 0) : root.btnSize
                visible: root.showSeparator

                Rectangle {
                    anchors.centerIn: parent
                    width:  root.vertical ? Math.round(root.btnSize * 0.6) : 1
                    height: root.vertical ? 1 : Math.round(root.btnSize * 0.6)
                    color:  root.isMaterial ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                }
            }

            Repeater {
                id: activeRepeater
                model: ScriptModel { values: root.activeUnpinned }

                delegate: Item {
                    id: activeSlot
                    required property var modelData
                    readonly property string appId: modelData.appId

                    property bool appIsActive: modelData.toplevels.find(t => t.activated) !== undefined
                    property int  _lastFocused: -1

                    width:  root.btnSize
                    height: root.btnSize

                    PcRippleButton {
                        anchors.fill: parent
                        buttonRadius: Appearance.rounding.small
                        hoverEnabled: true

                        onClicked: {
                            menu.close()
                            if (activeSlot.modelData.toplevels.length === 0) return
                            const next = (activeSlot._lastFocused + 1) % activeSlot.modelData.toplevels.length
                            activeSlot._lastFocused = next
                            activeSlot.modelData.toplevels[next].activate()
                        }
                        middleClickAction: () => {
                            menu.close()
                            TaskbarApps.launch(activeSlot.modelData.appId)
                        }
                        altAction: () => {
                            root.toggleMenu(activeSlot, activeSlot.appId)
                        }

                        contentItem: Item {
                            anchors.centerIn: parent

                            IconImage {
                                id: activeIcon
                                anchors.centerIn: parent
                                source: IconPath.appIconPath(activeSlot.modelData.appId)
                                implicitSize: root.iconSize
                            }

                            Loader {
                                active: Config.options.end4pc.dock.monochromeIcons
                                anchors.fill: activeIcon
                                sourceComponent: Item {
                                    Desaturate {
                                        id: desat2; visible: false
                                        anchors.fill: parent
                                        source: activeIcon; desaturation: 0.8
                                    }
                                    ColorOverlay {
                                        anchors.fill: desat2; source: desat2
                                        color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.8)
                                    }
                                }
                            }

                            Flow {
                                flow: root.vertical ? Flow.TopToBottom : Flow.LeftToRight
                                spacing: Appearance.scaled(2)
                                anchors {
                                    left:   root.vertical ? activeIcon.right    : undefined
                                    top:    root.vertical ? undefined            : activeIcon.bottom
                                    leftMargin:  root.vertical ? 1 : 0
                                    topMargin:   root.vertical ? 0 : 1
                                    horizontalCenter: root.vertical ? undefined : parent.horizontalCenter
                                    verticalCenter:   root.vertical ? parent.verticalCenter : undefined
                                }
                                Repeater {
                                    model: Math.min(activeSlot.modelData.toplevels.length, 3)
                                    delegate: Rectangle {
                                        required property int index
                                        radius: Appearance.rounding.full
                                        implicitWidth:  root.vertical
                                            ? Appearance.scaled(2)
                                            : activeSlot.modelData.toplevels.length <= 3 ? Appearance.scaled(4) : Appearance.scaled(2)
                                        implicitHeight: root.vertical
                                            ? (activeSlot.modelData.toplevels.length <= 3 ? Appearance.scaled(4) : Appearance.scaled(2))
                                            : Appearance.scaled(2)
                                        color: activeSlot.appIsActive
                                            ? Appearance.colors.colPrimary
                                            : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.4)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}