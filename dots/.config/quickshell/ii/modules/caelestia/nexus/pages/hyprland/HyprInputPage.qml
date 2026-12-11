import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.nexus.common

// caelestia4: sub-page of HyprlandPage (route hyprland/input): keyboard, mouse, touchpad and cursor options. Rows take
// title, range and default from registry/RegHyprland.qml and save to the shell overrides file (HyprlandConfig).
// Sections: Keyboard, Mouse, Cursor, Touchpad (only a note when there is none), then Advanced (rarely changed keyboard
// and cursor options)
PageBase {
    id: root

    // caelestia4: whether a touchpad is connected (read-only `hyprctl devices -j`: Hyprland lists touchpads with the
    // mice). Unknown (the command failed) counts as yes, so the rows only hide when we know there is none
    property bool hasTouchpad: true
    // caelestia4: a search result or link to a touchpad row shows the rows even with no touchpad (latched, since
    // landing clears focusKey)
    property bool _touchpadAsked
    readonly property bool showTouchpad: hasTouchpad || _touchpadAsked
    readonly property var touchpadIds: ["h:input:touchpad:tap_to_click", "h:input:touchpad:clickfinger_behavior", "h:input:touchpad:disable_while_typing", "h:input:touchpad:natural_scroll", "h:input:touchpad:scroll_factor", "h:gestures:workspace_swipe_invert", "h:gestures:workspace_swipe_create_new"]

    readonly property Connections focusWatch: Connections {
        target: root.nState
        function onFocusKeyChanged(): void {
            root._checkTouchpadAsked();
        }
    }

    function _checkTouchpadAsked(): void {
        if (root.touchpadIds.includes(root.nState?.focusKey ?? ""))
            root._touchpadAsked = true;
    }

    // caelestia4: Caelestia4.Native's HyprIpc (reads Hyprland's socket, no hyprctl fork), made at run time so a missing
    // module cannot stop this page (and Nexus' page registry) loading; null when it is not there
    property var _hyprIpcHolder: null
    property bool _hyprIpcTried: false

    // caelestia4: HyprIpc when it is installed and Hyprland's socket is there, else null (then the hyprctl Process)
    function _ipc(): var {
        if (!_hyprIpcTried) {
            _hyprIpcTried = true;
            try {
                _hyprIpcHolder = Qt.createQmlObject("import QtQml\nimport Caelestia4.Native\nQtObject { readonly property QtObject ipc: HyprIpc }", root, "HyprIpcGuard");
            } catch (e) {
                _hyprIpcHolder = null;
            }
        }
        const ipc = _hyprIpcHolder?.ipc ?? null;
        return ipc && ipc.available ? ipc : null;
    }

    function scanTouchpad(): void {
        const ipc = _ipc();
        if (!ipc) {
            if (!touchpadScan.running)
                touchpadScan.running = true;
            return;
        }
        ipc.requestJson("devices", (ok, data) => root && root._setTouchpad(ok ? data : null));
    }

    // devices: the parsed `devices` reply, or null when it could not be read (counts as a touchpad)
    function _setTouchpad(devices: var): void {
        try {
            const mice = devices.mice ?? [];
            root.hasTouchpad = mice.some(m => /touchpad|trackpad|synaptics|glidepoint/i.test(m.name ?? ""));
        } catch (e) {
            root.hasTouchpad = true;
        }
    }

    Component.onCompleted: {
        _checkTouchpadAsked();
        scanTouchpad();
    }
    // A touchpad plugged in later: look again each time the page is opened
    onIsCurrentChanged: if (isCurrent)
        scanTouchpad()

    // As a property: PageBase's default property takes the page's one content item. Fallback for when HyprIpc is not
    // there (see _ipc)
    readonly property Process touchpadScan: Process {
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let devices = null;
                try {
                    devices = JSON.parse(text);
                } catch (e) {}
                root._setTouchpad(devices);
            }
        }
    }

    title: Tr.tr("Keyboard, mouse & touchpad")
    isSubPage: true

    RowGroup {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        SectionHeader {
            text: Tr.tr("Keyboard")
        }

        TextFieldRow {
            setting: "h:input:kb_layout"
            placeholderText: "us"
        }

        StepperRow {
            setting: "h:input:repeat_delay"
        }

        StepperRow {
            setting: "h:input:repeat_rate"
        }

        ToggleRow {
            setting: "h:input:numlock_by_default"
        }

        SectionHeader {
            text: Tr.tr("Mouse")
        }

        StepperRow {
            setting: "h:input:sensitivity"
        }

        SelectRow {
            setting: "h:input:accel_profile"
        }

        StepperRow {
            setting: "h:input:scroll_factor"
        }

        ToggleRow {
            setting: "h:input:natural_scroll"
        }

        SelectRow {
            setting: "h:input:follow_mouse"
        }

        ToggleRow {
            setting: "h:input:left_handed"
        }

        SectionHeader {
            text: Tr.tr("Cursor")
        }

        StepperRow {
            setting: "h:cursor:inactive_timeout"
        }

        ToggleRow {
            setting: "h:cursor:hide_on_key_press"
        }

        SectionHeader {
            text: Tr.tr("Touchpad")
        }

        // caelestia4: with no touchpad the section is only this note (the rows come back when one is connected)
        InfoRow {
            visible: !root.showTouchpad
            icon: "info"
            label: Tr.tr("No touchpad found")
            subtext: Tr.tr("Touchpad settings show here once a touchpad is connected")
        }

        ToggleRow {
            visible: root.showTouchpad
            setting: "h:input:touchpad:tap_to_click"
        }

        ToggleRow {
            visible: root.showTouchpad
            setting: "h:input:touchpad:clickfinger_behavior"
        }

        ToggleRow {
            visible: root.showTouchpad
            setting: "h:input:touchpad:disable_while_typing"
        }

        ToggleRow {
            visible: root.showTouchpad
            setting: "h:input:touchpad:natural_scroll"
        }

        StepperRow {
            visible: root.showTouchpad
            setting: "h:input:touchpad:scroll_factor"
        }

        ToggleRow {
            visible: root.showTouchpad
            setting: "h:gestures:workspace_swipe_invert"
        }

        ToggleRow {
            visible: root.showTouchpad
            setting: "h:gestures:workspace_swipe_create_new"
        }

        AdvancedSection {
            TextFieldRow {
                setting: "h:input:kb_variant"
            }

            TextFieldRow {
                setting: "h:input:kb_options"
            }

            // Risky: a broken cursor can leave you without a pointer, so a change reverts after 10 s unless kept
            SelectRow {
                id: hwCursor

                setting: "h:cursor:no_hardware_cursors"
            }

            KeepRevert {
                link: hwCursor.link
            }
        }
    }
}
