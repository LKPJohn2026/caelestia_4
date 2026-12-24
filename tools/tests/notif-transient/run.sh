#!/usr/bin/env bash
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
src=../../../dots/.config/quickshell/ii/modules
dst=$tmp/shell/modules
mkdir -p "$dst"/{caelestia/{adapters,components/misc,utils},end4pc/services} "$tmp"/{home,run,state/caelestia}
chmod 700 "$tmp/run"
cp shell.qml "$tmp/shell/"
cp "$src"/caelestia/adapters/{NotifData,Notifs}.qml "$dst/caelestia/adapters/"
cp "$src"/end4pc/services/End4PcNotifications.qml "$dst/end4pc/services/"
# Stub compositor features only. Use the actual notification server, timer and history.
sed -i "s/PanelWindow {/FloatingWindow {/" "$dst/caelestia/adapters/NotifData.qml"
# A small cap exercises normal trimming of unseen transient notices.
sed -i 's/historyLimit: 200/historyLimit: 9/' "$dst/caelestia/adapters/Notifs.qml"
cat > "$dst/caelestia/components/misc/CustomShortcut.qml" <<'QML'
import QtQuick
QtObject {
    property string name
    property string description
    signal pressed()
}
QML
cat > "$dst/caelestia/adapters/ShellState.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property bool opened
    function anySidebarOpen() { return opened; }
}
QML
cat > "$dst/caelestia/adapters/Hypr.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property var monitors: ({values: []})
    property var focusedMonitor: null
    property var focusedSpecialWorkspace: null
}
QML
mkdir -p "$dst/common"
cat > "$dst/common/Config.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property QtObject options: QtObject {
        property QtObject notifications: QtObject { property bool urgentInDnd: true }
    }
}
QML
cat > "$dst/caelestia/utils/Paths.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { readonly property string state: Quickshell.env("XDG_STATE_HOME") + "/caelestia" }
QML
env -i PATH="$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" XDG_STATE_HOME="$tmp/state" \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
    QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- bash -ec '
        export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"
        timeout 60 qs -p "$1" --no-color > "$2" 2>&1 &
        pid=$!
        for ((i=0;i<400;i++)); do
            grep -q READY "$2" && break
            sleep .05
        done
        send() {
            gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
                --method org.freedesktop.Notifications.Notify demo "$1" "" "$2" "" "[]" "$3" "$4" >/dev/null
        }
        send 0 oldest "{\"transient\": <1>}" 400
        send 0 convert "{}" 10000
        send 0 temporary "{\"transient\": <true>}" 10000
        send 0 buried "{\"transient\": <1>}" 400
        send 0 normal "{}" 10000
        send 0 transient "{\"transient\": <true>}" 10000
        send 0 battery "{\"transient\": <1>}" 300
        for ((i=0;i<400;i++)); do
            grep -q REPLACE "$2" && break
            sleep .05
        done
        cp "$XDG_STATE_HOME/caelestia/notifs.json" "$XDG_STATE_HOME/initial"
        send 0 sidebar "{\"transient\": <1>}" 10000
        send 2 converted "{\"transient\": <true>}" 10000
        send 3 saved "{}" 10000
        # Do not disturb: an urgent one pops up, unless notifications.urgentInDnd is off; never over fullscreen apps
        for mode in DND URGENT URGENTOFF FULLSCREEN; do
            for ((i=0;i<400;i++)); do
                grep -q "$mode" "$2" && break
                sleep .05
            done
            if [[ $mode != URGENT* ]]; then send 0 "${mode,,}" "{\"transient\": <1>}" 300; fi
            # (it stays up until shell.qml has looked and closes it, however long the next send takes)
            if [[ $mode != DND ]]; then send 0 "${mode,,}-urgent" "{\"urgency\": <byte 2>}" 10000; fi
            send 0 "${mode,,}-end" "{}" 300
        done
        wait "$pid"
    ' sh "$tmp/shell" "$tmp/log" || { cat "$tmp/log"; exit 1; }
if ! grep -q "TRANSIENT DONE 0" "$tmp/log" || grep -Eq "WARN.*(Notifs|NotifData)|ERROR" "$tmp/log"; then
    cat "$tmp/log"
    exit 1
fi
python3 - "$tmp/state" <<'PY2'
import json
import sys
from pathlib import Path
state = Path(sys.argv[1])
for name, expected in [("initial", ["buried", "convert", "normal", "oldest", "temporary", "transient"]), ("caelestia/notifs.json", ["buried", "dnd", "dnd-end", "fullscreen", "fullscreen-end", "normal", "saved", "sidebar"])]:
    found = sorted(n["summary"] for n in json.loads((state / name).read_text()))
    assert found == expected, (name, found)
PY2
echo "SMOKE OK"
