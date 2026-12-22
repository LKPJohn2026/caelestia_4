#!/usr/bin/env bash
# Test the production card with a fake service and QtTest events confined to an offscreen window.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp"/{home,run}
chmod 700 "$tmp/run"
cp -R ../../../dots/.config/quickshell/ii "$tmp/shell"
# As in network-spinner, omit compositor-only services from the temporary import tree.
find "$tmp/shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml \
  ! -name RedrawWatch.qml -delete
cp -R ../network-spinner/stubs/. "$tmp/shell/"
cp shell.qml "$tmp/shell/"
status=0
env -i PATH="$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
    QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- sh -ec '
        export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"
        exec timeout 30 qs -p "$1" --no-color
    ' sh "$tmp/shell" >"$tmp/log" 2>&1 || status=$?
# Never forward raw request payloads or user input to the test log.
if (( status != 0 )) || ! grep -q 'CARD PASS' "$tmp/log" || grep -Eq 'WARN.*PairingRequestCard.qml|CARD FAIL|ERROR.*qml:' "$tmp/log"; then
    grep -oE 'CARD FAIL [0-9]+|[[:alnum:]]+\.qml:[0-9]+' "$tmp/log" | tail -12 || true
    echo "FAIL: bt-prompt (qs exit $status)"
    exit 1
fi
echo "SMOKE OK"
