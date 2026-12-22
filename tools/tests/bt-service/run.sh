#!/usr/bin/env bash
set -euo pipefail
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
printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/pgrep"
chmod +x "$tmp/bin/pgrep"
env -i PATH="$tmp/bin:$PATH" HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" LANG=C.UTF-8 \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
    QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- sh -ec '
        export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"
        exec timeout 12 qs -p "$1" --no-color
    ' sh "$tmp/shell" >"$tmp/log" 2>&1 || status=$?
if [[ ${status:-0} != 0 ]] || ! grep -q 'SERVICE PASS' "$tmp/log" || grep -Eq 'WARN.*BluetoothAgentService|ERROR.*qml:' "$tmp/log"; then
    grep -E 'SERVICE FAIL|BluetoothAgentService|ERROR.*qml:' "$tmp/log" | tail -12 || true
    exit 1
fi
echo "SMOKE OK"
