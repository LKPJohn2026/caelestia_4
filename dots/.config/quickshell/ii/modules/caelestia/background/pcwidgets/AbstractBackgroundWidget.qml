import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets.widgetCanvas
import qs.modules.caelestia.adapters as CA // caelestia4: Wallpapers, for showPreview
import qs.services

AbstractWidget {
    id: root

    required property string configEntryName
    required property int screenWidth
    required property int screenHeight
    required property int scaledScreenWidth
    required property int scaledScreenHeight
    required property real wallpaperScale

    property Item wallpaperItem: null

    property bool visibleWhenLocked: Config.options.lock.showWidgets
    property var configEntry: Config.options.background.widgets[configEntryName]
    property string placementStrategy: configEntry.placementStrategy
    // caelestia4: x and y are stored on Config's widget canvas (a preset's own, say) and mapped to this screen
    readonly property var canvas: Config.options.background.widgets.canvas
    readonly property real canvasWidth: canvas.width > 0 ? canvas.width : scaledScreenWidth
    readonly property real canvasHeight: canvas.height > 0 ? canvas.height : scaledScreenHeight
    // caelestia4: and drawn larger or smaller by the screen's height over the canvas's, so a preset's widgets take the
    // share of the screen they take in its preview (background.widgets.scale sets a size of its own instead)
    readonly property real widgetScale: Config.options.background.widgets.scale > 0 ? Config.options.background.widgets.scale
        : canvas.height > 0 ? scaledScreenHeight / canvas.height : 1
    // caelestia4: device pixels per logical pixel inside the widget (the scale above times the screen's 1.5x, say):
    // what its textures are drawn at, so the Scale doesn't stretch them soft (WidgetScale)
    readonly property real dpr: WidgetScale.windowRatio(root) // on the lock surface too
    readonly property real renderScale: widgetScale * dpr
    readonly property real drawnWidth: width * widgetScale
    readonly property real drawnHeight: height * widgetScale
    property real targetX: Math.max(0, Math.min(toScreen(configEntry.x, width, drawnWidth, canvasWidth, scaledScreenWidth), scaledScreenWidth - drawnWidth))
    property real targetY: Math.max(0, Math.min(toScreen(configEntry.y, height, drawnHeight, canvasHeight, scaledScreenHeight), scaledScreenHeight - drawnHeight))
    property real targetZ: configEntry.z
    // on whole device pixels (a third of a pixel off at 1.5x blurs every edge the same third)
    x: snapToDevice(targetX)
    y: snapToDevice(targetY)
    z: targetZ
    visible: opacity > 0
    opacity: (GlobalStates.screenLocked && !visibleWhenLocked) ? 0 : 1
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    transform: Scale {
        xScale: root.widgetScale
        yScale: root.widgetScale
    }
    scale: (draggable && containsPress) ? 1.05 : 1
    Behavior on scale {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    draggable: placementStrategy === "free" && !Config.options.background.widgetsLocked

    // caelestia4: off the desktop (Delete on a selected widget, or its menu's "Remove from desktop"); with
    // background.saveToPreset, the preset applied last turns it off too (--save-layout)
    function requestDelete() {
        Config.options.background.widgets[root.configEntryName].enable = false
        PresetLayout.requestSave()
    }

    // caelestia4: a right click opens the widget's menu at the cursor (WidgetContextMenu), made now and gone when it
    // closes. The window takes the keyboard for it, as for a click on a widget: Esc closes it, and so does a window
    // clicked (the keyboard going back to it)
    function openContextMenu(x, y) {
        const menu = contextMenuComponent.createObject(root, { widget: root })
        if (!menu) return
        GlobalStates.desktopWidgetKeyboardFocus = true
        menu.popup(root, x, y)
    }
    Component {
        id: contextMenuComponent
        WidgetContextMenu {}
    }
    function restoreXYBinding() {
        root.x = Qt.binding(() => root.snapToDevice(root.targetX));
        root.y = Qt.binding(() => root.snapToDevice(root.targetY));
        root.z = Qt.binding(() => root.targetZ);
    }

    function commitPosition() {
        configEntry.x = toCanvas(root.x, width, drawnWidth, canvasWidth, scaledScreenWidth);
        configEntry.y = toCanvas(root.y, height, drawnHeight, canvasHeight, scaledScreenHeight);
        configEntry.z = root.z;
        root.targetX = Qt.binding(() => Math.max(0, Math.min(toScreen(configEntry.x, width, drawnWidth, canvasWidth, scaledScreenWidth), scaledScreenWidth - drawnWidth)));
        root.targetY = Qt.binding(() => Math.max(0, Math.min(toScreen(configEntry.y, height, drawnHeight, canvasHeight, scaledScreenHeight), scaledScreenHeight - drawnHeight)));
        root.targetZ = Qt.binding(() => configEntry.z);
        root.restoreXYBinding();
        PresetLayout.requestSave();
    }

    onReleased: root.commitPosition()

    // (not snap(): AbstractWidget's, the drag grid)
    function snapToDevice(pos: real): real {
        return Math.round(pos * dpr) / dpr;
    }

    // One axis: where a widget at `pos` on a canvas `canvasSize` long (where it is `size` long) goes on a screen
    // `screenSize` long (where it is drawn `drawnSize` long). The room left beside the widget is scaled, not its corner,
    // so a widget against an edge stays against it (and one in the middle stays in the middle) whatever the screen's
    // aspect ratio; when the widget is scaled as much as the screen, that is just pos * the scale
    function toScreen(pos: real, size: real, drawnSize: real, canvasSize: real, screenSize: real): real {
        const from = canvasSize - size, to = screenSize - drawnSize;
        if (from <= 0 || to <= 0) return pos * screenSize / canvasSize; // no room to scale: fall back to the corner
        return pos * to / from;
    }
    // The inverse of toScreen: a position on this screen back to the canvas (saved when a widget is dropped)
    function toCanvas(pos: real, size: real, drawnSize: real, canvasSize: real, screenSize: real): real {
        const from = canvasSize - size, to = screenSize - drawnSize;
        if (from <= 0 || to <= 0) return pos * canvasSize / screenSize;
        return pos * from / to;
    }

    property bool needsColText: false
    property color dominantColor: Appearance.colors.colPrimary
    property bool dominantColorIsDark: dominantColor.hslLightness < 0.5
    property color colText: {
        // caelestia4: the ink that reads on the picture under the widget; what follows is for when there is none
        if (root.toneInk) return ColorUtils.colorWithLightness(Appearance.colors.colPrimary, root.toneInk.lightness);
        const onNormalBackground = (GlobalStates.screenLocked && Config.options.lock.blur.enable)
        const adaptiveColor = ColorUtils.colorWithLightness(Appearance.colors.colPrimary, (dominantColorIsDark ? 0.8 : 0.12))
        return onNormalBackground ? Appearance.colors.colOnLayer0 : adaptiveColor;
    }
    // (off while it is dragged: the ink follows at once. The first ink isn't a change either)
    Behavior on colText {
        enabled: root.toneShown && !root.dragging && !root.groupDragActive
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    // caelestia4: text on the wallpaper itself (background.readableText): as light or dark as the part of the picture
    // under the widget needs, for the hue it always had. services/WallpaperTone.qml knows how bright the picture is
    // there; this only looks it up, whenever the widget, the picture or the colours change
    // What this screen shows (Background.qml, LockBackdrop.qml): a workspace's own wallpaper, the copy made for the
    // screen, a video's first frame. "" when the shell draws no wallpaper
    readonly property string shownPath: root.wallpaperItem?.wallpaperPath ?? ""
    readonly property bool wantsTone: root.needsColText && Config.options.background.readableText && WallpaperTone.available
        && root.shownPath !== ""
    // (not from a picture that can't be read: the script chooses then)
    readonly property bool usesTone: root.wantsTone
        && (root.previewing || !(WallpaperTone.revision > 0 && WallpaperTone.unreadable(root.shownPath)))
    property var tonePatch: null // how bright the picture is under the widget
    property var toneInk: null // {side, lightness, halo}
    property string tonePath: "" // the picture last asked for
    property bool toneShown: false // colText has had one
    property var toneCover: null // what stands in front of the widget (the clock's ClockBehindSubject): the ink is for the rest
    // The picture is too mixed for any one colour, or it moves: the text gets a soft edge of the opposite brightness
    readonly property bool textHalo: root.toneInk !== null && (root.toneInk.halo || (root.wallpaperItem?.moving ?? false))
    readonly property color haloColor: root.toneInk?.side === "dark" ? "white" : "black"

    // Where the widget is on the picture isn't something a binding can follow (mapToItem), so: all that can change it.
    // The parallax slides the widgets by another amount than the wallpaper: looked up again when that has come to rest
    readonly property var toneInputs: root.wantsTone ? [root.usesTone, root.x, root.y, root.drawnWidth, root.drawnHeight,
        root.scaledScreenWidth, root.scaledScreenHeight, root.wallpaperItem.width, root.wallpaperItem.height,
        root.wallpaperItem.sliding ?? false, root.shownPath, WallpaperTone.revision, Appearance.colors.colPrimary, root.dragging, root.groupDragActive,
        root.toneCover] : null
    onToneInputsChanged: Qt.callLater(root.updateTone)
    function updateTone() {
        // asked for when it comes on, also when it is known or couldn't be read (its file may have been rewritten since),
        // and when others have pushed it out. Until the answer is there the ink stays as it is
        const known = WallpaperTone.known(root.shownPath);
        if (root.wantsTone) {
            if (!known || root.shownPath !== root.tonePath) WallpaperTone.ask(root.shownPath);
            root.tonePath = root.shownPath;
        }
        if (!root.usesTone) {
            root.toneInk = null;
            root.tonePatch = null;
            root.toneShown = false;
            return;
        }
        if (!known) return;
        const at = root.mapToItem(root.wallpaperItem, 0, 0);
        const patch = WallpaperTone.patch(root.shownPath, root.wallpaperItem.width, root.wallpaperItem.height, at.x, at.y, root.drawnWidth, root.drawnHeight, root.toneCover);
        if (!patch) return;
        root.tonePatch = patch;
        // the side it has counts only in the user's hand: at rest the ink comes from the place alone, so the lock
        // screen's copy of the widget has the same
        const side = root.dragging || root.groupDragActive ? (root.toneInk?.side ?? "") : "";
        root.toneInk = WallpaperTone.ink(Appearance.colors.colPrimary, { light: 0.8, dark: 0.12 }, patch, side);
        root.toneShown = true;
    }
    // Another colour on the bare wallpaper: itself where it reads, else lighter or darker too
    function readable(colour: color): color {
        const own = root.tonePatch ? WallpaperTone.keepOrInk(colour, root.tonePatch) : null;
        return own && !own.keep ? ColorUtils.colorWithLightness(colour, own.lightness) : colour;
    }

    property bool wallpaperIsVideo: Config.options.background.wallpaperPath.endsWith(".mp4") || Config.options.background.wallpaperPath.endsWith(".webm") || Config.options.background.wallpaperPath.endsWith(".mkv") || Config.options.background.wallpaperPath.endsWith(".avi") || Config.options.background.wallpaperPath.endsWith(".mov")
    property string wallpaperPath: wallpaperIsVideo ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath
    
    // caelestia4: the script looks at the picture this screen shows, not at the one in the config
    readonly property string sampledPath: root.shownPath || root.wallpaperPath
    onSampledPathChanged: refreshSoon()
    // not for each wallpaper looked at in the launcher: the widgets would wander about. Once it is picked, or not
    readonly property bool previewing: CA.Wallpapers.showPreview
    onPreviewingChanged: refreshSoon()
    onPlacementStrategyChanged: refreshSoon()
    // caelestia4: a free widget needing colText samples the wallpaper too (nothing moves, only dominantColor is set),
    // unless its ink comes from WallpaperTone
    function refreshColTextIfNeeded() {
        if (root.needsColText && root.placementStrategy === "free") refreshSoon();
    }
    onNeedsColTextChanged: refreshColTextIfNeeded()
    onUsesToneChanged: refreshColTextIfNeeded()
    // caelestia4: once everything that changed together has: whether the script is needed at all depends on several of
    // these. While a widget is made they come one by one too; it looks once, when it is complete
    property bool made: false
    function refreshSoon() {
        if (root.made) Qt.callLater(root.refreshPlacementIfNeeded);
    }
    Component.onCompleted: {
        root.made = true;
        root.updateTone(); // at once, for the lock screen's copy: the desktop's map is there already
        refreshPlacementIfNeeded();
    }
    Connections {
        target: Config
        function onReadyChanged() { refreshPlacementIfNeeded() }
    }
    function refreshPlacementIfNeeded() {
        if (!root.made || !Config.ready || root.previewing) return;
        if (root.placementStrategy === "free" && (!root.needsColText || root.usesTone)) return;
        leastBusyRegionProc.wallpaperPath = root.sampledPath;
        // caelestia4: while locked (the lock screen's copy of the widgets, made at every lock), the desktop's result
        // for the same wallpaper and size, at once (services/WallpaperRegions.qml)
        const cached = GlobalStates.screenLocked ? WallpaperRegions.get(leastBusyRegionProc.command) : null;
        if (cached) {
            root.applyRegion(cached);
            return;
        }
        leastBusyRegionProc.running = false;
        leastBusyRegionProc.running = true;
    }
    function applyRegion(parsedContent) {
        root.dominantColor = parsedContent.dominant_color || Appearance.colors.colPrimary;
        if (root.placementStrategy === "free") return;
        root.targetX = parsedContent.center_x * root.wallpaperScale - root.drawnWidth / 2;
        root.targetY = parsedContent.center_y * root.wallpaperScale - root.drawnHeight / 2;
    }
    Process {
        id: leastBusyRegionProc
        property string wallpaperPath: root.sampledPath
        // TODO: make these less arbitrary
        property int contentWidth: 300
        property int contentHeight: 300
        property int horizontalPadding: 200
        property int verticalPadding: 200
        command: [Quickshell.shellPath("scripts/images/least-busy-region-venv.sh")
            , "--screen-width", Math.round(root.scaledScreenWidth)
            , "--screen-height", Math.round(root.scaledScreenHeight)
            , "--width", contentWidth
            , "--height", contentHeight
            , "--horizontal-padding", horizontalPadding
            , "--vertical-padding", verticalPadding
            , wallpaperPath
            , ...(root.placementStrategy === "mostBusy" ? ["--busiest"] : [])
        ]
        stdout: StdioCollector {
            id: leastBusyRegionOutputCollector
            onStreamFinished: {
                const output = leastBusyRegionOutputCollector.text;
                if (output.length === 0) return;
                const parsedContent = JSON.parse(output);
                WallpaperRegions.put(leastBusyRegionProc.command, parsedContent); // caelestia4: for the lock's copy
                root.applyRegion(parsedContent);
            }
        }
    }
}