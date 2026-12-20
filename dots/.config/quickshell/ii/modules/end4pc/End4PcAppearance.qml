// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/Appearance.qml; caelestia4 changes: only the colours and bar sizes the fork's bar and dock need that this shell's Appearance lacks or sizes from the owner's bar block
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.common

// caelestia4: what the end-4-pC bar, dock and frame read from the fork's Appearance and Config that this shell does not
// have, or has with the wrong source:
// - sizes: this shell's Appearance.sizes.barHeight and verticalBarWidth follow the owner's bar.cornerStyle
//   (Config.options.bar, the Caelestia-side setting). The end-4 bar must size itself from the preset's
//   end4pc.bar.cornerStyle instead, or its height and exclusive zone come out wrong (critique A5).
// - colours: colUiBackground and its siblings (critique B4). The fork switches them on appearance.uiBackground
//   ("oled"), a key this shell does not have, so they always take the fork's default ("themed") branch.
// - constants for fork Config keys this shell lacks (critique B1). They are never taken from a preset: some are file
//   paths or icon names that would load files.
Singleton {
    id: root

    readonly property var bar: Config.options.end4pc.bar

    // ---- colours (fork Appearance.colors, "themed" branch)
    readonly property color colUiBackground: Appearance.colors.colLayer0
    readonly property color colUiPopupBackground: Appearance.colors.colLayer1Base
    readonly property color colUiSurfaceContainer: Appearance.colors.colBackgroundSurfaceContainer
    // The fork's softenForOled() is the identity outside its OLED mode
    function softenForOled(c: color): color {
        return c;
    }

    // ---- sizes (fork Appearance.sizes, read from end4pc.bar)
    readonly property real hyprlandGapsOut: 5
    readonly property real baseBarHeight: 40
    // Float (1) leaves a gap all around the bar; M3 Hug, Panel and Split Hug (4, 5, 6) are 4 px taller.
    readonly property real barHeight: root.bar.cornerStyle === 1 ? root.baseBarHeight + root.hyprlandGapsOut * 2
        : (root.bar.cornerStyle === 4 || root.bar.cornerStyle === 5 || root.bar.cornerStyle === 6) ? root.baseBarHeight + 4
        : root.baseBarHeight
    readonly property real baseVerticalBarWidth: 46
    readonly property real verticalBarWidth: root.bar.cornerStyle === 1
        ? root.baseVerticalBarWidth + root.hyprlandGapsOut * 2 : root.baseVerticalBarWidth
    readonly property real barCenterSideModuleWidth: root.bar.verbose ? 360 : 140
    readonly property real barCenterSideModuleWidthShortened: 280
    readonly property real barCenterSideModuleWidthHellaShortened: 190
    readonly property real barShortenScreenWidthThreshold: 1200 // shorten when the screen is at most this wide
    readonly property real barHellaShortenScreenWidthThreshold: 1000 // shorten even more

    // ---- constants for fork Config keys this shell does not have (critique B1)

    // hyprland.general.gapsOut: the fork's bar reads `gapsOut || 5`; this shell does not mirror Hyprland's gaps into
    // its config, so the fallback is the value
    readonly property real gapsOut: 5
    // custom.*: the fork's distro button. distroIcon "" means the caller uses SystemInfo.distroIcon (this machine's
    // distro); iconsPath "" means no custom icon folder is ever searched
    readonly property string customDistroIcon: ""
    readonly property bool customColorizeIcon: true
    readonly property string customIconColor: "onLayer0"
    readonly property string customIconsPath: ""
    // profile.descriptionText: the fork's "::distro::" default, resolved here
    readonly property string profileDescriptionText: SystemInfo.distroName
    // appearance.uiBackground: only the default mode exists here
    readonly property string uiBackground: "themed"
    // wallpaperSelector.liveWallpapersPath: no live-wallpaper folder exists here (LiveWallpaper is a stub, critique
    // B5), so the bar's liveWallpaper item opens the plain wallpaper picker
    readonly property string liveWallpapersPath: ""
}
