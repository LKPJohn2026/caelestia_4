#!/usr/bin/env bash
# Compile the exact sender source without loading the desktop or using the real system bus.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
src=../../../native/caelestia4/src/Caelestia4/Native
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_RUNTIME_DIR="$tmp"
read -ra flags <<<"$(pkg-config --cflags Qt6Core Qt6DBus Qt6Qml)"
read -ra libs <<<"$(pkg-config --libs Qt6Core Qt6DBus Qt6Qml)"
"$(pkg-config --variable=libexecdir Qt6Core)/moc" "${flags[@]}" "$src/bluetoothsender.hpp" -o "$tmp/moc.cpp"
g++ -std=c++20 -fPIC -I"$src" -I"$tmp" "${flags[@]}" test.cpp "$src/bluetoothsender.cpp" "$tmp/moc.cpp" \
    "${libs[@]}" -o "$tmp/test"
# No service directories: even the missing-owner case must never activate
# a real obexd from /usr/share/dbus-1/services.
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
env -i LANG=C.UTF-8 QT_FORCE_STDERR_LOGGING=1 PATH="$PATH" HOME="$tmp" XDG_RUNTIME_DIR="$tmp" TMPDIR="$tmp" dbus-run-session --config-file="$tmp/bus.conf" -- \
    sh -ec 'export DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:?}"; exec timeout 120 "$1"' sh "$tmp/test"
echo "SMOKE OK"
