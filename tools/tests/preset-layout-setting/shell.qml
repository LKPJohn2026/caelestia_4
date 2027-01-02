// caelestia4: the real switch between the two bars (End4PcState) and the real Presets and Preset bar pages of Nexus on a
// made-up home's settings (see run.sh). Prints "LOOK shown=..." each time another bar is the one to draw, from the moment
// the settings are read: end4, caelestia, none (the gap between them) or both. LOOK_STEPS, comma separated, run one after
// the other, each after a pause: "tick" works the "Use its layout too" row of the Presets page as the keyboard does,
// "next" runs what Ctrl+Super+P runs, "undo" and "off" what those rows run, "wait" does nothing. After the start and after each step:
// "LOOK at=STEP shown=... setting=... row=on|off|missing barpage=yes|no", and the settings file is copied to
// LOOK_OUT/STEP.json. Then "LOOK DONE"
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.end4pc as E4PC
import qs.modules.caelestia.nexus
import qs.modules.caelestia.nexus.pages.panels
import qs.modules.caelestia.nexus.pages.wallandstyle

ShellRoot {
    id: root

    readonly property string setting: "e4:background.usePresetLayout"
    readonly property var steps: (Quickshell.env("LOOK_STEPS") || "").split(",").filter(s => s)
    readonly property string out: Quickshell.env("LOOK_OUT")
    readonly property string script: Quickshell.shellPath("scripts/presets/preset-import.py")
    property int at: -1 // -1: the start
    property int quiet: 0
    property int waited: 0
    property string shown

    function find(item, test) {
        if (!item)
            return null;
        if (test(item))
            return item;
        for (const child of item.children) {
            const f = find(child, test);
            if (f)
                return f;
        }
        return null;
    }
    function row() {
        return find(presets.item, x => x.setting === root.setting && x.keyToggle !== undefined);
    }
    function bar() {
        const s = E4PC.End4PcState;
        return s.barActive ? (s.caelestiaHidden ? "end4" : "both") : s.caelestiaHidden ? "none" : "caelestia";
    }
    function look() {
        const now = bar();
        if (now !== shown) {
            shown = now;
            quiet = 0;
            console.log("LOOK shown=" + now);
        }
    }
    function mark() {
        const name = at < 0 ? "start" : `${at + 1}-${steps[at]}`;
        const r = row();
        // the Preset bar page leads to the setting: its row, or a link to it
        const link = find(barPage.item, x => (x.setting === root.setting || x.target === root.setting) && x.visible);
        console.log(`LOOK at=${name} shown=${shown} setting=${Config.options.background.usePresetLayout} row=${r ? (r.checked ? "on" : "off") : "missing"} barpage=${link ? "yes" : "no"}`);
        Quickshell.execDetached(["cp", Directories.shellConfigPath.toString().replace("file://", ""), `${out}/${name}.json`]);
    }
    function step(name) {
        if (name === "tick")
            row()?.keyToggle();
        else if (name !== "wait")
            command.exec([script, {next: "--next", undo: "--undo", off: "--disable"}[name]]);
    }

    Process {
        id: command
        onExited: code => {
            if (code !== 0)
                console.log("LOOK FAIL a preset command gave exit " + code);
        }
    }

    NexusState {
        id: nexusState
    }

    FloatingWindow {
        implicitWidth: 900
        implicitHeight: 900
        visible: true

        Loader {
            id: presets
            anchors.fill: parent
            active: Config.ready
            sourceComponent: PresetSelect {
                nState: nexusState
            }
        }
        Loader {
            id: barPage
            anchors.fill: parent
            active: Config.ready
            sourceComponent: PresetBarPanel {
                nState: nexusState
            }
        }
    }

    // Every change as it happens: the two never flip in one moment, so a wrong bar for an instant is seen too
    Connections {
        target: Config.ready ? E4PC.End4PcState : null
        function onBarActiveChanged() {
            root.look();
        }
        function onCaelestiaHiddenChanged() {
            root.look();
        }
    }

    Timer {
        interval: 50
        repeat: true
        running: true
        onTriggered: {
            root.waited += 1;
            if (root.waited > 1200) {
                console.log("LOOK FAIL took too long");
                Qt.quit();
            }
            if (!Config.ready)
                return;
            root.look();
            // 2 s with nothing new: the gaps (200 ms), the config's own delays (50 ms) and a command are over
            if (command.running || ++root.quiet < 40)
                return;
            root.quiet = 0;
            root.mark();
            root.at += 1;
            if (root.at < root.steps.length) {
                root.step(root.steps[root.at]);
            } else {
                console.log("LOOK DONE");
                leave.start();
            }
        }
    }
    Timer {
        id: leave
        interval: 300 // the last copy
        onTriggered: Qt.quit()
    }
}
