#!/usr/bin/env bash
# Receiving files over Bluetooth, the QML side, without the machine's obexd or a compositor. Three shells run at once:
#   service.qml  the real BluetoothReceiveService and BluetoothAgentService (their shared lock check) with stubs for
#                Caelestia4.Native, the device list, pgrep, notify-send and uwsm-app
#   native.qml   the same services with the installed Caelestia4.Native and a stand-in for obexd (obexd.cpp)
#   shell.qml    the real ReceivePrompt with a stub service and QtTest events, in an offscreen window instead of the
#                layer surface
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
ii=../../../dots/.config/quickshell/ii
qml_dir=${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}
mkdir -p "$tmp"/{service,native,ui}/{home,run} "$tmp"/{bin,mock/Caelestia4/Native,service/shell/{modules/common,services/ai}}
chmod 700 "$tmp"/{service,native,ui}/run

cp "$ii"/services/{BluetoothAgentService,BluetoothReceiveService,AppLauncher}.qml "$tmp/service/shell/services/"
cp "$ii/services/ai/safety.js" "$tmp/service/shell/services/ai/"
cp service.qml "$tmp/service/shell/shell.qml"
sed -i '/^import Quickshell.Bluetooth$/d' "$tmp"/service/shell/services/Bluetooth*.qml
cat > "$tmp/service/shell/GlobalStates.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton {
    property bool screenLocked: false
    property real hyprlockAt: 0
}
QML
cat > "$tmp/service/shell/modules/common/Config.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton {
    property bool ready: true
    property bool receive: false
    property bool pair: false
    readonly property var options: ({bluetooth: {answerPairingRequests: pair, receiveFiles: receive}})
}
QML
cat > "$tmp/mock/Caelestia4/Native/qmldir" <<'EOF2'
module Caelestia4.Native
singleton BluetoothAgent 1.0 BluetoothAgent.qml
singleton BluetoothReceiver 1.0 BluetoothReceiver.qml
singleton Bluetooth 1.0 Bluetooth.qml
EOF2
cat > "$tmp/mock/Caelestia4/Native/Bluetooth.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    readonly property QtObject devices: QtObject { property var values: [] }
}
QML
cp -R "$tmp/service/shell" "$tmp/native/"
cp native.qml "$tmp/native/shell/shell.qml"
cp "$tmp/mock/Caelestia4/Native/Bluetooth.qml" "$tmp/native/shell/services/"
cat > "$tmp/mock/Caelestia4/Native/BluetoothAgent.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property bool enabled: false
    property bool locked: true
    readonly property bool registered: enabled
    property var request: ({})
    signal pairFinished(string path, bool success)
    signal serviceRefused()
    signal pairingRefused()
    signal pairingPaused()
    function cancelPairing(path) {}
}
QML
cat > "$tmp/mock/Caelestia4/Native/BluetoothReceiver.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property bool enabled: false
    property bool locked: true
    property bool lost: false
    readonly property bool registered: enabled && !conflict && !lost
    property bool conflict: false
    property var request: ({})
    property var transfers: []
    property string folder: ""
    property var answers: []
    property var cancelled: []
    property var dismissed: []
    signal received(string id, string name, string path, string address)
    signal failed(string id, string name, string address, string reason)
    signal refused(string name, string address, string reason)
    signal sessionEnded(string session)
    signal rootUnsafe(string path)
    onLockedChanged: {
        if (locked && request.token) {
            const r = request;
            request = {};
            refused(r.name, r.address, "locked");
        }
    }
    function answer(token, accept) {
        if (!token || token !== request.token) return false;
        answers = [...answers, token + (accept ? "+" : "-")];
        request = {};
        return true;
    }
    function cancel(id) { cancelled = [...cancelled, id]; }
    function dismiss(id) { dismissed = [...dismissed, id]; }
}
QML
# Hyprlock "runs" while $HOME/hyprlock is there. With hyprlock-slow, the answer is a second old when it comes.
cat > "$tmp/bin/pgrep" <<'SH'
#!/bin/sh
[ -e "$HOME/hyprlock" ]
found=$?
if [ -e "$HOME/hyprlock-slow" ]; then sleep 1; fi
exit $found
SH
# One line per call, "|" between arguments. -p prints the id: a new one, or the one after -r. The action is "clicked"
# at once, or when $HOME/noclick goes.
cat > "$tmp/bin/notify-send" <<'SH'
#!/bin/sh
{ printf '%s|' "$@"; echo; } >> "$HOME/notices"
case " $* " in
*" -r "*) id=${*#*-r }; id=${id%% *} ;;
*" -p "*) id=$(grep -- '|-p|' "$HOME/notices" | grep -vc -- '|-r|') ;;
*) exit ;;
esac
sleep .3
echo "$id"
while [ -e "$HOME/noclick" ]; do sleep .1; done
echo show
SH
printf '#!/bin/sh\n{ printf "%%s|" "$@"; echo; } >> "$HOME/opened"\n' > "$tmp/bin/uwsm-app"
chmod +x "$tmp"/bin/*

cp -R "$ii" "$tmp/ui/shell"
# As in bt-prompt, omit compositor-only services from the temporary import tree.
find "$tmp/ui/shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml \
  ! -name RedrawWatch.qml -delete
cp -R ../network-spinner/stubs/. "$tmp/ui/shell/"
cp shell.qml "$tmp/ui/shell/"
sed -i '/WlrLayershell\./d' "$tmp/ui/shell/modules/caelestia/bluetooth/ReceivePrompt.qml"
cat > "$tmp/ui/shell/modules/caelestia/components/containers/StyledWindow.qml" <<'QML'
import QtQuick
import Quickshell
import qs.services
FloatingWindow {
    component Edges: QtObject {
        property var bottom
        property var left
    }
    property string name
    property int exclusiveZone
    readonly property Edges anchors: Edges {}
    readonly property Edges margins: Edges {}
    // A layer surface follows its implicit height
    onImplicitHeightChanged: contentItem.Window.window.height = implicitHeight
    Component.onCompleted: BluetoothReceiveService.windows = [...BluetoothReceiveService.windows, this]
}
QML
cat > "$tmp/ui/shell/modules/caelestia/adapters/Screens.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { readonly property var real: Quickshell.screens.slice(0, 1) }
QML
cat > "$tmp/ui/shell/services/BluetoothReceiveService.qml" <<'QML'
pragma Singleton
import QtQuick
import Quickshell
Singleton {
    property var windows: []
    property bool showing: false
    property var request: ({})
    property bool active: !!request.token
    property bool paired: false
    property string name: ""
    property var transfers: []
    property var answers: []
    property var cancelled: []
    readonly property string deviceName: active ? "<i>phone</i>" : ""
    readonly property string fileName: active ? name : ""

    function answer(token, accept) {
        answers = [...answers, token + (accept ? "+" : "-")];
        request = {};
        return true;
    }
    function cancel(id) { cancelled = [...cancelled, id]; }
}
QML
# Nothing else would notice that the window is never made
grep -q 'PanelLoader { component: CBluetooth.ReceivePrompt {} }' "$ii/panelFamilies/CaelestiaFamily.qml" ||
  { echo "FAIL: CaelestiaFamily.qml does not load ReceivePrompt"; exit 1; }

read -ra flags <<<"$(pkg-config --cflags --libs Qt6Core Qt6DBus)"

run() { # name, QML import path, a program to run beside it on its bus
  local status=0
  env -i PATH="$tmp/bin:$PATH" LANG=C.UTF-8 HOME="$tmp/$1/home" XDG_RUNTIME_DIR="$tmp/$1/run" \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$2" QS_DISABLE_CRASH_HANDLER=1 dbus-run-session --config-file=../bt-receive/bus.conf -- sh -ec '
      export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"
      timeout 120 "$2" & beside=$!
      timeout 120 qs -p "$1" --no-color
      wait "$beside"
    ' sh "$tmp/$1/shell" "${3:-true}" >"$tmp/$1/log" 2>&1 || status=$?
  if (( status != 0 )) || ! grep -q 'RECEIVE PASS' "$tmp/$1/log" ||
    grep -Eq 'RECEIVE FAIL|WARN.*(Receive|Transfer|BluetoothAgentService)|ERROR.*qml:' "$tmp/$1/log"; then
    grep -E 'RECEIVE FAIL|bt-receive:|Receive|Transfer|ERROR' "$tmp/$1/log" | tail -12 || true
    echo "FAIL: bt-receive-ui $1 (qs exit $status)"
    return 1
  fi
}
fail=0
run service "$tmp/mock:$qml_dir" & service=$!
{ g++ -std=c++20 -fPIC -Wall -Wextra obexd.cpp "${flags[@]}" -o "$tmp/bin/stub-obexd" &&
  run native "$qml_dir" stub-obexd; } & native=$!
run ui "$qml_dir" || fail=1
wait "$service" || fail=1
wait "$native" || fail=1

# What notify-send and the file manager got, exactly: no markup, no link, no "%2" filled in twice, the folder only
expect() {
  diff "$1" - || { echo "FAIL: bt-receive-ui $(basename "$1")"; fail=1; }
}
expect "$tmp/service/home/notices" <<'EOF2' || true
-a|caelestia4|-p|-A|show=Show in folder|--|File received|“&#60;b&#62;x&#60;/b&#62; %2 &#95;&#95;a&#95;&#95; my_photo&#91;1&#93;(www&#46;example.org)⏎⟨U+202E⟩gpj.exe” from &#60;i&#62;Phone&#60;/i&#62;.|
-e|-a|caelestia4|--|File refused|“big.iso” from Unknown device. Not enough free space.|
-e|-a|caelestia4|--|File not received|“cut.bin” from &#60;i&#62;Phone&#60;/i&#62;. The connection was lost.|
-a|caelestia4|-p|-A|show=Show in folder|--|File received|“late.txt” from &#60;i&#62;Phone&#60;/i&#62;. The device didn't give its size, so it may be incomplete.|
-e|-a|caelestia4|--|File refused|Nobody answered in time.|
-a|caelestia4|--|File not received|“whole.bin” from &#60;i&#62;Phone&#60;/i&#62;. Not enough free space. The file stays in /srv/&#95;&#95;a&#95;&#95;&#38;b.|
-a|caelestia4|-p|-A|show=Show in folder|--|File received|“secret.txt” from &#60;i&#62;Phone&#60;/i&#62;. The device didn't give its size, so it may be incomplete.|
-e|-a|caelestia4|--|File not received|“off.txt” from &#60;i&#62;Phone&#60;/i&#62;. The connection was lost.|
-a|caelestia4|--|Bluetooth files are refused|Other users can write to ~/.cache/obexd. Make it writable only by you to receive files.|
-a|caelestia4|-p|-A|show=Show in folder|--|File received|“one.txt” from &#60;i&#62;Phone&#60;/i&#62;.|
-a|caelestia4|-p|-r|4|-A|show=Show in folder|--|3 files received|From &#60;i&#62;Phone&#60;/i&#62;. Some came without a size and may be incomplete.|
-a|caelestia4|-p|-A|show=Show in folder|--|File received|“empty.txt” from &#60;i&#62;Phone&#60;/i&#62;.|
-a|caelestia4|-p|-r|5|-A|show=Show in folder|--|2 files received|From &#60;i&#62;Phone&#60;/i&#62;.|
EOF2
LC_ALL=C sort -o "$tmp/service/home/opened" "$tmp/service/home/opened" # two clicked together
expect "$tmp/service/home/opened" <<'EOF2'
--|xdg-open|/srv/a folder|
--|xdg-open|/srv/b3|
--|xdg-open|/srv/c2|
--|xdg-open|/srv|
--|xdg-open|/srv|
EOF2
expect "$tmp/native/home/notices" <<'EOF2'
-a|caelestia4|-p|-A|show=Show in folder|--|File received|“holiday photo.jpg” from Phone.|
-a|caelestia4|-p|-r|1|-A|show=Show in folder|--|2 files received|From Phone. Some came without a size and may be incomplete.|
EOF2
expect "$tmp/native/home/opened" <<EOF2
--|xdg-open|$tmp/native/home/Downloads|
--|xdg-open|$tmp/native/home/Downloads|
EOF2
(cd "$tmp/native/home" && { stat -c '%a %s %n' Downloads/*; ls -A .cache/obexd; }) > "$tmp/files" || true
expect "$tmp/files" <<'EOF2'
600 300000 Downloads/holiday photo.jpg
600 5 Downloads/notes.txt
EOF2
(( fail == 0 )) || exit 1
echo "SMOKE OK"
