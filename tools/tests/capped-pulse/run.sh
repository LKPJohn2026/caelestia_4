#!/usr/bin/env bash
# caelestia4: the time limit on the bar's looping animations, run for real in Quickshell without a desktop. A looping
# animation redraws its whole window every frame; one left running by a state that never settled (the network
# popout's spinner after a failed saved profile) kept the drawers window at 230 fps for 3 h. shell.qml drives the real
# CappedPulse (modules/caelestia/components) with short limits and the real RedrawWatch (services), which names the
# looping animations running when it warns. Then static checks: the bar's Bluetooth and agent hands pulses use
# CappedPulse, and no `loops: Animation.Infinite` is left directly in the bar's components.
#
# Isolation: a temporary shell root with copies of the two files, the offscreen Qt platform, env -i, a made-up HOME
# and runtime directory; no D-Bus. Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/capped-pulse/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs timeout; do
  command -v "$tool" >/dev/null || { echo "capped-pulse: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-capped-pulse.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$shell/services" "$shell/modules/caelestia/components" "$T/run" \
  "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/modules/caelestia/components/CappedPulse.qml" "$shell/modules/caelestia/components/"
cp "$II/services/RedrawWatch.qml" "$shell/services/"

out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 \
  ${QML_IMPORT_PATH:+QML_IMPORT_PATH="$QML_IMPORT_PATH"} timeout 60 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${CAPPED_PULSE_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
fail=0
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /'
grep -q 'PULSE DONE fails=0' <<<"$out" || fail=1
if ! grep -q 'PULSE DONE' <<<"$out"; then
  echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
if grep -E 'WARN.*(CappedPulse|RedrawWatch)\.qml' <<<"$out" | sed "s#$T#T#g"; then
  echo "FAIL: CappedPulse.qml or RedrawWatch.qml has warnings"; fail=1
fi

# The bar's pulses use the limit, and no looping animation is left in the bar's components outside CappedPulse
bar="$II/modules/caelestia/bar/components"
for f in "$bar/status/BluetoothStatus.qml" "$bar/StatusIcons.qml"; do
  if grep -q 'CappedPulse {' "$f"; then echo "ok: ${f#"$II"/} uses CappedPulse"
  else echo "FAIL: ${f#"$II"/} no longer uses CappedPulse"; fail=1; fi
done
if grep -rln 'Animation.Infinite' "$bar" | grep .; then
  echo "FAIL: a looping animation in the bar's components without CappedPulse (above)"; fail=1
else echo "ok: no looping animation left in the bar's components"; fi

if [[ $fail -eq 0 ]]; then echo "capped-pulse tests: OK"; echo "SMOKE OK"
else echo "capped-pulse tests: FAILED"; fi
exit $fail
