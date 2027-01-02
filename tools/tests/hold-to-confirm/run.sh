#!/usr/bin/env bash
# caelestia4: Hold to confirm (caelestia.session.holdToConfirm) with the real buttons, offscreen: the shared logic
# (modules/common/widgets/HoldToConfirm.qml), Caelestia's session drawer (modules/caelestia/session/Content.qml) and the
# island's session strip (modules/end4pc/bar/DiSession.qml). shell.qml presses them with Qt's own mouse and key events,
# with the option on and off. What a button would run is only written down: SessionCommands and end-4's Session are
# stand-ins (stubs/), so nothing here can lock, log out or power off, and the sandbox is there on top of that.
# Nothing waits for real time to pass: a hold that has to fill takes a few milliseconds and is waited for, one that must
# not fill would take an hour.
# Usage: tools/tests/hold-to-confirm/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "hold-to-confirm: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "hold-to-confirm: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-hold.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
# The bar's layout is decided already, or the shell would start preset-import.py --settle-layout, whose write can take
# back a setting this test changes at that moment (tools/tests/preset-layout-setting has that setting itself)
mkdir -p "$home/.config/illogical-impulse"
echo '{"background": {"usePresetLayoutDecided": true}}' >"$home/.config/illogical-impulse/config.json"
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As in end4pc-load, whose stand-ins this takes too: only the services these files use, the rest needs a compositor
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/../end4pc-load/stubs/." "$shell/"
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

fail=0
out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${HOLD_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'HOLD DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'HOLD DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:|AT ' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
if grep -E '(WARN|ERROR).*(HoldToConfirm|session/Content|DiSession)\.qml' <<<"$out" | sed "s#$T#T#g" | grep .; then
  echo "FAIL: one of the three files warns"; fail=1
else echo "ok: no warning from the three files"; fi

if [[ $fail -eq 0 ]]; then echo "hold-to-confirm tests: OK"; echo "SMOKE OK"; else echo "hold-to-confirm tests: FAILED"; fi
exit $fail
