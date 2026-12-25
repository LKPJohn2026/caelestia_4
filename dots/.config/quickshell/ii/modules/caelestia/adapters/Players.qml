pragma Singleton

import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components.misc
import qs.services as E4 // caelestia4: keep
import "../../common/functions/untrusted.js" as Untrusted

Singleton {
    id: root

    readonly property list<MprisPlayer> list: Mpris.players.values
    // caelestia4: end-4's MprisController decides, for both sides of the shell and for the media keys: the player chosen
    // on the dashboard, else the Default player (ServiceLoader hands it over), else the one that played last
    readonly property MprisPlayer active: E4.MprisController.activePlayer
    property alias manualActive: props.manualActive

    // Dedup key for progressive metadata (e.g. mpv-mpris/yt-dlp player fills title then artist later).
    property string lastNowPlayingKey: ""

    function getIdentity(player: MprisPlayer): string {
        if (!player)
            return "";
        const alias = GlobalConfig.services.playerAliases.values.find(a => a.from === player.identity);
        return alias?.to ?? player.identity;
    }

    function getArtUrl(player: MprisPlayer): string {
        if (!player)
            return "";
        if (player.trackArtUrl)
            return player.trackArtUrl;

        const url = player.metadata["xesam:url"] ?? "";
        if (url.startsWith("https://www.youtube.com/watch")) {
            // Fallback for youtube
            const id = url.match(/[?&]v=([\w-]{11})/)?.[1];
            return id ? `https://img.youtube.com/vi/${id}/hqdefault.jpg` : "";
        }
        return "";
    }

    // Quickshell only emits postTrackChanged when trackid/url/title change, so late
    // artist updates (common with mpv-mpris + yt-dlp player) never retrigger it. Watch
    // title/artist too and toast once both are usable.
    function maybeToastNowPlaying(): void {
        if (!GlobalConfig.utilities.toasts.nowPlaying)
            return;

        const player = root.active;
        if (!player)
            return;

        const title = player.trackTitle ?? "";
        const artist = player.trackArtist ?? "";
        if (!title || !artist)
            return;

        const key = `${getIdentity(player)}\0${player.uniqueId}\0${title}\0${artist}`;
        if (key === lastNowPlayingKey)
            return;

        lastNowPlayingKey = key;
        // caelestia4: escaped, the toast shows StyledText and a track's tags (or a web page's title) can hold <img>
        Toaster.toast(Tr.tr("Now playing"), Tr.trCtx("%1 - %2", "track artist and title").arg(Untrusted.escapeHtml(artist)).arg(Untrusted.escapeHtml(title)), "music_note");
    }

    onActiveChanged: lastNowPlayingKey = ""

    // caelestia4: the choice made on the dashboard counts everywhere
    Binding {
        target: E4.MprisController
        property: "manualPlayer"
        value: props.manualActive
    }

    Connections {
        function onPostTrackChanged(): void {
            root.maybeToastNowPlaying();
        }

        function onTrackTitleChanged(): void {
            root.maybeToastNowPlaying();
        }

        function onTrackArtistChanged(): void {
            root.maybeToastNowPlaying();
        }

        target: root.active
    }

    PersistentProperties {
        id: props

        property MprisPlayer manualActive

        reloadableId: "players"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaToggle"
        description: "Toggle media playback"
        onPressed: {
            const active = root.active;
            if (active && active.canTogglePlaying)
                active.togglePlaying();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaPrev"
        description: "Previous track"
        onPressed: {
            const active = root.active;
            if (active && active.canGoPrevious)
                active.previous();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaNext"
        description: "Next track"
        onPressed: root.nextOrEnd()
    }

    // caelestia4: what the Next key does (keybinds.lua). A player that can't skip goes to the end of what it plays, so
    // it goes on by itself; not one whose length isn't known (a live stream says none, or an impossible one)
    function nextOrEnd(): void {
        const active = root.active;
        if (active?.canGoNext)
            active.next();
        else if (active?.canSeek && active.lengthSupported && active.length > 0 && active.length <= 2147483647)
            active.position = Math.floor(active.length);
    }

    // caelestia4: seek the active player (the names caelestia-dots/caelestia#484 binds; the shell has none yet)
    function seekActive(offset: real): void {
        const active = root.active;
        if (active?.canSeek)
            active.seek(offset);
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaSeekForward"
        description: "Seek forward 5 seconds"
        onPressed: root.seekActive(5)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaSeekBackward"
        description: "Seek backward 5 seconds"
        onPressed: root.seekActive(-5)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaSeekForwardLong"
        description: "Seek forward 10 seconds"
        onPressed: root.seekActive(10)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaSeekBackwardLong"
        description: "Seek backward 10 seconds"
        onPressed: root.seekActive(-10)
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "mediaStop"
        description: "Stop media playback"
        onPressed: root.active?.stop()
    }

    IpcHandler {
        function getActive(prop: string): string {
            const active = root.active;
            return active ? active[prop] ?? "Invalid property" : "No active player";
        }

        function list(): string {
            return root.list.map(p => root.getIdentity(p)).join("\n");
        }

        function play(): void {
            const active = root.active;
            if (active?.canPlay)
                active.play();
        }

        function pause(): void {
            const active = root.active;
            if (active?.canPause)
                active.pause();
        }

        function playPause(): void {
            const active = root.active;
            if (active?.canTogglePlaying)
                active.togglePlaying();
        }

        function previous(): void {
            const active = root.active;
            if (active?.canGoPrevious)
                active.previous();
        }

        function next(): void {
            const active = root.active;
            if (active?.canGoNext)
                active.next();
        }

        function stop(): void {
            root.active?.stop();
        }

        target: "caelestiaMpris" // caelestia4: end-4 owns IPC target "mpris"
    }
}
