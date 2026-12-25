#!/usr/bin/env bash
# scripts/caelestia4/restart-audio.sh, behind every Restart sound, with a stub systemctl and timeout that write down what
# they were asked for: which services, in which order, and what each failure gives. Then the key: Ctrl+Super+Shift+R asks
# the shell, runs the script when the shell is down, and is bound to nothing else. How the shell takes it is in
# tools/tests/restart-audio-ui. Usage: tools/tests/restart-audio/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
ii="$repo/dots/.config/quickshell/ii"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # check WHAT GOT WANT
  if [[ "$2" == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: '$2', not '$3'"; fails=$((fails + 1)); fi
}
mkdir "$tmp/bin"
cat >"$tmp/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$LOG"
case "$*" in
  *LoadState*) echo "$LOAD" ;;
  *" restart "*) exit "$RESTART" ;;
  *reset-failed* | *try-restart*) exit 1 ;; # neither may change how it ends
esac
STUB
printf '#!/bin/sh\necho "timeout $1" >> "$LOG"\nshift\nexec "$@"\n' >"$tmp/bin/timeout"
printf '#!/bin/sh\necho "sudo $*" >> "$LOG"\n' >"$tmp/bin/sudo"
chmod +x "$tmp"/bin/*
restart() { # restart LOADSTATE RESTART-EXIT: what was run, a line each, and the exit code
  : >"$tmp/log"
  local rc=0
  env -i PATH="$tmp/bin:$PATH" LOG="$tmp/log" LOAD="$1" RESTART="$2" "$ii/scripts/caelestia4/restart-audio.sh" || rc=$?
  cat "$tmp/log"; echo "exit $rc"
}
asked="--user show -p LoadState --value pipewire.service"
three="pipewire.service pipewire-pulse.service wireplumber.service"
check "the three services, then EasyEffects only when it runs, without waiting for it" "$(restart loaded 0)" "$asked
--user reset-failed $three
timeout 20
--user restart $three
--user --no-block try-restart caelestia4-easyeffects.service
exit 0"
check "it doesn't start again" "$(restart loaded 1)" "$asked
--user reset-failed $three
timeout 20
--user restart $three
exit 1"
check "it takes too long" "$(restart loaded 124 | tail -1)" "exit 1"
for state in not-found masked ""; do
  check "PipeWire is ${state:-unknown}: nothing is touched" "$(restart "$state" 0)" "$asked
exit 2"
done

keys="$repo/dots/.config/hypr/hyprland/keybinds.lua"
bound=$(python3 -I - "$keys" <<'PY'
import re, sys
want = {"CTRL", "SUPER", "SHIFT", "R"}
for keys, action in re.findall(r'^hl\.bind\("([^"]+)",\s*(.*)$', open(sys.argv[1], encoding="utf-8").read(), re.M):
    if {k.strip().upper() for k in keys.split("+")} == want:
        print(action)
PY
)
check "Ctrl+Super+Shift+R: the shell, or the script when the shell is down, and nothing else" "$bound" \
  'hl.dsp.global("caelestia:restartSound"), { description = "Shell: Restart sound" })
hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/caelestia4/restart-audio.sh"))'
check "the shell knows that key" "$(grep -A2 'name: "restartSound"' "$ii/modules/caelestia/Shortcuts.qml" | grep -c 'onPressed: SoundRestart.restart()')" 1
check "the script can be run" "$([[ -x $ii/scripts/caelestia4/restart-audio.sh ]] && echo yes)" yes
for f in nexus/pages/AudioPage.qml bar/popouts/AudioPopout.qml launcher/services/Actions.qml; do
  check "$f has it" "$(grep -c 'SoundRestart\.restart()' "$ii/modules/caelestia/$f")" 1
done

[[ $fails -eq 0 ]] && echo "restart-audio tests: OK" || { echo "restart-audio tests: FAILED ($fails)"; exit 1; }
