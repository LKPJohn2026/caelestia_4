pragma Singleton
pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n
import qs.modules.caelestia.utils
import qs.services as E4 // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.common.models as E4M // caelestia4: keep
import "unified.js" as Unified

// caelestia4: files and folders for the launcher's mixed list (AppList.qml), found by their names in the user's own
// folders. scripts/caelestia4/launcher-files.py reads the names: it is started by the first text that is long enough and
// ended with the launcher (close()), so nothing runs and nothing is remembered while that is shut. It answers a moment
// after the text: the rows come in below the others (unified.js)
Singleton {
    id: root

    // The typed text, set by AppList; "" while the list isn't the mixed one or this source is off
    property string text
    property var rows: []

    // How long the text has to stay the same
    property int delay: 120
    readonly property string script: Paths.toLocalFile(Qt.resolvedUrl(Quickshell.shellPath("scripts/caelestia4/launcher-files.py")))
    // The folders of the user, as their own list or as the system names them. One that isn't set is the home folder
    readonly property var folders: {
        const own = E4C.Config.options.search.unified.folders;
        if (own.length > 0)
            return Array.from(own);
        const places = [StandardPaths.DesktopLocation, StandardPaths.DocumentsLocation, StandardPaths.DownloadLocation, StandardPaths.MusicLocation, StandardPaths.PicturesLocation, StandardPaths.MoviesLocation];
        return places.map(p => Paths.toLocalFile(StandardPaths.writableLocation(p)).replace(/\/$/, "")).filter(p => p && p !== Paths.home);
    }

    property var lister: null // the process, from the first question on
    property bool gone: false // it ended by itself: not started again until the launcher opens the next time
    property int asked: 0 // the last question's number: an answer to another one is late

    onTextChanged: {
        settled.stop();
        asked += 1;
        // Until the answer comes, those of the last one that still match
        rows = rows.filter(r => Unified.longEnough(text) && Unified.holds(r.result.name, text));
        if (Unified.longEnough(text) && !gone)
            settled.restart();
    }

    function ask(): void {
        if (folders.length === 0)
            return;
        if (lister)
            send();
        else
            lister = listerComponent.createObject(root, {
                running: true
            });
    }

    function send(): void {
        if (lister?.ready && Unified.longEnough(text))
            lister.write(JSON.stringify({
                id: asked,
                q: text
            }) + "\n");
    }

    function answer(line: string): void {
        let reply = null;
        try {
            reply = JSON.parse(line);
        } catch (e) {}
        if (reply?.id === asked)
            rows = reply.rows.map(root.row);
    }

    // The launcher closed
    function close(): void {
        text = "";
        rows = [];
        gone = false;
        if (lister) {
            lister.running = false;
            lister = null;
        }
    }

    function row(file: var): var {
        return {
            key: `file:${file.path}`,
            result: {
                name: file.name,
                type: file.folder ? Tr.trCtx("Folder", "launcher result") : Tr.trCtx("File", "launcher result"),
                comment: file.dir === Paths.home || file.dir.startsWith(`${Paths.home}/`) ? `~${file.dir.slice(Paths.home.length)}` : file.dir,
                iconName: root.icon(file),
                iconType: E4M.LauncherSearchResult.IconType.Material,
                verb: Tr.trCtx("Open", "launcher result"),
                execute: () => E4.AppLauncher.exec(["xdg-open", file.path]),
                actions: [
                    {
                        name: Tr.tr("Show in folder"),
                        iconName: "folder_open",
                        iconType: E4M.LauncherSearchResult.IconType.Material,
                        execute: () => E4.AppLauncher.exec(["xdg-open", file.dir])
                    }
                ]
            }
        };
    }

    function icon(file: var): string {
        if (file.folder)
            return "folder";
        const ext = /\.([^.]+)$/.exec(file.name)?.[1].toLowerCase() ?? "";
        const icons = {
            image: "png jpg jpeg gif webp svg bmp tif tiff avif heic heif jxl ico xcf kra psd",
            movie: "mp4 mkv webm avi mov m4v mpg mpeg wmv flv ogv",
            music_note: "mp3 flac ogg oga opus m4a aac wav wma mid midi",
            picture_as_pdf: "pdf"
        };
        return Object.keys(icons).find(name => icons[name].split(" ").includes(ext)) ?? "description";
    }

    Timer {
        id: settled

        interval: root.delay
        onTriggered: root.ask()
    }

    Component {
        id: listerComponent

        Process {
            id: proc

            property bool ready: false

            command: ["nice", "-n", "10", "python3", "-I", root.script, "--", ...root.folders]
            stdinEnabled: true
            stdout: SplitParser {
                onRead: line => {
                    if (root.lister === proc)
                        root.answer(line);
                }
            }
            onStarted: {
                proc.ready = true;
                root.send();
            }
            // Ended by itself, or never started: this opening of the launcher goes on without files
            onRunningChanged: {
                if (proc.running)
                    return;
                if (root.lister === proc) {
                    root.lister = null;
                    root.gone = true;
                }
                Qt.callLater(() => proc.destroy());
            }
        }
    }
}
