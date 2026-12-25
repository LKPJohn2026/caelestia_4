pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.common
import qs.modules.common.functions
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.background as CB
import qs.modules.end4pc as E4PC

// caelestia4: what the lock screen sits on. Hyprland's session_lock_xray is off (hyprland/general.lua), so nothing of
// the desktop is drawn under the lock surface, not even the background layer: the wallpaper and the desktop widgets
// shown while locked (the lock-style clock and "Locked" text, the rest with lock.showWidgets) are drawn here instead,
// opaque, and take no input. They are made at every lock (the lock's surfaces only exist while locked): a leastBusy
// place (services/WallpaperRegions.qml) or a colText colour (services/WallpaperTone.qml) is the desktop's, at once, not
// worked out again. While the picture loads (or is missing) the surface is a plain colour, never see-through.
Item {
    id: root

    property ShellScreen screen
    readonly property var screenConfig: root.screen ? GlobalConfig.forScreen(root.screen.name) : null // not for "": that makes a layer of a nameless screen
    readonly property real borderThickness: root.screenConfig?.border?.thickness ?? 0
    // the Caelestia bar without its padding, as wide as BarWrapper.qml draws it (it grows with the text size)
    readonly property real barWidth: Math.round(Tokens.sizes.bar.innerWidth * Math.max(1, root.screenConfig?.appearance?.font?.scale ?? 1))

    // on whole device pixels, as on the desktop (Background.qml): off them, the widgets are blurred on a scaled screen
    function snapToDevice(pos: real): real {
        const ratio = WidgetScale.windowRatio(root);
        return Math.round(pos * ratio) / ratio;
    }

    Rectangle {
        anchors.fill: parent
        color: Appearance.colors.colLayer0Base // not colLayer0: that one is made see-through by the transparency setting
    }

    Image {
        id: wallpaper

        // for the widgets' text (services/WallpaperTone.qml)
        readonly property string wallpaperPath: root.screen ? CA.Wallpapers.forScreen(root.screen) : ""

        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        autoTransform: true // a photo turned by its EXIF note, as the desktop draws it
        asynchronous: true
        cache: false
        source: wallpaperPath ? FileUtils.fileUrl(wallpaperPath) : ""
        sourceSize: WidgetScale.sourceSize(wallpaper, root.width, root.height)
    }

    // as on the desktop (Background.qml): the room beside the bar and the border, or, while a preset's end-4 bar is up
    // (Caelestia's bar and frame gone, critique E8), the room the end-4 bar and dock leave, so the widgets stay put
    // when the screen locks
    CB.PcWidgetsLoader {
        // the frame as drawn on the desktop: 0 while the end-4 bar is up (the reserved edges are 0 otherwise)
        readonly property real frame: root.borderThickness * (E4PC.End4PcState.caelestiaHidden ? 0 : 1)

        enabled: false
        anchors.fill: parent
        anchors.topMargin: root.snapToDevice(frame + E4PC.End4PcState.reservedTop)
        anchors.bottomMargin: root.snapToDevice(frame + E4PC.End4PcState.reservedBottom)
        anchors.rightMargin: root.snapToDevice(frame + E4PC.End4PcState.reservedRight)
        anchors.leftMargin: root.snapToDevice(E4PC.End4PcState.caelestiaHidden ? E4PC.End4PcState.reservedLeft : root.barWidth + Math.max(Tokens.padding.small, root.borderThickness))
        wallpaperItem: wallpaper
    }
}
