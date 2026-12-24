#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
src=../../../native/caelestia4/src/Caelestia4/Native
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_RUNTIME_DIR="$tmp"
read -ra flags <<<"$(pkg-config --cflags Qt6Core Qt6DBus Qt6Qml)"
read -ra libs <<<"$(pkg-config --libs Qt6Core Qt6DBus Qt6Qml)"
"$(pkg-config --variable=libexecdir Qt6Core)/moc" "${flags[@]}" "$src/bluetoothsenddevices.hpp" -o "$tmp/moc.cpp"
g++ -std=c++20 -fPIC -I"$src" "${flags[@]}" test.cpp "$src/bluetoothsenddevices.cpp" "$tmp/moc.cpp" \
    -Wl,--wrap=_ZN6QTimer5startEi "${libs[@]}" -o "$tmp/test"
# Keep the two fakes on distinct buses so a call on the wrong bus fails.
# No portal activation after the fake releases its service name.
cat > "$tmp/bus.conf" <<'CONF'
<busconfig>
    <type>session</type>
    <listen>unix:tmpdir=/tmp</listen>
    <auth>EXTERNAL</auth>
    <policy context="default">
        <allow user="*"/>
        <allow own="*"/>
        <allow send_destination="*"/>
        <allow receive_sender="*"/>
    </policy>
</busconfig>
CONF
env -i PATH="$PATH" HOME="$tmp" XDG_RUNTIME_DIR="$tmp" dbus-run-session --config-file="$tmp/bus.conf" -- sh -ec '
    export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"
    exec dbus-run-session --config-file="$HOME/bus.conf" -- timeout 90 "$1"
' sh "$tmp/test"
echo "SMOKE OK"
