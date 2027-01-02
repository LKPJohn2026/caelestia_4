// caelestia4: the quick sliders' card and the OSD for each made-up screen, with the real brightness adapter (see run.sh).
// Waits until the brightness row is shown on the screens of T_WANT alone, or 12 s, and a second more. Then prints
// "BRIGHT rows=<screen>:<level> ..." and "BRIGHT osd=<screen> ..." for the screens that offer it, moves the sliders
// that T_MOVES names, or presses the key, and prints "BRIGHT DONE"
import QtQuick
import Quickshell
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.osd as Osd
import qs.modules.caelestia.utilities.cards

ShellRoot {
    id: root

    readonly property string want: Quickshell.env("T_WANT") || ""
    readonly property var moves: (Quickshell.env("T_MOVES") || "").split(" ").filter(m => m)
    property int ticks: 0
    property int stage: 0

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
    function row(at) {
        return find(screens.itemAt(at)?.card ?? null, x => x.icon === "light_mode" && x.moved !== undefined);
    }
    function osdSlider(at) {
        return find(screens.itemAt(at)?.osd ?? null, x => String(x.icon ?? "").startsWith("brightness_") && x.visible && x.width > 0);
    }
    function each(make) {
        const out = [];
        for (let i = 0; i < screens.count; i++) {
            const text = make(i, screens.itemAt(i).modelData.name);
            if (text)
                out.push(text);
        }
        return out.join(" ");
    }

    FloatingWindow {
        implicitWidth: 800
        implicitHeight: 600
        visible: true

        Repeater {
            id: screens

            model: Quickshell.screens

            Item {
                id: place

                required property var modelData
                readonly property Item card: sliders
                readonly property Item osd: osdContent
                readonly property var brightness: Brightness.getMonitorForScreen(modelData)
                readonly property ScreenState screenState: ScreenState {
                    modelData: place.modelData
                }

                anchors.fill: parent

                Sliders {
                    id: sliders
                    width: 400
                    screenState: place.screenState
                }
                Osd.Content {
                    id: osdContent
                    x: 450
                    monitor: place.brightness
                    screenState: place.screenState
                    volume: 0.5
                    muted: false
                    sourceVolume: 0.5
                    sourceMuted: false
                    brightness: place.brightness?.brightness ?? 0
                }
            }
        }
    }

    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            root.ticks += 1;
            if (root.stage === 0) {
                const ready = screens.count > 0 && root.row(0) !== null;
                if (ready && root.ticks >= 10 && root.each((i, name) => root.row(i)?.visible ? name : "") === root.want || root.ticks > 120) {
                    root.stage = 1;
                    root.ticks = 0;
                }
            } else if (root.stage === 1 && root.ticks >= 10) {
                // (rows that are missing would read as not offered)
                if (root.each((i, name) => root.row(i) ? "" : name) !== "") {
                    console.log("BRIGHT ERROR no brightness row in the card");
                    Qt.quit();
                    return;
                }
                console.log("BRIGHT rows=" + root.each((i, name) => root.row(i).visible ? `${name}:${Math.round(root.row(i).value * 100)}%` : ""));
                console.log("BRIGHT osd=" + root.each((i, name) => root.osdSlider(i) ? name : ""));
                root.stage = 2;
                root.ticks = 0;
            } else if (root.stage === 2 && root.ticks >= 10) {
                // One move a second: a monitor takes one at a time
                root.ticks = 0;
                const move = root.moves.shift();
                if (move === undefined) {
                    console.log("BRIGHT DONE");
                    Qt.quit();
                } else if (move === "key") {
                    Brightness.increaseBrightness();
                } else {
                    const [name, value] = move.split("=");
                    root.each((i, screen) => {
                        if (screen === name)
                            root.row(i).moved(Number(value));
                        return "";
                    });
                }
            }
        }
    }
}
