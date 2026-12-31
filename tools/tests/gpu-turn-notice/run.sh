#!/usr/bin/env bash
# caelestia4: the notice of a game that waits for the graphics card (scripts/caelestia4/gpu-turn.py) stays on the screen
# with its buttons for as long as the game waits. The real script asks for the notice, and the shell's real notification
# server, list and popup timer (adapters/Notifs.qml, NotifData.qml) show it, in Quickshell without a desktop. notify-send
# is a stand-in that hands on what it is asked with gdbus, over a private D-Bus; who has the card is made up. The usual
# time of a popup is half a second here, and shell.qml looks after two.
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/gpu-turn-notice/run.sh        Exit: 0 passed, 1 failed
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
ii=$(realpath ../../../dots/.config/quickshell/ii)
src=$ii/modules
dst=$tmp/shell/modules
mkdir -p "$dst"/{caelestia/{adapters,components/misc,utils},common} "$tmp"/{bin,run/caelestia4/gpu-turn,state/caelestia} \
  "$tmp/home/.config/illogical-impulse"
chmod 700 "$tmp/run"
echo '{"caelestia": {"games": {"oneHeavyApp": true}}}' >"$tmp/home/.config/illogical-impulse/config.json"
cp shell.qml "$tmp/shell/"
cp "$src"/caelestia/adapters/{NotifData,Notifs}.qml "$dst/caelestia/adapters/"
# Stand-ins for what needs a compositor, as in notif-repeat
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
cat >"$tmp/bin/notify-send" <<'PY'
#!/usr/bin/python3 -I
import json, signal, subprocess, sys
args, actions, hints, time = sys.argv[1:], [], [], "-1"
while args[0] != "--":
    option, value, args = args[0], args[1], args[2:]
    if option == "-t":
        time = value
    elif option == "-A":
        actions += value.split("=", 1)
    elif option == "-h":
        kind, name, value = value.split(":", 2)
        assert kind == "boolean"
        hints.append(f"'{name}': <{value}>")
subprocess.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications",
                "--method", "org.freedesktop.Notifications.Notify", "--", "Shell", "0", "", args[1], args[2], json.dumps(actions),
                "{" + ", ".join(hints) + "}", time], stdout=subprocess.DEVNULL, check=True)
signal.pause()
PY
chmod +x "$tmp/bin/notify-send"
# Another program has the card until the test ends
cat >"$tmp/holder.py" <<'PY'
import fcntl, json, os, signal, sys
folder = sys.argv[1]
lock = open(f"{folder}/turn.lock", "w")
fcntl.flock(lock, fcntl.LOCK_EX)
start = int(open("/proc/self/stat").read().rpartition(")")[2].split()[19])
with open(f"{folder}/new", "w") as f:
    json.dump({"v": 1, "pid": os.getpid(), "start": start, "name": "Trainer", "kind": "ai", "by": "watch", "server": None, "since": 1}, f)
os.rename(f"{folder}/new", f"{folder}/holder.json")
signal.pause()
PY
status=0
# shellcheck disable=SC2016
env -i PATH="$tmp/bin:$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" XDG_STATE_HOME="$tmp/state" \
  QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
  QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- bash -c '
    export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"
    timeout 60 qs -p "$1/shell" --no-color >"$1/log" 2>&1 &
    qs=$!
    python3 -I "$1/holder.py" "$XDG_RUNTIME_DIR/caelestia4/gpu-turn" &
    holder=$!
    for ((i = 0; i < 600; i++)); do
      ! grep -q READY "$1/log" || [[ ! -e $XDG_RUNTIME_DIR/caelestia4/gpu-turn/holder.json ]] || break
      sleep .05
    done
    # One that asks to stay in the usual way, to see that the time here is as short as it should be
    notify-send -t 0 -- usual text &
    usual=$!
    python3 -I "$2/scripts/caelestia4/gpu-turn.py" run --kind game --name Game -- touch "$1/started" &
    game=$!
    wait "$qs"; status=$?
    kill "$game" "$usual" "$holder"
    wait "$game"
    exit "$status"' sh "$tmp" "$ii" >"$tmp/out" 2>&1 || status=$?
grep -E "PASS |FAIL " "$tmp/log" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /' || true
if ! grep -q "NOTICE DONE 0" "$tmp/log" || [[ -e $tmp/started ]] || grep -E "WARN.*(Notifs|NotifData)|ERROR|TypeError" "$tmp/log"; then
  echo "FAIL: gpu-turn-notice (exit $status), the end of its logs:"
  tail -n 20 "$tmp/log" "$tmp/out" | sed "s#$tmp#TMP#g"
  exit 1
fi
echo "SMOKE OK"
