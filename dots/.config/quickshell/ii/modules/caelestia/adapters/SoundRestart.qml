pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Caelestia
import Caelestia.I18n

// caelestia4: restarts the sound system (scripts/caelestia4/restart-audio.sh) for the key, Nexus > Audio, the audio popout
// and the launcher, and says how it went. Quickshell connects to the new PipeWire by itself.
Singleton {
    id: root

    // From restart() until the sound is back, or it is clear that it isn't: BackgroundMute.qml and Audio.qml wait then
    readonly property bool busy: state.busy
    readonly property bool waiting: state.busy && state.restarted // PipeWire runs again, the devices are still to come
    property int waitMs: 10000 // for an output device, once PipeWire runs again
    property int settleMs: 2000 // the devices come back one after another: how long none may change, unless they are the ones from before

    // Just before it: the last moment to change something in the PipeWire that goes away
    signal aboutToRestart

    // PulseAudio's part of PipeWire puts a "Dummy Output" there while there is no output: at every start before the devices
    // are found, and for good when there are none
    function isDevice(node: PwNode): bool {
        return !!node && node.name !== "auto_null";
    }

    function restart(): void {
        if (state.busy)
            return;
        state.restarted = false;
        state.sinkBefore = Pipewire.defaultAudioSink?.name ?? "";
        state.sourceBefore = Pipewire.defaultAudioSource?.name ?? "";
        state.oldGone = !Pipewire.defaultAudioSink;
        state.busy = true;
        aboutToRestart();
        // Later, so that what was changed just now is sent first
        Qt.callLater(() => {
            proc.running = true;
        });
    }

    // Whether the new output is there. Right after the restart the old one can still seem to be: Quickshell hasn't heard yet.
    // The first device to come back needn't be the one that stays, so others than before get a moment
    function check(): void {
        settleTimer.stop();
        const sink = Pipewire.defaultAudioSink;
        const source = Pipewire.defaultAudioSource;
        if (!state.busy || !state.restarted || !state.oldGone || !isDevice(sink) || !sink.ready)
            return;
        if (sink.name === state.sinkBefore && (source?.name ?? "") === state.sourceBefore && (!source || source.ready))
            Qt.callLater(root.finish); // after everything that follows the default device has heard of this one
        else
            settleTimer.start();
    }

    function finish(): void {
        if (!state.busy)
            return;
        waitTimer.stop();
        settleTimer.stop();
        state.busy = false;
        const sink = Pipewire.defaultAudioSink;
        if (isDevice(sink) && sink.ready)
            Toaster.toast(Tr.tr("Sound restarted"), Tr.tr("An app that stays silent needs to be restarted"), "volume_up", Toast.Success);
        else
            Toaster.toast(Tr.tr("Sound restarted, but no output device is there yet"), Tr.tr("Check the cable, or unplug the device and plug it in again"), "volume_off", Toast.Warning);
    }

    function fail(why: string): void {
        state.busy = false;
        Toaster.toast(Tr.tr("Couldn't restart sound"), why, "error", Toast.Error);
    }

    QtObject {
        id: state

        property bool busy
        property bool restarted // the script is done
        property bool oldGone // the output from before is gone
        property string sinkBefore
        property string sourceBefore
    }

    Process {
        id: proc

        command: ["bash", Quickshell.shellPath("scripts/caelestia4/restart-audio.sh")]
        onExited: code => {
            if (code === 0) {
                state.restarted = true;
                waitTimer.restart();
                root.check();
            } else if (code === 2) {
                root.fail(Tr.tr("This computer doesn't use PipeWire"));
            } else {
                root.fail(Tr.tr("The sound system didn't start again. Its log: journalctl --user -u pipewire -u wireplumber"));
            }
        }
    }

    Timer {
        id: waitTimer

        interval: root.waitMs
        onTriggered: root.finish()
    }

    Timer {
        id: settleTimer

        interval: root.settleMs
        onTriggered: root.finish()
    }

    Connections {
        function onDefaultAudioSinkChanged(): void {
            state.oldGone = true;
            root.check();
        }

        function onDefaultAudioSourceChanged(): void {
            root.check();
        }

        target: Pipewire
        enabled: state.busy
    }

    Connections {
        function onReadyChanged(): void {
            root.check();
        }

        target: Pipewire.defaultAudioSink
        enabled: state.busy
    }

    Connections {
        function onReadyChanged(): void {
            root.check();
        }

        target: Pipewire.defaultAudioSource
        enabled: state.busy
    }

    // A node is only ready while something follows it
    PwObjectTracker {
        objects: state.busy ? [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource].filter(n => n) : []
    }

    IpcHandler {
        function restart(): void {
            root.restart();
        }

        target: "soundRestart"
    }
}
