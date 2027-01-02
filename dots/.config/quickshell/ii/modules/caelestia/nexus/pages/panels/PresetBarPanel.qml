pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.nexus.common
import qs.modules.caelestia.nexus.pages.wallandstyle.widgets
import qs.modules.common as E4C // caelestia4: keep (whether presets are on)
import qs.modules.end4pc as E4PC // caelestia4: keep (End4PcState.nexusSummary: what the preset's bar gives, read-only)
import qs.services as E4S // caelestia4: keep (WorkspacePresets: the preset applied last)

// caelestia4: Panels > Preset bar (route panels/presetBar). What the bar a preset brings looks like, read-only (it is
// shown only with "Use its layout too" on, e4:background.usePresetLayout, which this page links to while it is off): the
// preset owns the end-4 bar and dock (scripts/presets/preset-import.py rewrites e4:end4pc.* on every apply), so an
// editor here would be undone by the next apply (the owner's choice: a read-only view). Everything shown comes from
// End4PcState.nexusSummary, the one member tools/tests/end4pc-switch lets Nexus read; Nexus never reads options.end4pc
// itself. Two things can be done here: reset the dock pins kept for the preset (they win over its own at each apply),
// and the owner's own settings the end-4 bar reads, which stay theirs whatever the preset (below, or linked).
PageBase {
    id: root

    readonly property var summary: E4PC.End4PcState.nexusSummary
    readonly property bool endFour: root.summary.active
    readonly property string script: Quickshell.shellPath("scripts/presets/preset-import.py")

    // the preset applied last and whether dock pins are kept for it (preset-import --list --json: current, ownPins)
    property string current
    property bool ownPins
    property string pinStatus

    // the preset applied last, named as the Presets page names it (PanelsPage's Bar in use does the same)
    readonly property string presetTitle: {
        const folder = E4S.WorkspacePresets.current.split("--").pop().replace(/[-_]+/g, " ").trim();
        return folder.split(" ").map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
    }

    function edgeName(edge: string): string {
        switch (edge) {
        case "bottom":
            return Tr.trCtx("Bottom", "screen edge");
        case "left":
            return Tr.trCtx("Left", "screen edge");
        case "right":
            return Tr.trCtx("Right", "screen edge");
        }
        return Tr.trCtx("Top", "screen edge");
    }

    function onOff(on: bool): string {
        return on ? Tr.tr("On") : Tr.tr("Off");
    }

    // Reset dock pins: the preset's own pins from its next apply (--reset-pins), then that apply at once, so the dock
    // shows them now. The page is only offered this while presets are on and the end-4 bar is up (an apply needs both)
    function resetPins(): void {
        if (runProc.running || !root.current)
            return;
        root.pinStatus = Tr.tr("Resetting…");
        runProc.nextApply = root.current;
        runProc.command = [root.script, "--reset-pins", root.current];
        runProc.running = true;
    }

    title: Tr.tr("Preset bar")
    isSubPage: true

    Component.onCompleted: listProc.running = true

    // Properties: PageBase's default property takes the page's one content item
    readonly property Process listProc: Process {
        command: [root.script, "--list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    root.current = d.current ?? "";
                    const p = (d.presets ?? []).find(x => x.name === root.current);
                    root.ownPins = !!p?.ownPins;
                } catch (e) {
                    root.ownPins = false;
                }
            }
        }
    }

    readonly property Process runProc: Process {
        property string nextApply // the preset to apply again once its pins are reset

        onExited: code => {
            if (code !== 0) {
                root.pinStatus = Tr.tr("Failed (exit code %1)").arg(code);
                root.runProc.nextApply = "";
            } else if (root.runProc.nextApply) {
                // started after this handler, once the process has fully stopped
                const name = root.runProc.nextApply;
                root.runProc.nextApply = "";
                Qt.callLater(() => {
                    root.runProc.command = [root.script, name];
                    root.runProc.running = true;
                });
                return;
            } else {
                // TRANSLATORS: %1 = the preset's name
                root.pinStatus = Tr.tr("Dock pins of %1: the preset's own again").arg(root.presetTitle || root.current);
            }
            root.listProc.running = true;
        }
    }

    // a pin changed on the dock (kept for the preset) or a preset applied elsewhere: the pin state again
    readonly property FileView pinsFile: FileView {
        path: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia4/dock-pins.json`
        watchChanges: true
        printErrors: false
        onFileChanged: root.listProc.running = true
    }
    readonly property FileView currentFile: FileView {
        path: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia4/preset-current`
        watchChanges: true
        printErrors: false
        onFileChanged: root.listProc.running = true
    }

    RowGroup {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        InfoRow {
            icon: "toolbar"
            label: root.endFour ? (root.presetTitle ? Tr.tr("Bar of the preset %1").arg(root.presetTitle) : Tr.tr("Preset's bar")) : Tr.tr("Standard bar")
            subtext: root.endFour ? Tr.tr("Set by the preset. Applying another preset replaces it.") : Tr.tr("The standard bar is in use. A preset's own bar and dock show here once “Use its layout too” is on.")
        }

        // how to get a preset's bar: the setting is on the Presets page, next to the preset picker
        SettingLinkRow {
            visible: !root.endFour
            nState: root.nState
            target: "e4:background.usePresetLayout"
        }

        RowButton {
            icon: "palette"
            text: Tr.tr("Change preset")
            subtext: Tr.tr("Wallpaper & style > Presets")
            onClicked: root.nState.navigate("appearance/presets")
        }

        // what the preset's bar gives, only while it is the bar in use (otherwise these would describe a bar not shown)
        SectionHeader {
            visible: root.endFour
            text: Tr.tr("From the preset")
        }

        InfoRow {
            visible: root.endFour
            label: Tr.tr("Edge")
            value: root.edgeName(root.summary.edge)
        }

        InfoRow {
            visible: root.endFour
            label: Tr.tr("Items")
            // TRANSLATORS: how many items each part of the bar has, e.g. "3 left · 1 middle · 4 right"
            value: Tr.tr("%1 left · %2 middle · %3 right").arg(root.summary.left).arg(root.summary.middle).arg(root.summary.right)
        }

        InfoRow {
            visible: root.endFour
            label: Tr.tr("Dock")
            // TRANSLATORS: %1 = a screen edge (Bottom, Left, Right), %2 = how many apps are pinned, e.g. "Bottom · 5 pins"
            value: root.summary.dock ? Tr.tr("%1 · %2").arg(root.edgeName(root.summary.dockEdge)).arg(Tr.trN("%n pin", "%n pins", root.summary.dockPins)) : root.onOff(false)
        }

        // The island is on every end-4 preset (the bar adds it to the middle when the preset lacks it); a vertical bar
        // has none in the bar (end-4-pC draws none there), only Super+M's panel at the top centre (islandMode)
        InfoRow {
            visible: root.endFour
            label: Tr.tr("Dynamic island")
            value: root.summary.islandMode === "panel" ? Tr.tr("With Super+M, at the top centre") : root.onOff(root.summary.islandMode === "bar")
            subtext: root.summary.islandMode === "bar" ? Tr.tr("Always on with the preset's bar. Super+M or a click on it expands it") : ""
        }

        // The owner's rule: the Caelestia dashboard never opens while the preset's bar is up
        InfoRow {
            visible: root.endFour
            icon: "keyboard"
            label: Tr.tr("Super+M opens the dynamic island, not the dashboard")
            subtext: Tr.tr("The dashboard stays off while the preset's bar is up")
        }

        InfoRow {
            visible: root.endFour
            label: Tr.tr("Screen frame")
            // TRANSLATORS: the preset's screen frame thickness in pixels
            value: root.summary.frame > 0 ? Tr.tr("%1 px").arg(root.summary.frame) : root.onOff(false)
        }

        InfoRow {
            visible: root.endFour
            label: Tr.tr("Auto-hide")
            value: root.onOff(root.summary.autoHide)
        }

        InfoRow {
            visible: root.endFour
            icon: "keyboard"
            label: Tr.tr("Super+J hides or shows it on the focused screen")
            subtext: root.summary.hiddenScreens > 0 ? Tr.trN("Hidden now on %n screen", "Hidden now on %n screens", root.summary.hiddenScreens) : ""
        }

        // the dock pins: the preset's own, or the ones changed on the dock (kept for this preset, and winning at each
        // apply until reset)
        SectionHeader {
            visible: root.endFour && root.summary.dock
            text: Tr.tr("Dock pins")
        }

        RowButton {
            visible: root.endFour && root.summary.dock
            disabled: root.runProc.running || !root.ownPins || !E4C.Config.options.background.presetsEnabled
            icon: root.runProc.running ? "hourglass_top" : "restart_alt"
            text: Tr.tr("Reset dock pins")
            subtext: root.pinStatus || (root.ownPins ? Tr.tr("Yours: the pins you changed on the dock are kept for this preset. Reset brings back its own.") : Tr.tr("From the preset: its own pins"))
            onClicked: root.resetPins()
        }

        // the owner's own settings the end-4 bar reads: theirs whatever the preset, so they stay editable
        SectionHeader {
            text: Tr.tr("Your settings")
        }

        ToggleRow {
            setting: "e4:caelestia.presetBarPopouts"
        }

        ToggleRow {
            setting: "e4:interactions.deadPixelWorkaround.enable"
        }

        SettingLinkRow {
            nState: root.nState
            target: "e4:tray.monochromeIcons"
        }

        SettingLinkRow {
            nState: root.nState
            target: "e4:time.shortDateFormat"
        }

        SettingLinkRow {
            nState: root.nState
            target: "e4:appearance.fonts.iconNerd"
        }

        SettingLinkRow {
            nState: root.nState
            target: "c:services.defaultPlayer"
        }
    }
}
