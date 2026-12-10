pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Caelestia.Services as CS
import qs.modules.caelestia.adapters as CA
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    // caelestia4: the dashboard's player (Players.active), the one its lyrics follow
    readonly property MprisPlayer activePlayer: CA.Players.active

    property var lyricsLines: []
    property int activeIndex: -1
    // caelestia4: "loading" only while Caelestia's lyrics service is looking (loadFromCaelestia)
    property string status: "no_info"
    property var slots: ["", "", "", "", "", "", ""]

    readonly property int before: 3
    readonly property int after:  3
    readonly property int total:  7

    function buildSlots(idx) {
        let result = []
        for (let i = 0; i < root.total; i++) {
            let lineIdx = idx - root.before + i
            if (lineIdx >= 0 && lineIdx < root.lyricsLines.length)
                result.push(root.lyricsLines[lineIdx].text || "♪")
            else
                result.push("")
        }
        return result
    }

    readonly property bool playing: root.activePlayer?.isPlaying ?? false
    readonly property bool synced: root.status === "ok" && root.lyricsLines.length > 0
    readonly property real leadSeconds: 0.15

    property real basePosition: 0
    property real baseTime: Date.now()

    function currentPosition() {
        return root.playing ? root.basePosition + (Date.now() - root.baseTime) / 1000 : root.basePosition
    }

    function resync() {
        if (!root.activePlayer) return
        root.activePlayer.positionChanged()
        readPositionTimer.restart()
    }

    function indexAt(pos) {
        const lines = root.lyricsLines
        let low = 0
        let high = lines.length - 1
        let result = -1
        while (low <= high) {
            const mid = (low + high) >> 1
            if (lines[mid].time <= pos) {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    function update() {
        boundaryTimer.stop()
        if (!root.synced) return
        const idx = root.indexAt(root.currentPosition() + root.leadSeconds)
        if (idx !== root.activeIndex) {
            root.activeIndex = idx
            root.slots = root.buildSlots(idx)
        }
        const next = root.lyricsLines[idx + 1]
        if (!root.playing || !next) return
        const delay = (next.time - root.leadSeconds - root.currentPosition()) * 1000
        boundaryTimer.interval = Math.max(1, Math.ceil(delay))
        boundaryTimer.start()
    }

    Timer {
        id: readPositionTimer
        interval: 80
        onTriggered: {
            root.basePosition = root.activePlayer?.position ?? 0
            root.baseTime = Date.now()
            root.update()
        }
    }

    Timer {
        id: boundaryTimer
        onTriggered: root.update()
    }

    Timer {
        id: driftTimer
        interval: 4000
        repeat: true
        running: root.synced && root.playing
        onTriggered: root.resync()
    }

    // caelestia4: the lyrics come from Caelestia's own service (Caelestia.Services Lyrics: LRCLIB, NetEase, QQ Music
    // and the rest of its chain, the backend and per-track offset chosen in the dashboard's lyrics, a cache on disk), the
    // same as the dashboard's lyrics; end4-pC's lyrics.py was never ported. Its lines become lyricsLines here, timed
    // with the track's offset. Lyrics without times can't follow the song here: they count as not found
    function loadFromCaelestia() {
        boundaryTimer.stop()
        const title = root.activePlayer?.trackTitle ?? ""
        const artist = root.activePlayer?.trackArtist ?? ""
        let lines = []
        if (CS.Lyrics.hasLyrics && CS.Lyrics.synced && title && artist) {
            const texts = CS.Lyrics.lyrics
            for (let i = 0; i < texts.length; i++)
                lines.push({ time: CS.Lyrics.timeForIndex(i), text: texts[i] })
        }
        root.lyricsLines = lines
        root.activeIndex = -1
        root.slots = root.buildSlots(-1)
        if (!title || !artist)
            root.status = "no_info"
        else if (CS.Lyrics.loading)
            root.status = "loading"
        else
            root.status = lines.length > 0 ? "ok" : "not_found"
        if (root.status === "ok")
            root.resync()
    }

    // the same track as the dashboard's lyrics (LyricList), so the one service isn't asked for two tracks in turn
    readonly property var _track: {
        const p = root.activePlayer
        if (p)
            CS.Lyrics.setTrack(p.trackArtist, p.trackTitle, p.trackAlbum, p.length)
        else
            CS.Lyrics.clearTrack()
        return p
    }

    Connections {
        target: CS.Lyrics
        function onLyricsChanged() { reloadDebounce.restart() }
        function onLoadingChanged() { reloadDebounce.restart() }
        function onSyncedChanged() { reloadDebounce.restart() }
        function onOffsetChanged() { reloadDebounce.restart() }
        // a new track: "loading" at once, looked at again once the service has started its search (its own wait is
        // 50 ms), so "not found" doesn't flash in between
        function onTrackChanged() {
            if (root.activePlayer?.trackTitle && root.activePlayer?.trackArtist)
                root.status = "loading"
            reloadDebounce.stop()
            trackSettle.restart()
        }
    }

    Timer {
        id: reloadDebounce
        interval: 50
        onTriggered: if (!trackSettle.running) root.loadFromCaelestia()
    }

    Timer {
        id: trackSettle
        interval: 300
        onTriggered: root.loadFromCaelestia()
    }

    // the indicator's click: ask Caelestia's service again
    function restartLyrics() {
        CS.Lyrics.refresh()
        reloadDebounce.restart()
    }

    Connections {
        target: root.activePlayer
        function onPlaybackStateChanged() { root.resync() }
    }

    Component.onCompleted: root.loadFromCaelestia()
}
