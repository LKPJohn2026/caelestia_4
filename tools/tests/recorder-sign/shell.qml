import QtQuick
import Quickshell
import qs.modules.caelestia.adapters

// Says every change of the state the bar's recording sign shows; run.sh plays the recorder
ShellRoot {
    readonly property string state: `running=${Recorder.running} paused=${Recorder.paused}`
    onStateChanged: console.log("STATE", state)

    Connections {
        target: Recorder
        function onElapsedChanged(): void {
            if (Recorder.elapsed >= 3600)
                console.log("CLOCK", Recorder.clock(Recorder.elapsed));
        }
    }

    Component.onCompleted: console.log("UP", Recorder.clock(0), Recorder.clock(65), Recorder.clock(3725))
}
