#!/usr/bin/env bash
# Tests for scripts/caelestia4/update-before-power-off.sh (the shell's update before a Shutdown or Restart): the worker
# runs directly, in a temporary directory, with stub systemctl, loginctl, systemd-inhibit, checkupdates, pacman, yay,
# sleep and notify-send on PATH, the stub sudo of tools/tests/update-sudo with the rule tools/update-sudo-rule.sh writes,
# a stub in place of system-update.sh and a fake /sys/class/power_supply. Nothing is installed or powered off: the
# power actions are only logged. Checked: nothing to update powers off at once (no countdown) and leaves the marker
# "nothing"; a skip powers off with no update; a cancel does nothing at all; an update that fails or can't run still
# powers off (marker "failed", or none so the shutdown service can do it as root); no password rule: no update; low
# battery: no update; a custom command (systemctl reboot --firmware-setup) is what runs at the end; the update runs under
# a block inhibitor for shutdown and the power key, with --passwordless; mirror writes the option only into a folder it
# may write; the terminal (view) turns Enter into a skip and Esc into a cancel, and ends with the worker.
# Usage: tools/tests/update-before-power-off/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
# The script under test first, then its stand-ins: it powers off however it ends, and with them gone it would find the
# real systemctl
trap '/usr/bin/pkill -KILL -f "$tmp/" 2>/dev/null || true; rm -rf "$tmp"' EXIT

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
check() { # NAME CONDITION...
  local name=$1
  shift
  if "$@"; then ok "$name"; else bad "$name"; sed 's/^/    /' "$STUB_LOG"; fi
}

ii=$tmp/ii/scripts/caelestia4
mkdir -p "$ii"
for f in update-before-power-off.sh tr.sh update-sudo-state.sh; do
  cp "$repo/dots/.config/quickshell/ii/scripts/caelestia4/$f" "$ii/"
done
script=$ii/update-before-power-off.sh

bin=$tmp/bin
mkdir -p "$bin"
cp "$repo/tools/tests/update-sudo/stubs/sudo.sh" "$bin/sudo"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$bin/$1"; chmod +x "$bin/$1"; }
stub systemctl '
case "$1" in
  poweroff|reboot) echo "POWER: systemctl $*" >>"$STUB_LOG"; [[ -z ${STUB_POWER_FAIL:-} ]] ;;
  show) [[ $* == *caelestia4-aur-update.service* && -n ${STUB_AUR_SERVICE:-} ]] && echo loaded; true ;;
  *) echo "SYSTEMCTL: $*" >>"$STUB_LOG" ;;
esac'
stub loginctl 'echo "POWER: loginctl $*" >>"$STUB_LOG"; [[ -z ${STUB_POWER_FAIL:-} ]]'
stub systemd-inhibit 'echo "INHIBIT: $*" >>"$STUB_LOG"; while [[ $1 == --* ]]; do shift; done; exec "$@"'
stub checkupdates 'echo "CHECKUPDATES" >>"$STUB_LOG"; [[ -z ${STUB_CHECK_FAIL:-} ]] || exit 1; [[ -n ${STUB_PENDING:-} ]] || exit 2; echo "$STUB_PENDING"'
stub pacman '[[ $1 == -Qqm && -n ${STUB_FOREIGN:-} ]] && echo "$STUB_FOREIGN"; true'
stub yay '[[ $1 == -Qua && -n ${STUB_AUR_PENDING:-} ]] && echo "some-aur-app 1-1 -> 2-1"; true'
stub sleep 'echo "SLEEP" >>"$STUB_LOG"; exec /usr/bin/sleep 0.02'
# pgrep: a pacman still installing for STUB_PACMAN_FOR looks (each logged)
stub pgrep 'echo "PGREP" >>"$STUB_LOG"; [[ $(grep -c PGREP "$STUB_LOG") -le ${STUB_PACMAN_FOR:-0} ]]'
stub notify-send 'echo "NOTIFY: $*" >>"$STUB_LOG"'
# system-update.sh: logs how it was run, exits STUB_SU_RC
cat >"$tmp/system-update" <<'SH'
#!/usr/bin/env bash
echo "SYSTEM-UPDATE: $* LOGGED=${C4_UPDATE_LOGGED:-} AWAKE=${C4_UPDATE_AWAKE:-}" >>"$STUB_LOG"
exit "${STUB_SU_RC:-0}"
SH
chmod +x "$tmp/system-update"
: >"$tmp/aur-update"

export PATH="$bin:/usr/bin:/bin" STUB_LOG="$tmp/log" STUB_STATE="$tmp/state"
export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" XDG_STATE_HOME="$tmp/home/.local/state" XDG_RUNTIME_DIR="$tmp/run"
export LC_ALL=C LANG=C C4_SHUTDOWN_RUN="$tmp/marker" C4_SYSFS_POWER="$tmp/sys" C4_SYSTEM_UPDATE="$tmp/system-update" \
  C4_AUR_SCRIPT="$tmp/aur-update" C4_POWER_OFF_COUNTDOWN=1
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$STUB_STATE"
unset C4_UPDATE_LOGGED C4_UPDATE_AWAKE SUDO_USER
ctl=$XDG_RUNTIME_DIR/caelestia4-power-off

export C4_SUDOERS_DIR="$tmp/sudoers.d"
mkdir -p "$C4_SUDOERS_DIR" "$tmp/idbin"
printf '#!/usr/bin/env bash\n[[ $1 == -u ]] && { echo 0; exit 0; }\nexec /usr/bin/id "$@"\n' >"$tmp/idbin/id"
printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp/idbin/chown"
printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp/idbin/visudo"
chmod +x "$tmp/idbin"/*
PATH="$tmp/idbin:$PATH" STUB_SUDO_MODE=split SUDO_USER=tester bash "$repo/tools/update-sudo-rule.sh" enable >/dev/null 2>&1 \
  || { echo "FAIL: couldn't make the rule"; exit 1; }

battery() { # CAPACITY online|offline
  rm -rf "${tmp:?}/sys"
  mkdir -p "$tmp/sys/BAT0" "$tmp/sys/ADP1"
  echo Battery >"$tmp/sys/BAT0/type"
  echo "$1" >"$tmp/sys/BAT0/capacity"
  echo Mains >"$tmp/sys/ADP1/type"
  [[ $2 == online ]] && echo 1 >"$tmp/sys/ADP1/online" || echo 0 >"$tmp/sys/ADP1/online"
}

# go MODE [VAR=value...] -- ARGS...: one worker run (60 s at most: a hang fails as 124)
go() {
  local mode=$1
  shift
  local envs=()
  while [[ $1 != -- ]]; do envs+=("$1"); shift; done
  shift
  : >"$STUB_LOG"
  rm -rf "$tmp/marker" "$ctl"
  mkdir -p "$tmp/marker"
  rm -f "$STUB_STATE/password-given"
  rc=0
  timeout 60 env STUB_SUDO_MODE="$mode" "${envs[@]}" bash "$script" run "$@" </dev/null >"$tmp/out" 2>&1 || rc=$?
}
# answer FILE: the terminal's key, once the worker is counting down
answer() {
  (for _ in $(seq 1000); do [[ $(cat "$ctl/phase" 2>/dev/null) == countdown ]] && { : >"$ctl/$1"; exit 0; }; /usr/bin/sleep 0.02; done) &
}
has() { grep -q -- "$1" "$STUB_LOG"; }
hasnt() { ! grep -q -- "$1" "$STUB_LOG"; }
marker() { [[ $(cut -d' ' -f1 "$tmp/marker/done" 2>/dev/null) == "$1" ]]; }
nomarker() { [[ ! -e $tmp/marker/done ]]; }

battery 80 online

# 1. nothing to update: powers off at once, no countdown, marker "nothing"
go split -- poweroff -- poweroff
check "nothing pending: exit 0" test "$rc" -eq 0
check "nothing pending: powered off" has "POWER: systemctl poweroff --no-ask-password"
check "nothing pending: no countdown" hasnt "SLEEP"
check "nothing pending: no update" hasnt "SYSTEM-UPDATE"
check "nothing pending: marker nothing" marker nothing

# 1b. the same with AUR packages installed, all current, and the AUR service on; then one of them pending
go split STUB_FOREIGN=some-aur-app STUB_AUR_SERVICE=1 -- poweroff -- poweroff
check "AUR packages, all current: no countdown" hasnt "SLEEP"
check "AUR packages, all current: no update" hasnt "SYSTEM-UPDATE"
check "AUR packages, all current: marker nothing" marker nothing
go split STUB_FOREIGN=some-aur-app STUB_AUR_SERVICE=1 STUB_AUR_PENDING=1 -- poweroff -- poweroff
check "an AUR update alone: updated" has "SYSTEM-UPDATE: --passwordless"

# 1c. passwordless sudo is on for a while (no rule): as the pacman-wide rule, AUR updates included
go temporary STUB_FOREIGN=some-aur-app STUB_AUR_PENDING=1 -- poweroff -- poweroff
check "passwordless sudo on, an AUR update alone: updated" has "SYSTEM-UPDATE: --passwordless"
check "passwordless sudo on: powered off" has "POWER: systemctl poweroff --no-ask-password"

# 2. the shell's check was fresh: not asked again
go split -- reboot --nothing-pending -- reboot
check "--nothing-pending: no check" hasnt "CHECKUPDATES"
check "--nothing-pending: restarted" has "POWER: systemctl reboot --no-ask-password"

# 3. something pending, the update works: inhibited, passwordless, marker updated, powered off
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff -- systemctl poweroff
check "update: system-update.sh --passwordless, logged and awake already" has "SYSTEM-UPDATE: --passwordless LOGGED=1 AWAKE=1"
check "update: a block inhibitor for shutdown and the power key" bash -c "grep 'INHIBIT: .*--who=caelestia4' '$STUB_LOG' | grep -q -- '--mode=block' && grep 'INHIBIT: .*--who=caelestia4' '$STUB_LOG' | grep -- '--what=' | grep -q 'shutdown' && grep 'INHIBIT: .*--who=caelestia4' '$STUB_LOG' | grep -q 'handle-power-key'"
check "update: after the countdown" bash -c "[[ \$(grep -n -m1 SLEEP '$STUB_LOG' | cut -d: -f1) -lt \$(grep -n -m1 SYSTEM-UPDATE '$STUB_LOG' | cut -d: -f1) ]]"
check "update: marker updated" marker updated
check "update: powered off after it" bash -c "[[ \$(grep -n -m1 SYSTEM-UPDATE '$STUB_LOG' | cut -d: -f1) -lt \$(grep -n -m1 POWER: '$STUB_LOG' | cut -d: -f1) ]]"
check "update: its log" grep -q "Update before shutting down" "$XDG_STATE_HOME/caelestia4/update.log"

# 4. the update fails: powered off anyway, marker failed, said
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" STUB_SU_RC=1 -- poweroff -- poweroff
check "failed: powered off anyway" has "POWER: systemctl poweroff"
check "failed: marker failed" marker failed
check "failed: a critical notification" has "NOTIFY: .*-u critical"

# 5. nothing could run without a password (3): powered off, no marker (the shutdown service may do it)
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" STUB_SU_RC=3 -- reboot -- reboot
check "exit 3: restarted" has "POWER: systemctl reboot"
check "exit 3: no marker" nomarker

# 6. a skip during the countdown: no update, powered off, marker skipped
answer skip
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff -- poweroff
wait
check "skip: no update" hasnt "SYSTEM-UPDATE"
check "skip: powered off" has "POWER: systemctl poweroff"
check "skip: marker skipped" marker skipped

# 7. a cancel: nothing at all
answer cancel
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff -- poweroff
wait
check "cancel: exit 0" test "$rc" -eq 0
check "cancel: no update" hasnt "SYSTEM-UPDATE"
check "cancel: not powered off" hasnt "POWER:"
check "cancel: no marker" nomarker
check "cancel: the phase says so" bash -c "[[ \$(cat '$ctl/phase') == cancelled ]]"

# 8. no password rule: nothing installed, powered off, no marker
go off STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff -- poweroff
check "no rule: no update" hasnt "SYSTEM-UPDATE"
check "no rule: powered off" has "POWER: systemctl poweroff"
check "no rule: no marker" nomarker

# 9. a custom command: run as it is at the end
go split -- reboot -- systemctl reboot --firmware-setup
check "custom command: run as given" has "POWER: systemctl reboot --firmware-setup"
check "custom command: not the plain one" hasnt "POWER: systemctl reboot --no-ask-password"

# 10. low battery: no update, powered off
battery 20 offline
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff -- poweroff
check "low battery: no update" hasnt "SYSTEM-UPDATE"
check "low battery: powered off" has "POWER: systemctl poweroff"
check "low battery: marker skipped-battery" marker skipped-battery
battery 10 online
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff -- poweroff
check "10 % on a charger: still no update" hasnt "SYSTEM-UPDATE"
battery 40 offline
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff -- poweroff
check "40 % on battery: updates" has "SYSTEM-UPDATE"
battery 80 online

# 11. nobody to answer (the lock screen): no countdown, the update still runs
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" -- poweroff --no-countdown -- poweroff
check "no countdown: no wait" hasnt "SLEEP"
check "no countdown: updated, powered off" bash -c "grep -q SYSTEM-UPDATE '$STUB_LOG' && grep -q 'POWER: systemctl poweroff' '$STUB_LOG'"

# 12. AUR only: no repo update, the AUR service there and the helper says something is pending
go split STUB_AUR_SERVICE=1 STUB_FOREIGN=some-aur-app STUB_AUR_PENDING=1 -- poweroff -- poweroff
check "AUR pending (service): updates" has "SYSTEM-UPDATE"
go split STUB_FOREIGN=some-aur-app STUB_AUR_PENDING=1 -- poweroff -- poweroff
check "AUR pending, no service, split rule: nothing it could do, no update" hasnt "SYSTEM-UPDATE"

# 13. the power action itself refused (another account logged in): exit 1, so the shell asks logind itself
go split STUB_POWER_FAIL=1 -- poweroff -- poweroff
check "power refused: tried logind both ways" bash -c "grep -q 'POWER: systemctl poweroff' '$STUB_LOG' && grep -q 'POWER: loginctl poweroff' '$STUB_LOG'"
check "power refused: exit 1, for the shell to ask" test "$rc" -eq 1

# 13a. a pacman still installing when the update's run ended (it was cut): waited for before powering off
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" STUB_SU_RC=143 STUB_PACMAN_FOR=3 -- poweroff -- poweroff
check "pacman still installing: powered off only after it" bash -c "[[ \$(grep -c PGREP '$STUB_LOG') == 4 && \$(grep -n PGREP '$STUB_LOG' | tail -n1 | cut -d: -f1) -lt \$(grep -n -m1 POWER: '$STUB_LOG' | cut -d: -f1) ]]"

# 13b. the check fails (offline), or another update holds the lock for too long: powered off, no marker
go split STUB_CHECK_FAIL=1 -- poweroff -- poweroff
check "check failed: no update, powered off" bash -c "! grep -q SYSTEM-UPDATE '$STUB_LOG' && grep -q 'POWER: systemctl poweroff' '$STUB_LOG'"
check "check failed: no marker" nomarker
# (held until it is let go of below, however long this takes on a busy machine)
{ flock 9; exec /usr/bin/sleep 60; } 9>"$XDG_RUNTIME_DIR/caelestia4-update.lock" & holder=$!
for _ in $(seq 200); do flock -n "$XDG_RUNTIME_DIR/caelestia4-update.lock" true || break; /usr/bin/sleep 0.05; done
echo "that update's line" >"$XDG_STATE_HOME/caelestia4/update.log"
go split STUB_PENDING="nano 8.0-1 -> 8.1-1" C4_POWER_OFF_LOCK_WAIT=1 -- poweroff -- poweroff
check "another update still running: not updated, powered off" bash -c "! grep -q SYSTEM-UPDATE '$STUB_LOG' && grep -q 'POWER: systemctl poweroff' '$STUB_LOG'"
check "another update still running: no marker" nomarker
check "another update still running: its log isn't emptied" grep -q "that update's line" "$XDG_STATE_HOME/caelestia4/update.log"
kill "$holder"; wait "$holder" 2>/dev/null || true

# 15. the terminal (view): Enter during the countdown skips the update, Esc cancels the shutdown; it ends with the worker
viewrun() { # KEY: the worker in the background (a 3 s countdown), the view reading KEY
  : >"$STUB_LOG"
  rm -rf "$tmp/marker" "$ctl"
  mkdir -p "$tmp/marker"
  env STUB_SUDO_MODE=split STUB_PENDING="nano 8.0-1 -> 8.1-1" C4_POWER_OFF_COUNTDOWN=3 bash "$script" run poweroff -- poweroff </dev/null >/dev/null 2>&1 &
  local w=$!
  # (The key once the countdown runs; the view's own wait for the worker covers the start)
  { for _ in $(seq 1000); do [[ $(cat "$ctl/phase" 2>/dev/null) == countdown ]] && break; /usr/bin/sleep 0.02; done; printf '%s' "$1"; } |
    timeout 60 bash "$script" view >"$tmp/view.out" 2>&1
  vrc=$?
  wait "$w"
}
viewrun $'\n'
check "view, Enter: skipped, powered off" bash -c "grep -q 'POWER: systemctl poweroff' '$STUB_LOG' && ! grep -q SYSTEM-UPDATE '$STUB_LOG' && [[ \$(cut -d' ' -f1 '$tmp/marker/done') == skipped ]]"
check "view, Enter: it ended with the worker" test "$vrc" -eq 0
check "view: showed the keys" grep -q "Enter: skip the update" "$tmp/view.out"
viewrun $'\e'
check "view, Esc: not powered off" bash -c "! grep -q 'POWER:' '$STUB_LOG' && ! grep -q SYSTEM-UPDATE '$STUB_LOG'"
check "view, Esc: it ended with the worker" test "$vrc" -eq 0
rm -rf "$ctl"
timeout 20 bash "$script" view >"$tmp/view.out" 2>&1 || true
check "view with no worker: says so and ends" grep -q "Nothing is updating" "$tmp/view.out"

# 14. mirror: only into a folder it may write, 0 or 1 only
m=$tmp/mirror
C4_SHUTDOWN_STATE=$m bash "$script" mirror 1
check "mirror: no folder, nothing written" test ! -e "$m"
mkdir -p "$m"
C4_SHUTDOWN_STATE=$m bash "$script" mirror 1
check "mirror: 1" bash -c "[[ \$(cat '$m/enabled') == 1 ]]"
C4_SHUTDOWN_STATE=$m bash "$script" mirror 0
check "mirror: 0" bash -c "[[ \$(cat '$m/enabled') == 0 ]]"
check "mirror: readable by root's script" bash -c "[[ \$(stat -c %a '$m/enabled') == 644 ]]"
if C4_SHUTDOWN_STATE=$m bash "$script" mirror 2 2>/dev/null; then bad "mirror: 2 taken"; else ok "mirror: only 0 or 1"; fi
check "mirror: no temp file left" bash -c "[[ \$(ls -A '$m') == enabled ]]"

((fails == 0)) || { echo "update-before-power-off tests: $fails FAILED"; exit 1; }
echo "update-before-power-off tests: OK"
