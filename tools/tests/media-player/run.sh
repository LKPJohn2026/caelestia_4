#!/usr/bin/env bash
# caelestia4: the player the shell shows, on both of its sides, is the one the media keys control: shell.qml runs the real
# Players.qml and MprisController.qml in Quickshell, offscreen, with MPRIS players of the test's own (players.cpp) on a
# D-Bus of its own. (The keys themselves: tools/tests/media-keys.)
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed. Usage: tools/tests/media-player/run.sh
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session g++ pkg-config; do
  command -v "$tool" >/dev/null || { echo "media-player: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-media-player.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
read -ra flags <<<"$(pkg-config --cflags --libs Qt6Core Qt6DBus)"
g++ -std=c++20 -fPIC "$here/players.cpp" "${flags[@]}" -o "$T/players" || { echo "media-player: players.cpp didn't build"; exit 2; }

shell="$T/shell" home="$T/home"
mkdir -p "$shell/modules/caelestia/adapters" "$shell/modules/common/functions" "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/modules/caelestia/adapters/Players.qml" "$shell/modules/caelestia/adapters/"
cp "$II/services/MprisController.qml" "$shell/services/"
cp "$II/modules/common/functions/untrusted.js" "$shell/modules/common/functions/"
out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen \
  QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" QS_DISABLE_CRASH_HANDLER=1 PLAYERS="$T/players" \
  dbus-run-session -- timeout 150 qs -p "$shell" --no-color 2>&1)
[[ -n ${MEDIA_PLAYER_DEBUG:-} ]] && printf '%s\n' "$out"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /'
fail=0
grep -q 'LOOP DONE fails=0' <<<"$out" || { fail=1; grep -E 'ERROR|WARN|rror:' <<<"$out" | sed "s#$T#T#g" | tail -15; }
if grep -E 'WARN.*(Players|MprisController)\.qml' <<<"$out" | sed "s#$T#T#g"; then echo "FAIL: warnings"; fail=1; fi

if [[ $fail -eq 0 ]]; then echo "media-player tests: OK"; echo "SMOKE OK"
else echo "media-player tests: FAILED"; fi
exit $fail
