// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/LiveWallpaper.qml; caelestia4 changes: a stub with the same API that never reports a live wallpaper and starts nothing
pragma Singleton

import Quickshell

// caelestia4: the fork plays and pauses an mpvpaper live wallpaper from its bar (the liveWallpaper item and the util
// buttons' toggle). This shell draws video wallpapers itself and has no mpvpaper or wallpaperSelector.liveWallpapersPath,
// so the stub says none is running (critique B5): those buttons show their "pick a wallpaper" state, and toggle() does
// nothing.
Singleton {
    id: root

    readonly property bool available: false
    readonly property bool paused: false

    function setPaused(value: bool): void {
    }
    function toggle(): void {
    }
    function pause(): void {
    }
    function resume(): void {
    }
}
