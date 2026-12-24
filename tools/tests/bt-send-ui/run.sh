#!/usr/bin/env bash
# Run the actual IPC handler and sender UI, with no real radio, portal or obexd.
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
shell=$tmp/config/quickshell/ii
mock=$tmp/imports/Test/Native
mkdir -p "$tmp"/{home,run,bin} "$mock" "$shell"
chmod 700 "$tmp/run"
cp -R ../../../dots/.config/quickshell/ii/. "$shell/"
find "$shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml \
    ! -name RedrawWatch.qml ! -name BluetoothSendService.qml -delete
cp -R ../network-spinner/stubs/. "$shell/"
cp shell.qml "$shell/"
sed -i 's/^import Caelestia4.Native$/import Test.Native/' "$shell/services/BluetoothSendService.qml"
cat > "$shell/GlobalStates.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { property bool screenLocked: false }
QML
cat > "$mock/qmldir" <<'QML'
module Test.Native
singleton BluetoothSender 1.0 BluetoothSender.qml
singleton BluetoothSendDevices 1.0 BluetoothSendDevices.qml
QML
cat > "$mock/BluetoothSender.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property int calls: 0
    property var transfers: []
    property var sent: []
    function invalidCount(paths) { return paths.filter(path => path === "/photo-30").length; }
    function send(source, address, paths) {
        if (source !== "local" || address !== "remote") return false;
        ++calls;
        sent = paths;
        transfers = [
            {id:"one", name:"<file>", status:"active", size:100, transferred:10, error:""},
            {id:"two", name:"queued", status:"queued", size:100, transferred:0, error:""}
        ];
        return true;
    }
    function cancel(id) {
        if (id === "one") transfers = [Object.assign({}, transfers[0], {status:"cancelled"}), transfers[1]];
    }
    function finish(status) {
        transfers = [transfers[0], Object.assign({}, transfers[1], {status, error: status === "error" ? "refused" : ""})];
    }
    function dismiss(id) { transfers = transfers.filter(r => r.id !== id); }
}
QML
cat > "$mock/BluetoothSendDevices.qml" <<'QML'
pragma Singleton
import QtQuick
QtObject {
    property string prefix: "Phone "
    property bool powered: true
    property bool available: true
    property bool opp: true
    property bool paired: false
    property string address: "remote"
    property int lookups: 0
    property var devices: ({})
    signal refreshed()
    signal chosen(list<string> paths, string error)
    function refresh() {
        ++lookups;
        const list = {};
        if (powered && opp) {
            for (let i = 0; i < 10; ++i)
                list["/phone" + i] = {name:prefix + i, address, source:"local", paired:paired};
        }
        devices = list;
        refreshed();
    }
    function chooseFiles(title) {
        const files = [];
        for (let i = 0; i < 31; ++i) files.push("/photo-" + i);
        chosen(files, "");
    }
}
QML
cat > "$tmp/bin/notify-send" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$HOME/notices"
SH
chmod +x "$tmp/bin/notify-send"
env -i PATH="$tmp/bin:$PATH" HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/config" XDG_RUNTIME_DIR="$tmp/run" LANG=C.UTF-8 \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$tmp/imports:${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
    QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- bash -ec '
        export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"
        timeout 60 qs -c ii --no-color >"$1" 2>&1 &
        pid=$!
        for ((i=0;i<400;i++)); do
            grep -q "SEND READY" "$1" && break
            sleep .05
        done
        grep -q "SEND READY" "$1"
        if ! result=$(timeout 20 qs -c ii ipc call bluetoothSend choose "$2") || [[ $result != ok ]]; then
            printf "Unexpected bluetoothSend IPC reply: %s\n" "$result" >&2
            exit 1
        fi
        wait "$pid"
    ' sh "$tmp/log" '{"paths":["/tmp/-first %20","/tmp/a\n\u0027b"]}' || status=$?
if [[ ${status:-0} != 0 ]] || ! grep -q 'SEND PASS' "$tmp/log" || grep -Eq 'WARN.*(BluetoothSendService|SendPrompt|TransferRow)|ERROR.*qml:' "$tmp/log"; then
    grep -E 'SEND FAIL|BluetoothSendService|SendPrompt|TransferRow|ERROR.*qml:' "$tmp/log" | tail -12 || true
    exit 1
fi
for note in "Bluetooth transfer complete." "The other device refused the file."; do
    grep -Fq -- "-a caelestia4 Bluetooth $note" "$tmp/home/notices" || { echo "Missing send notice: $note"; exit 1; }
done
if [[ $(wc -l < "$tmp/home/notices") != 2 ]] || grep -Eq -- '(^| )-e( |$)|Bluetooth transfer cancelled' "$tmp/home/notices"; then
    echo "Unexpected notice count, ephemeral flag or cancellation"
    exit 1
fi
echo "SMOKE OK"
