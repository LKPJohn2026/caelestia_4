#!/usr/bin/env bash
# Compile the exact agent source without loading the desktop or using the real system bus.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
src=../../../native/caelestia4/src/Caelestia4/Native
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_RUNTIME_DIR="$tmp"
read -ra flags <<<"$(pkg-config --cflags Qt6Core Qt6DBus Qt6Qml)"
read -ra libs <<<"$(pkg-config --libs Qt6Core Qt6DBus Qt6Qml)"
"$(pkg-config --variable=libexecdir Qt6Core)/moc" "${flags[@]}" "$src/bluetoothagent.hpp" -o "$tmp/moc.cpp"
g++ -std=c++20 -fPIC -I"$src" -I"$tmp" "${flags[@]}" test.cpp "$src/bluetoothagent.cpp" "$tmp/moc.cpp" \
    "${libs[@]}" -o "$tmp/test"
# Drop inherited bus addresses. Only the new daemon's address goes to Qt.
env -i PATH="$PATH" HOME="$tmp" XDG_RUNTIME_DIR="$tmp" dbus-run-session -- \
    sh -ec 'export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"; exec timeout 75 "$1"' sh "$tmp/test"
echo "SMOKE OK"
