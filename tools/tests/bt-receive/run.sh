#!/usr/bin/env bash
# Compile the exact receiver source and run it against a stub obexd on a private bus.
# CXXFLAGS adds compiler flags, for example "-g -fsanitize=address,undefined".
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
src=../../../native/caelestia4/src/Caelestia4/Native
tmp=$(mktemp -d)
# Another filesystem than the temporary folder's, where there is one
other=$(mktemp -d -p /dev/shm 2>/dev/null || mktemp -d)
trap 'chmod -R u+rwx -- "$tmp" "$other"; rm -rf -- "$tmp" "$other"' EXIT
export HOME="$tmp" XDG_RUNTIME_DIR="$tmp"
read -ra flags <<<"$(pkg-config --cflags Qt6Core Qt6DBus Qt6Qml Qt6Concurrent)"
read -ra libs <<<"$(pkg-config --libs Qt6Core Qt6DBus Qt6Qml Qt6Concurrent)"
read -ra extra <<<"${CXXFLAGS:-}"
"$(pkg-config --variable=libexecdir Qt6Core)/moc" "${flags[@]}" "$src/bluetoothreceiver.hpp" -o "$tmp/moc.cpp"
pids=()
for unit in "$src/bluetoothreceiver.cpp" "$tmp/moc.cpp" test.cpp; do
    g++ -std=c++20 -fPIC -Wall -Wextra "${extra[@]}" -I"$src" -I"$tmp" "${flags[@]}" -c "$unit" \
        -o "$tmp/$(basename "$unit").o" &
    pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done
g++ "${extra[@]}" -Wl,--wrap=renameat2,--wrap=fsync "$tmp"/*.o "${libs[@]}" -o "$tmp/test"

# The usual session configuration would start the machine's own obexd when the receiver asks for it.
# This bus knows only a service that leaves a mark.
mkdir "$tmp/services"
printf '[D-BUS Service]\nName=org.bluez.obex\nExec=%s %s\n' "$(command -v touch)" "$tmp/activated" \
    >"$tmp/services/org.bluez.obex.service"
sed "s|</type>|&<servicedir>$tmp/services</servicedir>|" bus.conf >"$tmp/bus.conf"
# Drop inherited bus addresses. Only the new daemon's address goes to Qt.
env -i PATH="$PATH" HOME="$tmp" XDG_RUNTIME_DIR="$tmp" OTHER="$other" \
    dbus-run-session --config-file="$tmp/bus.conf" -- \
    sh -ec 'export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"; exec timeout 60 "$1"' sh "$tmp/test"
echo "SMOKE OK"
