#!/usr/bin/env bash
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
ii=../../../dots/.config/quickshell/ii
mkdir -p "$tmp"/{home,run,bin,shell/{modules/common,services/ai}}
chmod 700 "$tmp/run"
cp "$ii/services/BluetoothAgentService.qml" "$tmp/shell/services/"
cp "$ii/services/ai/safety.js" "$tmp/shell/services/ai/"
cp shell.qml "$tmp/shell/"
cat > "$tmp/shell/GlobalStates.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton {
    property bool screenLocked: false
    property real hyprlockAt: 0
}
QML
cat > "$tmp/shell/modules/common/Config.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton {
    property bool ready: true
    property bool optIn: false
    readonly property var options: ({bluetooth: {answerPairingRequests: optIn}})
}
QML
# First no match, then a shell launch, one sighting, a probe error and
# finally a clean exit. A failed probe must never unlock the agent.
cat > "$tmp/bin/pgrep" <<'SH'
#!/bin/sh
count=0
if [ -f "$HOME/count" ]; then read -r count < "$HOME/count"; fi
echo "$((count+1))" > "$HOME/count"
case "$count" in
    2) exit 0 ;;
    3) exit 2 ;;
    *) exit 1 ;;
esac
SH
chmod +x "$tmp/bin/pgrep"
run_service() {
    local status=0
    env -i PATH="$tmp/bin:$PATH" HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" LANG=C.UTF-8 \
        QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$1:${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
        QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- sh -ec '
            export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"
            exec timeout 12 qs -p "$1" --no-color
        ' sh "$tmp/shell" >"$tmp/log" 2>&1 || status=$?
    if [[ ${status:-0} != 0 ]] || ! grep -q 'SERVICE PASS' "$tmp/log" || grep -Eq 'WARN.*BluetoothAgentService|ERROR.*qml:|SERVICE FAIL' "$tmp/log"; then
        grep -E 'SERVICE FAIL|BluetoothAgentService|ERROR.*qml:' "$tmp/log" | tail -12 || true
        exit 1
    fi
}
run_service "$tmp"
printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/pgrep"

# Run the production service again with deterministic device and Agent1 events.
mkdir -p "$tmp/mock/Caelestia4/Native"
cat > "$tmp/mock/Caelestia4/Native/qmldir" <<'EOF2'
module Caelestia4.Native
singleton BluetoothAgent 1.0 BluetoothAgent.qml
singleton Bluetooth 1.0 Bluetooth.qml
EOF2
cat > "$tmp/mock/Caelestia4/Native/Bluetooth.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    readonly property QtObject devices: QtObject { property var values: [] }
}
QML
# Supply the fake device model and accelerate only the attempt deadline.
sed -i '/^import Quickshell.Bluetooth$/d; s/interval: 120000/interval: 1800/; s/interval: 25000/interval: 400/' "$tmp/shell/services/BluetoothAgentService.qml"
cat > "$tmp/mock/Caelestia4/Native/BluetoothAgent.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property bool enabled: false
    property bool locked: true
    readonly property bool registered: enabled
    property var request: ({})
    property string marked: ""
    property string pending: ""
    property int cancels: 0
    property bool blocked: false
    signal pairFinished(string path, bool success)
    signal serviceRefused()
    function paused() { return blocked; }
    function pairDevice(path) {
        if (pending) return false;
        pending = path;
        return true;
    }
    function cancelPairing(path) {
        if (path && pending === path) {
            pending = "";
            ++cancels;
        }
    }
    function finish(success) {
        const path = pending;
        pending = "";
        pairFinished(path, success);
    }
    signal pairingRefused()
    signal pairingPaused()
    function markLocal(key) { marked = key; }
    function cancelLocal(key) {
        if (key && key === marked && key === request.token) request = {};
    }
    function answer(key, accept, input) {
        const service = request.method === "AuthorizeService";
        request = {};
        if (!accept) {
            if (service) serviceRefused();
            else pairingRefused();
        }
        return true;
    }
}
QML
cp local.qml "$tmp/shell/shell.qml"
cat > "$tmp/bin/notify-send" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/notices"
SH
chmod +x "$tmp/bin/notify-send"
run_service "$tmp/mock"
for notice in 'pairing failed' 'pairing refused' 'pairing paused' 'service request refused'; do
    grep -q -- "^-e .*$notice" "$tmp/home/notices"
done
echo "SMOKE OK"
