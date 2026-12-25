#!/usr/bin/env bash
# caelestia4: the same notification again counts up on its card (adapters/Notifs.qml repeatOf, NotifData.qml adopt), with
# the real notification server, list, history file and timers in Quickshell without a desktop. shell.qml sends with
# gdbus over a private D-Bus and goes on when the answer, the signal or the saved file it needs is there, so nothing
# here waits for a time or compares the clock.
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/notif-repeat/run.sh        Exit: 0 passed, 1 failed
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
src=../../../dots/.config/quickshell/ii/modules
dst=$tmp/shell/modules
mkdir -p "$dst"/{caelestia/{adapters,components/misc,utils},common} "$tmp"/{home,run,state/caelestia}
chmod 700 "$tmp/run"
cp shell.qml "$tmp/shell/"
cp "$src"/caelestia/adapters/{NotifData,Notifs}.qml "$dst/caelestia/adapters/"
# Stand-ins for what needs a compositor, as in notif-transient
sed -i "s/PanelWindow {/FloatingWindow {/" "$dst/caelestia/adapters/NotifData.qml"
cat >"$dst/caelestia/components/misc/CustomShortcut.qml" <<'QML'
import QtQuick
QtObject {
    property string name
    property string description
    signal pressed()
}
QML
cat >"$dst/caelestia/adapters/ShellState.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    function anySidebarOpen() { return false; }
}
QML
cat >"$dst/caelestia/adapters/Hypr.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property var monitors: ({values: []})
    property var focusedMonitor: null
    property var focusedSpecialWorkspace: null
}
QML
cat >"$dst/common/Config.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property QtObject options: QtObject {
        property QtObject notifications: QtObject {
            property bool urgentInDnd: true
            property bool mergeRepeated: true
        }
    }
}
QML
cat >"$dst/caelestia/utils/Paths.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton {
    readonly property string state: Quickshell.env("XDG_STATE_HOME") + "/caelestia"
    readonly property string notifimagecache: state + "/images"
}
QML
# A saved history: one of before the count was kept, one with it, one with a hint. shell.qml sets their times
cat >"$tmp/state/caelestia/notifs.json" <<'JSON'
[{"time": "2026-12-25T10:00:00.000Z", "id": "901", "summary": "old file", "body": "b", "appIcon": "", "appName": "demo",
  "image": "", "expireTimeout": 100000, "urgency": 1, "resident": false, "hasActionIcons": false, "actions": []},
 {"time": "2026-12-25T09:00:00.000Z", "id": "902", "summary": "counted", "body": "b", "appIcon": "", "appName": "demo",
  "image": "", "expireTimeout": 100000, "urgency": 1, "resident": false, "hasActionIcons": false, "actions": [], "repeats": 4},
 {"time": "2026-12-25T08:00:00.000Z", "id": "903", "summary": "drawn plain", "body": "/a_b_c", "appIcon": "", "appName": "demo",
  "image": "", "expireTimeout": 100000, "urgency": 1, "resident": false, "hasActionIcons": false, "actions": [], "repeats": 1,
  "hints": {"x-caelestia4-plain": true}}]
JSON
status=0
# shellcheck disable=SC2016
env -i PATH="$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" XDG_STATE_HOME="$tmp/state" \
  QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
  QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- bash -c '
    export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"
    exec timeout 100 qs -p "$1" --no-color' sh "$tmp/shell" >"$tmp/log" 2>&1 || status=$?
grep -E "PASS |FAIL " "$tmp/log" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /' || true
if ! grep -q "REPEAT DONE 0" "$tmp/log" || grep -E "WARN.*(Notifs|NotifData)|ERROR|TypeError" "$tmp/log"; then
  echo "FAIL: notif-repeat (qs exit $status), the end of its log:"
  tail -20 "$tmp/log" | sed "s#$tmp#TMP#g"
  exit 1
fi
echo "SMOKE OK"
