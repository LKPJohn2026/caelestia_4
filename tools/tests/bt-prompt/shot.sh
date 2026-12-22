#!/usr/bin/env bash
# Manual Nexus screenshot in the existing isolated test compositor. Replace only
# the service in the copy so the real agent never registers or receives data.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp -R dots/.config/quickshell/ii "$tmp/ii"
cat >"$tmp/ii/services/BluetoothAgentService.qml" <<'QML'
pragma Singleton
import QtQuick
import Quickshell
Singleton {
    property Item pairingPage: null
    signal pairedHere(QtObject device)
    function leavePairingPage(device: QtObject): void {}
    function isPairing(device: QtObject): bool { return false; }
    readonly property var localDevice: null
    readonly property string token: "fixture"
    readonly property bool active: true
    readonly property bool startedHere: true
    readonly property bool inlinePrompt: true
    readonly property bool needsInput: false
    readonly property string deviceName: "Test headphones"
    readonly property var request: ({token: "fixture", method: "RequestAuthorization"})
    function safeName(name: string): string { return "Test device"; }
    function answer(key: string, accept: bool, input: string): bool { return false; }
}
QML
bash tools/tests/nexus-shot/run.sh -t "$tmp/ii" "$@" bluetooth bluetooth/pairing
