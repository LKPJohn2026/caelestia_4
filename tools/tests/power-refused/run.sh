#!/usr/bin/env bash
# caelestia4: a power-off, a restart or a restart into the firmware setup that can't be done closes nothing. With the
# real end-4 Session functions (modules/common/functions/Session.qml), the real SessionCommands adapter and the real
# session drawer, offscreen: logind's answers (CanPowerOff, CanReboot, CanRebootToFirmwareSetup, read with busctl) and
# systemctl are stand-ins first on PATH that write down how they were called, and a `sleep` the test starts itself
# is the open program that must survive. Eleven runs of the shell (shell.qml, POWER_PHASE):
#   cannot  logind says na / no: nothing is closed, nothing is requested, no update is started, a toast says so, and
#           the drawer's firmware button is hidden or off
#   can     logind says yes: the firmware restart is requested (also after an update), the button is there
#   denied  logind says yes, but the request itself is refused: the program is still open, and a toast says so; on
#           the lock screen nothing does until it is unlocked, then a notification
#   late    the refusal comes 1.5 s after the request, and the screen is locked or unlocked in between
#   lock    the real lock surface (modules/ii/lock/LockSurface.qml): after a refused sleep, power-off or restart by its
#           buttons, or a wrong password by its arrow, the next keys are all in the password field
#   guarded the real lock screen (modules/common/panels/lock/LockScreen.qml) asks for the password before a power
#           button's action (lock.security.requirePasswordToPower): after the right password and a refused power-off or
#           restart the field is empty and takes the next password at once; with no password asked, a refusal leaves
#           what was typed
#   held    logind says inhibited (a password may overrule a program's inhibitor): the request is made, and its refusal
#           is said
#   blocked logind says a program's inhibitor can't be overruled: nothing is requested, and a toast says what blocks it
#   silent  logind gives no answer: the request is made all the same, and the button is there
#   nobusctl  busctl isn't there: SessionManager makes the request over D-Bus, as it did before
#   toasts  the real toasts (modules/caelestia/utilities/toasts): no title or reason of refused() is cut, in English and
#           every translation, and an endless title and text each end after three lines
# The system bus of each run is its private session bus, where dbus-monitor writes down what SessionManager asks logind
# itself: once without busctl, and never with it, or a power action would be requested twice
# Usage: tools/tests/power-refused/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session dbus-monitor timeout python3; do
  command -v "$tool" >/dev/null || { echo "power-refused: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "power-refused: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-power.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell"
mkdir -p "$T/run" "$T/bin"
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As in hold-to-confirm and end4pc-load, whose stand-ins this takes too: only the services these files use. Session.qml
# and SessionCommands.qml are the real ones here
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/../end4pc-load/stubs/." "$shell/"
cp "$here/../hold-to-confirm/stubs/services/SessionWarnings.qml" "$shell/services/"
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

# The stand-ins. Each writes its name and arguments in $T/calls.log. busctl answers a Can... question of logind with
# the word in $T/can/METHOD; its PowerOff and Reboot calls and systemctl end with the code in $T/rc
for tool in busctl systemctl loginctl systemd-run uwsm-app notify-send; do
  cat >"$T/bin/$tool" <<STUB
#!/bin/bash
printf '%s %s\n' "$tool" "\$*" >>"$T/calls.log"
case $tool in
  busctl)
    json=0 method=
    for a in "\$@"; do
      [[ \$a == --json* || \$a == -j ]] && json=1
      [[ \$a == Can* ]] && method=\$a
    done
    [[ -n \$method ]] || { sleep "\$(cat "$T/delay")"; exit "\$(cat "$T/rc" 2>/dev/null || echo 0)"; }
    [[ -e "$T/can/silent" ]] && exit 1
    answer=\$(cat "$T/can/\$method" 2>/dev/null || echo yes)
    if ((json)); then printf '{"type":"s","data":["%s"]}\n' "\$answer"; else printf 's "%s"\n' "\$answer"; fi ;;
  systemctl) exit "\$(cat "$T/rc" 2>/dev/null || echo 0)" ;;
  loginctl) exit 1 ;;
esac
exit 0
STUB
  chmod +x "$T/bin/$tool"
done

# For nobusctl: the same stand-ins and every other program, but no busctl
mkdir "$T/nobusctl"
IFS=: read -ra dirs <<<"$T/bin:$PATH"
for d in "${dirs[@]}"; do ln -s "$d"/* "$T/nobusctl/" 2>/dev/null; done
rm -f "$T/nobusctl/busctl"

texts=$(python3 "$here/texts.py") || exit 2

fail=0
# phase, logind's answer to all three questions, systemctl's exit code, how often SessionManager asks logind itself
run_phase() {
  local phase=$1 answer=$2 rc=$3 direct=$4 home="$T/home-$1" path="$T/bin:$PATH" out status m n
  [[ $phase != nobusctl ]] || path="$T/nobusctl"
  mkdir -p "$home"/{.config,.local/state,.cache,.local/share} "$T/can"
  # The bar's layout is decided already, or the shell would start preset-import.py --settle-layout, whose write can take
  # back a setting this test changes at that moment (tools/tests/preset-layout-setting has that setting itself)
  mkdir -p "$home/.config/illogical-impulse"
  echo '{"background": {"usePresetLayoutDecided": true}}' >"$home/.config/illogical-impulse/config.json"
  for m in CanPowerOff CanReboot CanRebootToFirmwareSetup; do echo "$answer" >"$T/can/$m"; done
  rm -f "$T/can/silent"; [[ $answer != silent ]] || touch "$T/can/silent"
  echo "$rc" >"$T/rc"
  if [[ $phase == late ]]; then echo 1.5; else echo 0; fi >"$T/delay"
  : >"$T/calls.log"
  out=$(env -i PATH="$path" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
    XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
    XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
    POWER_PHASE="$phase" POWER_LOG="$T/calls.log" POWER_TEXTS="$texts" \
    dbus-run-session -- bash -c '
      export DBUS_SYSTEM_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS
      dbus-monitor --session "type=method_call,interface=org.freedesktop.login1.Manager" >"$1" 2>&1 & monitor=$!
      for ((i = 0; i < 50; i++)); do [[ -s $1 ]] && break; sleep 0.1; done
      timeout 120 qs -p "$2" --no-color; status=$?
      sleep 0.3; kill "$monitor"; exit "$status"' bash "$T/bus-$phase" "$shell" 2>&1); status=$?
  [[ -n ${POWER_DEBUG:-} ]] && { printf "%s\n" "$out" | sed "s#$T#T#g"; sed "s#$T#T#g; s/^/calls: /" "$T/calls.log"; }
  n=$(grep -cE 'member=(PowerOff|Reboot)$' "$T/bus-$phase")
  if ! grep -q 'member=NameAcquired$' "$T/bus-$phase"; then echo "FAIL $phase: dbus-monitor didn't start"; fail=1
  elif [[ $n -eq $direct ]]; then echo "ok: $phase: requests by SessionManager itself: $n"
  else echo "FAIL $phase: requests by SessionManager itself: $n, not $direct"; fail=1; fi
  grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
  if ! grep -q 'POWER DONE fails=0' <<<"$out"; then
    fail=1
    grep -q 'POWER DONE' <<<"$out" || echo "FAIL: $phase: the run did not finish (qs exit $status)"
    grep -E 'ERROR|caused by|is not a type|rror:|AT ' <<<"$out" | grep -v 'Failed to start IPC server' |
      sed "s#$T#T#g" | tail -15
  fi
}
run_phase cannot na 1 0
run_phase can yes 0 0
run_phase denied yes 1 0
run_phase late yes 1 0
run_phase lock yes 1 0
run_phase guarded yes 1 0
run_phase held inhibited 1 0
run_phase blocked inhibitor-blocked 0 0
run_phase silent silent 0 0
run_phase nobusctl yes 0 1
run_phase toasts yes 0 0

if [[ $fail -eq 0 ]]; then echo "power-refused tests: OK"; echo "SMOKE OK"; else echo "power-refused tests: FAILED"; fi
exit $fail
