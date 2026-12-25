pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.services as E4 // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.caelestia.adapters
import "adapters/games.js" as Games

// caelestia4: mute games while they are in the background.
// Games only hear about focus through Wine/X11 focus events, and many have no "mute in background" option, so the
// shell does it: playback streams whose process (application.process.id) owns a game window (class matches
// caelestia.backgroundMute.classes, or Hyprland tagged it as a game: adapters/games.js) are muted while that window is
// not the focused one, and unmuted when it is focused again. Only streams muted here are ever unmuted, so a manual mute is kept. Opening shell panels
// (launcher, drawers) does not count as leaving the game: they are layers, not windows.
// The process id is a property of the PipeWire client, and only some clients (pipewire-pulse ones) copy it onto
// their stream nodes; Wine's native streams don't (Star Rail: the node has only client.id). Quickshell exposes nodes,
// not clients, so the client ids are mapped to process ids with pw-dump (clientPids). pw-dump is only a fallback:
// it runs only while the feature is on and a game window exists, and only when a ready stream has no
// application.process.id and a client id pw-dump hasn't mapped yet. A client that is missing from the dump (it
// connected just after it) is retried with a backoff (1 s doubling to 30 s), not every second. New streams, streams
// becoming ready or getting new properties, and mute changes are followed through each stream's own signals.
// When the sound system is restarted (adapters/SoundRestart.qml) every stream comes back under a new id, and WirePlumber
// remembers whether it was muted. So the games are unmuted first, nothing is done meanwhile, and they are muted again
// when it is over. WirePlumber saves a change only a moment later, so a game can still come back muted: `claims` knows
// for a while that this was not the user.
// Toggle: quick toggle "Mute games in background" / caelestia.backgroundMute.enable.
Scope {
    id: root

    readonly property var cfg: E4C.Config.options.caelestia.backgroundMute
    readonly property var classRegex: {
        try {
            return new RegExp(cfg.classes);
        } catch (e) {
            return /^(steam_app_\d+|gamescope)$/;
        }
    }

    readonly property var windows: E4.HyprlandData.windowList
    readonly property list<int> gamePids: windows.filter(w => Games.isGame(w, root.classRegex)).map(w => w.pid)
    readonly property int focusedPid: windows.find(w => w.focusHistoryID === 0)?.pid ?? -1
    readonly property list<PwNode> streams: Pipewire.nodes.values.filter(n => n.isStream && n.isSink && n.audio)

    property var mutedByUs: ({}) // PwNode id -> true
    property var clientPids: ({}) // PipeWire client id -> process id, from pw-dump
    readonly property bool paused: SoundRestart.busy
    property var claims: ({}) // "process id/stream name" -> true: muted here before the restart
    property int retryDelay: 1000 // next pw-dump retry for a client missing from the dump (doubles, max 30 s)

    function streamPid(stream: PwNode): int {
        const props = stream.properties;
        return parseInt(props["application.process.id"] ?? clientPids[props["client.id"]] ?? "-1");
    }

    function claimKey(stream: PwNode): string {
        return `${streamPid(stream)}/${stream.name}`;
    }

    function apply(): void {
        if (paused)
            return;
        // Only the streams that are there: PipeWire gives the id of one that is gone to another
        const muted = {};
        for (const stream of streams) {
            if (!stream.ready || !stream.audio) {
                if (mutedByUs[stream.id])
                    muted[stream.id] = true;
                continue;
            }
            const pid = streamPid(stream);
            const isGame = gamePids.includes(pid);
            const background = cfg.enable && isGame && pid !== focusedPid;
            const ours = mutedByUs[stream.id] || (stream.audio.muted && claims[claimKey(stream)]);
            if (background && !stream.audio.muted) {
                stream.audio.muted = true;
                muted[stream.id] = true;
            } else if (!background && ours) {
                stream.audio.muted = false;
            } else if (ours) {
                muted[stream.id] = true;
            }
        }
        mutedByUs = muted;
    }

    function restoreAll(): void {
        for (const stream of streams)
            if (mutedByUs[stream.id] && stream.ready && stream.audio)
                stream.audio.muted = false;
        mutedByUs = {};
    }

    // A ready stream that pw-dump has to map (no application.process.id, client not in clientPids yet)
    function needsClientLookup(): bool {
        if (!cfg.enable || gamePids.length === 0)
            return false;
        return streams.some(s => s.ready && s.properties["application.process.id"] === undefined && s.properties["client.id"] !== undefined && !(s.properties["client.id"] in clientPids));
    }

    function refreshClients(): void {
        if (needsClientLookup()) {
            clientsProc.running = true; // no-op while a dump is already running; its result is re-checked
        } else {
            // Nothing left to map (game closed, stream gone, feature off): drop any pending retry and its backoff
            retryTimer.stop();
            retryDelay = 1000;
        }
    }

    // Streams changed state (ready, properties, mute): look up new clients and re-apply, coalesced
    function update(): void {
        refreshClients();
        Qt.callLater(root.apply);
    }

    onPausedChanged: {
        if (!paused) {
            claimsTimer.restart();
            update();
        }
    }
    onFocusedPidChanged: apply()
    onGamePidsChanged: update()
    onStreamsChanged: update()
    Component.onDestruction: restoreAll()

    Connections {
        target: root.cfg

        function onEnableChanged(): void {
            root.update();
        }
    }

    Connections {
        target: SoundRestart

        function onAboutToRestart(): void {
            const claimed = {};
            for (const stream of root.streams)
                if (root.mutedByUs[stream.id])
                    claimed[root.claimKey(stream)] = true;
            claimsTimer.stop();
            root.claims = claimed;
            root.restoreAll();
            root.clientPids = {}; // the clients get new ids too
        }
    }

    // Long enough for the games to connect again and for WirePlumber to give their streams the old state
    Timer {
        id: claimsTimer

        interval: 10000
        onTriggered: root.claims = {}
    }

    // Per-stream signals, replacing the old 1 s re-check while a game ran: readiness and properties arrive after the
    // node appears, and a manual unmute of a backgrounded game is muted again (as the re-check did)
    Instantiator {
        model: root.streams

        delegate: QtObject {
            id: watcher

            required property PwNode modelData

            readonly property Connections nodeConn: Connections {
                target: watcher.modelData

                function onReadyChanged(): void {
                    root.update();
                }

                function onPropertiesChanged(): void {
                    root.update();
                }
            }

            readonly property Connections audioConn: Connections {
                target: watcher.modelData.audio

                function onMutedChanged(): void {
                    Qt.callLater(root.apply);
                }
            }
        }
    }

    Process {
        id: clientsProc

        command: ["sh", "-c", "pw-dump | jq -c '[.[] | select(.type == \"PipeWire:Interface:Client\") | {key: (.id | tostring), value: .info.props[\"application.process.id\"]}] | from_entries'"]
        stdout: StdioCollector {
            onStreamFinished: {
                let parsed = null;
                try {
                    parsed = JSON.parse(text);
                } catch (e) {
                    parsed = null;
                }
                if (parsed !== null)
                    root.clientPids = parsed;
                // Still unmapped (the client connected after this dump started, or pw-dump failed): retry later
                if (root.needsClientLookup()) {
                    retryTimer.interval = root.retryDelay;
                    root.retryDelay = Math.min(root.retryDelay * 2, 30000);
                    retryTimer.restart();
                } else {
                    root.retryDelay = 1000;
                }
                root.apply();
            }
        }
    }

    Timer {
        id: retryTimer

        onTriggered: root.refreshClients()
    }

    PwObjectTracker {
        objects: root.streams
    }
}
