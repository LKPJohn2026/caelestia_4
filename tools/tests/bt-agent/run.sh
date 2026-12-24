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
run() {
    mkdir -m 700 "$tmp/$1"
    env -i PATH="$PATH" HOME="$tmp/$1" XDG_RUNTIME_DIR="$tmp/$1" dbus-run-session -- \
        sh -ec 'export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"; exec timeout 75 "$1" "$2"' sh "$tmp/test" "$1"
}
# Side by side: the 27 s of a slow pairing and the 20 s of a real deadline (test.cpp) need not wait for each other
run slow-pair & slow=$!
fail=0
run rest || fail=1
wait "$slow" || fail=1
(( fail == 0 )) || { echo "FAIL: bt-agent"; exit 1; }
echo "SMOKE OK"
