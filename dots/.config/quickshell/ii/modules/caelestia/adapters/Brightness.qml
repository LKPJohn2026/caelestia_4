pragma Singleton
pragma ComponentBehavior: Bound
// caelestia4: Caelestia's own brightness service (upstream services/Brightness.qml, vendored 21a75375), replacing the
// adapter over end-4's Brightness (2026-10-22). It is the only ddcutil / brightnessctl manager (two would race on the
// DDC/CI bus): end-4's Brightness must not be instantiated. Keys: caelestia:brightnessUp/Down; IPC target "brightness"
// (get / set, brightnessctl-style values such as +5% or 10%-). end-4's DDC anti-flashbang dimming isn't available
// here; the anti-flashbang quick toggle uses end-4's shader, which doesn't need it.
// caelestia4: a screen has brightness (Monitor.ready) only once its own level was read: an Apple display, a monitor with
// DDC, or a built-in panel through the backlight. Every other screen has none: nothing is shown for it and nothing is
// written. brightnessctl is always given --class=backlight: without a class it takes the first light of any kind, a
// keyboard's or a network card's where there is no backlight.

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.modules.caelestia.components.misc

Singleton {
    id: root

    property list<var> ddcMonitors: []
    readonly property var ddcMonitorMap: {
        const map = {};
        for (const m of ddcMonitors)
            map[m.connector] = m;
        return map;
    }
    readonly property list<Monitor> monitors: variants.instances // qmllint disable incompatible-type
    property bool appleDisplayPresent: false

    function getMonitorForScreen(screen: ShellScreen): var {
        return monitors.find(m => m.modelData === screen) ?? null; // qmllint disable missing-property
    }

    function getMonitor(query: string): var {
        if (query === "active") {
            return monitors.find(m => Hypr.monitorFor(m.modelData)?.focused); // qmllint disable missing-property
        }

        if (query.startsWith("model:")) {
            const model = query.slice(6);
            return monitors.find(m => m.modelData.model === model); // qmllint disable missing-property
        }

        if (query.startsWith("serial:")) {
            const serial = query.slice(7);
            return monitors.find(m => m.modelData.serialNumber === serial); // qmllint disable missing-property
        }

        if (query.startsWith("id:")) {
            const id = parseInt(query.slice(3), 10);
            return monitors.find(m => Hypr.monitorFor(m.modelData)?.id === id); // qmllint disable missing-property
        }

        return monitors.find(m => m.modelData.name === query); // qmllint disable missing-property
    }

    // caelestia4: the screen the brightness keys move: the focused one, or the built-in panel when that one has no
    // brightness (a laptop's keys go on working with the focus on an outside screen)
    function keyMonitor(): var {
        const active = getMonitor("active");
        if (active?.ready)
            return active;
        return monitors.find(m => m.ready && m.control === "backlight") ?? null; // qmllint disable missing-property
    }

    function increaseBrightness(): void {
        const monitor = keyMonitor();
        if (monitor)
            monitor.setBrightness(monitor.brightness + GlobalConfig.services.brightnessIncrement);
    }

    function decreaseBrightness(): void {
        const monitor = keyMonitor();
        if (monitor)
            monitor.setBrightness(monitor.brightness - GlobalConfig.services.brightnessIncrement);
    }

    onMonitorsChanged: {
        ddcMonitors = [];
        ddcProc.running = true;
    }

    Variants {
        id: variants

        model: Screens.real // Don't respect excluded screens cause ipc (caelestia4: but not FALLBACK / placeholder screens)

        Monitor {}
    }

    Process {
        running: true
        command: ["sh", "-c", "asdbctl get"] // To avoid warnings if asdbctl is not installed
        stdout: StdioCollector {
            onStreamFinished: root.appleDisplayPresent = text.trim().length > 0
        }
    }

    Process {
        id: ddcProc

        command: ["ddcutil", "detect", "--brief"]
        stdout: StdioCollector {
            // caelestia4: a display without a bus or a connector in its block is left out: it threw here, and then no
            // monitor had DDC
            onStreamFinished: root.ddcMonitors = text.trim().split("\n\n").filter(d => d.startsWith("Display ")).map(d => ({
                        busNum: d.match(/I2C bus:[ ]*\/dev\/i2c-([0-9]+)/)?.[1] ?? "",
                        connector: (d.match(/DRM connector:\s+(.*)/)?.[1] ?? "").trim().replace(/^card\d+-/, "") // strip "card1-"
                    })).filter(d => d.busNum !== "" && d.connector !== "")
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessUp"
        description: "Increase brightness"
        onPressed: root.increaseBrightness()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessDown"
        description: "Decrease brightness"
        onPressed: root.decreaseBrightness()
    }

    IpcHandler {
        function get(): real {
            return getFor("active");
        }

        // Allows searching by active/model/serial/id/name
        function getFor(query: string): real {
            const monitor = root.getMonitor(query);
            return monitor?.ready ? monitor.brightness : -1;
        }

        function set(value: string): string {
            return setFor("active", value);
        }

        // Handles brightness value like brightnessctl: 0.1, +0.1, 0.1-, 10%, +10%, 10%-
        function setFor(query: string, value: string): string {
            const monitor = root.getMonitor(query);
            if (!monitor)
                return "Invalid monitor: " + query;
            if (!monitor.ready)
                return `Monitor ${monitor.modelData.name} has no brightness that can be set`;

            let targetBrightness;
            if (value.endsWith("%-")) {
                const percent = parseFloat(value.slice(0, -2));
                targetBrightness = monitor.brightness - (percent / 100);
            } else if (value.startsWith("+") && value.endsWith("%")) {
                const percent = parseFloat(value.slice(1, -1));
                targetBrightness = monitor.brightness + (percent / 100);
            } else if (value.endsWith("%")) {
                const percent = parseFloat(value.slice(0, -1));
                targetBrightness = percent / 100;
            } else if (value.startsWith("+")) {
                const increment = parseFloat(value.slice(1));
                targetBrightness = monitor.brightness + increment;
            } else if (value.endsWith("-")) {
                const decrement = parseFloat(value.slice(0, -1));
                targetBrightness = monitor.brightness - decrement;
            } else if (value.includes("%") || value.includes("-") || value.includes("+")) {
                return `Invalid brightness format: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;
            } else {
                targetBrightness = parseFloat(value);
            }

            if (isNaN(targetBrightness))
                return `Failed to parse value: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;

            monitor.setBrightness(targetBrightness);

            return `Set monitor ${monitor.modelData.name} brightness to ${+monitor.brightness.toFixed(2)}`;
        }

        target: "brightness"
    }

    component Monitor: QtObject {
        id: monitor

        required property ShellScreen modelData
        readonly property var ddcInfo: root.ddcMonitorMap[modelData?.name] ?? null
        readonly property bool isDdc: ddcInfo !== null
        readonly property string busNum: ddcInfo?.busNum ?? ""
        readonly property bool isAppleDisplay: root.appleDisplayPresent && (modelData?.model.startsWith("StudioDisplay") ?? false)
        // caelestia4: what sets this screen's brightness. A built-in panel is known by its kind of connector; any
        // other screen without DDC has none ("": the backlight is the panel's, not an outside screen's)
        readonly property string control: isAppleDisplay ? "apple" : isDdc ? "ddc" : /^(eDP|LVDS|DSI)-/.test(modelData?.name ?? "") ? "backlight" : ""
        // the maximum on the screen's own scale (DDC monitors differ: 100, 255...), 0 until a level was read
        property int rawMax: 0
        readonly property bool ready: control !== "" && rawMax > 0
        property bool readAgain: false // what to read changed while a reading ran
        // A monitor with DDC may not answer at once (still waking at login, a busy bus): it is asked a few more times,
        // or it would stay without brightness until the screens change
        property int readsLeft: 0
        property real brightness
        property real queuedBrightness: NaN

        readonly property Process initProc: Process {
            stdout: StdioCollector {
                onStreamFinished: {
                    if (monitor.readAgain)
                        return; // asked of what this screen was before
                    let cur, max;
                    if (monitor.control === "apple")
                        [cur, max] = [parseInt(text.match(/(\d+)\s*$/)?.[1]), 101]; // asdbctl writes "brightness 45"
                    else if (monitor.control !== "")
                        [cur, max] = text.trim().split(/\s+/).slice(3).map(v => /^\d+$/.test(v) ? parseInt(v) : NaN);
                    // an answer that isn't a level (no such device, a monitor that doesn't speak DDC): no brightness
                    if (!(max > 0) || !(cur >= 0)) {
                        if (monitor.control === "ddc" && monitor.readsLeft > 0) {
                            monitor.readsLeft -= 1;
                            monitor.retry.restart();
                        }
                        return;
                    }
                    monitor.brightness = Math.min(1, cur / max);
                    monitor.rawMax = max;
                }
            }
            onRunningChanged: {
                if (!running && monitor.readAgain)
                    monitor.read();
            }
        }

        readonly property Timer retry: Timer {
            interval: 2000
            onTriggered: monitor.read()
        }

        readonly property Timer timer: Timer {
            interval: 500
            onTriggered: {
                if (!isNaN(monitor.queuedBrightness)) {
                    monitor.setBrightness(monitor.queuedBrightness);
                    monitor.queuedBrightness = NaN;
                }
            }
        }

        function setBrightness(value: real): void {
            if (!ready)
                return;
            value = Math.max(0, Math.min(1, value));
            const rounded = Math.round(value * 100);
            if (Math.round(brightness * 100) === rounded)
                return;

            if (isDdc && timer.running) {
                queuedBrightness = value;
                return;
            }

            brightness = value;

            if (control === "apple")
                Quickshell.execDetached(["asdbctl", "set", rounded]);
            else if (control === "ddc")
                Quickshell.execDetached(["ddcutil", "-b", busNum, "setvcp", "10", Math.round(value * rawMax)]); // on the monitor's own scale
            else
                Quickshell.execDetached(["brightnessctl", "--class=backlight", "s", `${rounded}%`]);

            if (isDdc)
                timer.restart();
        }

        function initBrightness(): void {
            rawMax = 0; // none until this reading says so
            readsLeft = 3;
            retry.stop();
            read();
        }

        function read(): void {
            if (initProc.running) {
                readAgain = true; // its answer is of the old command: dropped, and read anew when it ends
                return;
            }
            readAgain = false;
            // (DDC without a bus: the bus number follows in a moment, and is read then)
            if (control === "" || (control === "ddc" && busNum === ""))
                return;
            if (control === "apple")
                initProc.command = ["asdbctl", "get"];
            else if (control === "ddc")
                initProc.command = ["ddcutil", "-b", busNum, "getvcp", "10", "--brief"];
            else
                initProc.command = ["sh", "-c", "echo a b c $(brightnessctl --class=backlight g) $(brightnessctl --class=backlight m)"];

            initProc.running = true;
        }

        onBusNumChanged: initBrightness()
        onControlChanged: initBrightness()
        Component.onCompleted: initBrightness()
    }
}
