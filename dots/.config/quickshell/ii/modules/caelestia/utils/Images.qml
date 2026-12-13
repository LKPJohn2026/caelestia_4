pragma Singleton

import Quickshell

Singleton {
    readonly property list<string> validImageTypes: ["jpeg", "png", "webp", "tiff", "svg"]
    readonly property list<string> validImageExtensions: ["jpg", "jpeg", "png", "webp", "tif", "tiff", "svg"]
    // caelestia4: videos a wallpaper can be (switchwall.sh plays them with mpvpaper), and the wallpaper pickers' filter
    readonly property list<string> validVideoExtensions: ["mp4", "webm", "mkv", "avi", "mov"]
    readonly property list<string> validWallpaperExtensions: [...validImageExtensions, ...validVideoExtensions]

    function isValidImageByName(name: string): bool {
        return validImageExtensions.some(t => name.endsWith(`.${t}`));
    }
}
