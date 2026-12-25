import qs.modules.common
import qs.modules.common.models
import qs.modules.common.functions
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Caelestia.Config as CC // caelestia4: one wallpaper folder (Caelestia's paths.wallpaperDir)
import qs.modules.caelestia.adapters as CA // caelestia4: keep (the wallpapers in all the folders)
import qs.modules.caelestia.utils as CU // caelestia4: keep
import "../modules/caelestia/adapters/wallpaperlib.js" as WallpaperLib // caelestia4: keep
pragma Singleton
pragma ComponentBehavior: Bound

/**
 * Provides a list of wallpapers and an "apply" action that calls the existing
 * switchwall.sh script. Pretty much a limited file browsing service.
 */
Singleton {
    id: root

    property alias directory: folderModel.folder
    readonly property string effectiveDirectory: FileUtils.trimFileProtocol(folderModel.folder.toString())
    // caelestia4: the folder Caelestia's launcher / Nexus list (shell.json paths.wallpaperDir, Settings > Appearance >
    // Wallpaper folder; default ~/Pictures/Wallpapers), so both wallpaper pickers start in the same place
    property url defaultFolder: Qt.resolvedUrl(CC.GlobalConfig.paths.wallpaperDir.replace(/^~(?=\/|$)/, FileUtils.trimFileProtocol(Directories.home)) || `${Directories.pictures}/Wallpapers`)
    property alias folderModel: folderModel // Expose for direct binding when needed
    property string searchQuery: ""
    readonly property list<string> extensions: [ // caelestia4: + videos (switchwall.sh plays them with mpvpaper)
        "jpg", "jpeg", "png", "webp", "avif", "bmp", "svg", "mp4", "webm", "mkv", "avi", "mov"
    ]
    property list<string> wallpapers: [] // List of absolute file paths (without file://)

    signal changed()

    function load () {} // For forcing initialization
    
    function openFallbackPicker(darkMode = Appearance.m3colors.darkmode) {
        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", darkMode ? "dark" : "light"]);
    }

    // caelestia4: unasked: nobody picked this one (services/WallpaperShuffle.qml), so the user's accent colour stays
    function apply(path, darkMode = Appearance.m3colors.darkmode, unasked = false) {
        if (!path || path.length === 0) return;
        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", darkMode ? "dark" : "light", ...(unasked ? ["--unasked"] : []), "--image", path]);
        root.changed()
    }

    Process {
        id: selectProc
        property string filePath: ""
        property bool darkMode: Appearance.m3colors.darkmode
        function select(filePath, darkMode = Appearance.m3colors.darkmode) {
            selectProc.filePath = filePath
            selectProc.darkMode = darkMode
            selectProc.exec(["test", "-d", FileUtils.trimFileProtocol(filePath)])
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                setDirectory(selectProc.filePath);
                return;
            }
            root.apply(selectProc.filePath, selectProc.darkMode);
        }
    }

    function select(filePath, darkMode = Appearance.m3colors.darkmode) {
        selectProc.select(filePath, darkMode);
    }

    // caelestia4: a picture, never one of the folders (drawing one only opened it, and the wallpaper stayed): from the
    // folder shown and the ones in it, see randomPool()
    function randomFromCurrentFolder(darkMode = Appearance.m3colors.darkmode) {
        const shown = [];
        for (let i = 0; i < folderModel.count; i++) {
            if (!folderModel.get(i, "fileIsDir"))
                shown.push(folderModel.get(i, "filePath"));
        }
        const pool = WallpaperLib.randomPool(CU.Paths.toLocalFile(folderModel.folder), CU.Paths.wallsdir, CA.Wallpapers.list.map(w => w.path), shown, root.searchQuery.trim() !== "");
        const filePath = WallpaperLib.pick(pool, Config.options.background.wallpaperPath, Math.random());
        if (!filePath) return;
        print("Randomly selected wallpaper:", filePath);
        root.select(filePath, darkMode);
    }

    Process {
        id: validateDirProc
        property string nicePath: ""
        function setDirectoryIfValid(path) {
            validateDirProc.nicePath = FileUtils.trimFileProtocol(path).replace(/\/+$/, "")
            if (/^\/*$/.test(validateDirProc.nicePath)) validateDirProc.nicePath = "/";
            // caelestia4: the path goes in as $1, never into the shell code (a folder named $(...) would run)
            validateDirProc.exec([
                "bash", "-c",
                'if [ -d "$1" ]; then echo dir; elif [ -f "$1" ]; then echo file; else echo invalid; fi',
                "bash", validateDirProc.nicePath
            ])
        }
        stdout: StdioCollector {
            onStreamFinished: {
                    root.directory = Qt.resolvedUrl(validateDirProc.nicePath)
                const result = text.trim()
                if (result === "dir") {
                } else if (result === "file") {
                    root.directory = Qt.resolvedUrl(FileUtils.parentDirectory(validateDirProc.nicePath))
                } else {
                    // Ignore
                }
            }
        }
    }
    function setDirectory(path) {
        validateDirProc.setDirectoryIfValid(path)
    }
    function navigateUp() {
        folderModel.navigateUp()
    }
    function navigateBack() {
        folderModel.navigateBack()
    }
    function navigateForward() {
        folderModel.navigateForward()
    }

    // Folder model
    FolderListModelWithHistory {
        id: folderModel
        folder: Qt.resolvedUrl(root.defaultFolder)
        caseSensitive: false
        nameFilters: root.extensions.map(ext => `*${searchQuery.split(" ").filter(s => s.length > 0).map(s => `*${s}*`)}*.${ext}`)
        showDirs: true
        showDotAndDotDot: false
        showOnlyReadable: true
        sortField: FolderListModel.Time
        sortReversed: false
        onCountChanged: {
            root.wallpapers = []
            for (let i = 0; i < folderModel.count; i++) {
                const path = folderModel.get(i, "filePath") || FileUtils.trimFileProtocol(folderModel.get(i, "fileURL"))
                if (path && path.length) root.wallpapers.push(path)
            }
        }
    }

    // caelestia4: end-4's thumbnail generation (thumbgen.py, generate-thumbnails-magick.sh) is gone: nothing called
    // generateThumbnail() or listened for its signals

    IpcHandler {
        target: "wallpapers"

        function apply(path: string): void {
            root.apply(path);
        }
    }
}
