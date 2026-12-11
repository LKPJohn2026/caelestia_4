pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n

// TODO: handle this better later

Item {
    id: model

    property alias visibleModel: visibleModel
    property string activeLabel: ""
    property int activeIndex: -1
    property var _xkbMap: ({})
    property bool _notifiedLimit: false
    // caelestia4: Caelestia4.Native's HyprIpc (reads Hyprland's socket, no hyprctl fork), made at run time so a missing
    // module cannot stop this file (and the bar's popouts) loading; null until first used, or when it is not there
    property var _hyprIpcHolder: null
    property bool _hyprIpcTried: false

    function start() {
        xkbXmlBase.running = true;
        _readKbLayoutOpt();
    }

    function refresh() {
        _notifiedLimit = false;
        _readKbLayoutOpt();
    }

    // caelestia4: HyprIpc when it is installed and Hyprland's socket is there, else null (then the hyprctl Processes)
    function _ipc() {
        if (!_hyprIpcTried) {
            _hyprIpcTried = true;
            try {
                _hyprIpcHolder = Qt.createQmlObject("import QtQml\nimport Caelestia4.Native\nQtObject { readonly property QtObject ipc: HyprIpc }", model, "HyprIpcGuard");
            } catch (e) {
                _hyprIpcHolder = null;
            }
        }
        const ipc = _hyprIpcHolder?.ipc ?? null;
        return ipc && ipc.available ? ipc : null;
    }

    function _readKbLayoutOpt() {
        const ipc = _ipc();
        if (ipc)
            ipc.requestJson("getoption input:kb_layout", (ok, data) => model && model._onKbLayoutOpt(ok ? data : null));
        else
            getKbLayoutOpt.running = true;
    }

    function _readLayoutsFromDevices() {
        const ipc = _ipc();
        if (ipc)
            ipc.requestJson("devices", (ok, data) => model && model._onLayoutsFromDevices(ok ? data : null));
        else
            fetchLayoutsFromDevices.running = true;
    }

    function _readActiveLayouts() {
        const ipc = _ipc();
        if (ipc)
            ipc.requestJson("devices", (ok, data) => model && model._onActiveLayouts(ok ? data : null));
        else
            fetchActiveLayouts.running = true;
    }

    // j: the parsed `getoption input:kb_layout` reply, or null when it could not be read
    function _onKbLayoutOpt(j) {
        const raw = (j?.str || j?.value || "").toString().trim();
        if (raw.length) {
            _setLayouts(raw);
            _readActiveLayouts();
            return;
        }
        _readLayoutsFromDevices();
    }

    // dev: the parsed `devices` reply, or null
    function _onLayoutsFromDevices(dev) {
        const kb = dev?.keyboards?.find(k => k.main) || dev?.keyboards?.[0];
        const raw = (kb?.layout || "").trim();
        if (raw.length)
            _setLayouts(raw);
        _readActiveLayouts();
    }

    function _onActiveLayouts(dev) {
        const kb = dev?.keyboards?.find(k => k.main) || dev?.keyboards?.[0];
        const idx = kb?.active_layout_index ?? -1;

        activeIndex = idx >= 0 ? idx : -1;
        activeLabel = (idx >= 0 && idx < layoutsModel.count) ? layoutsModel.get(idx).label : "";

        _rebuildVisible();
    }

    function _parse(text) {
        try {
            return JSON.parse(text);
        } catch (e) {
            return null;
        }
    }

    function switchTo(idx) {
        switchProc.command = ["hyprctl", "switchxkblayout", "all", String(idx)];
        switchProc.running = true;
    }

    function _buildXmlMap(xml) {
        const map = {};

        const re = /<name>\s*([^<]+?)\s*<\/name>[\s\S]*?<description>\s*([^<]+?)\s*<\/description>/g;

        let m;
        while ((m = re.exec(xml)) !== null) {
            const code = (m[1] || "").trim();
            const desc = (m[2] || "").trim();
            if (!code || !desc)
                continue;
            map[code] = _short(desc);
        }

        if (Object.keys(map).length === 0)
            return;

        _xkbMap = map;

        if (layoutsModel.count > 0) {
            const tmp = [];
            for (let i = 0; i < layoutsModel.count; i++) {
                const it = layoutsModel.get(i);
                tmp.push({
                    layoutIndex: it.layoutIndex,
                    token: it.token,
                    label: _pretty(it.token)
                });
            }
            layoutsModel.clear();
            tmp.forEach(t => layoutsModel.append(t));
            _readActiveLayouts();
        }
    }

    function _short(desc) {
        const m = desc.match(/^(.*)\((.*)\)$/);
        if (!m)
            return desc;
        const lang = m[1].trim();
        const region = m[2].trim();
        const code = (region.split(/[,\s-]/)[0] || region).slice(0, 2).toUpperCase();
        // TRANSLATORS: %1 = language, %2 = layout code
        return Tr.trCtx("%1 (%2)", "keyboard layout language and code").arg(lang).arg(code);
    }

    function _setLayouts(raw) {
        const parts = raw.split(",").map(s => s.trim()).filter(Boolean);
        layoutsModel.clear();

        const seen = new Set();
        let idx = 0;

        for (const p of parts) {
            if (seen.has(p))
                continue;
            seen.add(p);
            layoutsModel.append({
                layoutIndex: idx,
                token: p,
                label: _pretty(p)
            });
            idx++;
        }
    }

    function _rebuildVisible() {
        visibleModel.clear();

        let arr = [];
        for (let i = 0; i < layoutsModel.count; i++)
            arr.push(layoutsModel.get(i));

        arr = arr.filter(i => i.layoutIndex !== activeIndex);
        arr.forEach(i => visibleModel.append(i));

        if (!GlobalConfig.utilities.toasts.kbLimit)
            return;

        if (layoutsModel.count > 4) {
            Toaster.toast(Tr.tr("Keyboard layout limit"), Tr.tr("XKB supports only 4 layouts at a time"), "warning");
        }
    }

    function _pretty(token) {
        const code = token.replace(/\(.*\)$/, "").trim();
        if (_xkbMap[code])
            // TRANSLATORS: %1 = layout code, %2 = layout name
            return Tr.trCtx("%1 - %2", "keyboard layout code and name").arg(code.toUpperCase()).arg(_xkbMap[code]);
        // TRANSLATORS: %1 = layout code, %2 = layout name
        return Tr.trCtx("%1 - %2", "keyboard layout code and name").arg(code.toUpperCase()).arg(code);
    }

    visible: false

    ListModel {
        id: visibleModel
    }

    ListModel {
        id: layoutsModel
    }

    Process {
        id: xkbXmlBase

        command: ["xmllint", "--xpath", "//layout/configItem[name and description]", "/usr/share/X11/xkb/rules/base.xml"]
        stdout: StdioCollector {
            onStreamFinished: model._buildXmlMap(text)
        }
        onExited: exitCode => {
            if (exitCode !== 0)
                xkbXmlEvdev.running = true;
        }
    }

    Process {
        id: xkbXmlEvdev

        command: ["xmllint", "--xpath", "//layout/configItem[name and description]", "/usr/share/X11/xkb/rules/evdev.xml"]
        stdout: StdioCollector {
            onStreamFinished: model._buildXmlMap(text)
        }
    }

    // Fallbacks for when HyprIpc is not there (see _ipc)
    Process {
        id: getKbLayoutOpt

        command: ["hyprctl", "-j", "getoption", "input:kb_layout"]
        stdout: StdioCollector {
            onStreamFinished: model._onKbLayoutOpt(model._parse(text))
        }
    }

    Process {
        id: fetchLayoutsFromDevices

        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: model._onLayoutsFromDevices(model._parse(text))
        }
    }

    Process {
        id: fetchActiveLayouts

        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: model._onActiveLayouts(model._parse(text))
        }
    }

    Process {
        id: switchProc

        onExited: model._readActiveLayouts()
    }
}
