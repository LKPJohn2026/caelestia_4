#!/usr/bin/env bash
# caelestia4: the fallback logout menu (dots/.config/wlogout/layout, opened by Ctrl+Alt+Delete only while the shell
# doesn't answer). Each action of the layout is run as wlogout runs it (sh -c), with stand-ins for every tool first on
# PATH that only write down how they were called. Logging out ends this session through uwsm and nothing else; no
# action kills by name or closes the open programs itself before a power-off or restart that may still be refused.
# Usage: tools/tests/wlogout-layout/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 2
layout=dots/.config/wlogout/layout
command -v python3 >/dev/null || { echo "wlogout-layout: python3 is not installed"; exit 2; }
T=$(mktemp -d /var/tmp/c4-wlogout.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
mkdir "$T/bin"

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

# The stand-ins: the name and the arguments in calls.log; the exit code from rc/NAME, or rc/NAME-FIRSTARGUMENT, when there
# is one. hyprctl and jq
# answer with one made-up PID, so a line that still asks for the clients has one to kill
for tool in hyprctl jq kill pkill killall uwsm loginctl systemctl; do
  cat >"$T/bin/$tool" <<STUB
#!/bin/bash
printf '%s %s\n' "$tool" "\$*" >>"$T/calls.log"
case $tool in
  hyprctl) echo '[{"pid": 424242}]' ;;
  jq) echo 424242 ;;
esac
exit "\$(cat "$T/rc/$tool-\$1" 2>/dev/null || cat "$T/rc/$tool" 2>/dev/null || echo 0)"
STUB
  chmod +x "$T/bin/$tool"
done
for real in sh bash cat xargs; do ln -s "$(command -v "$real")" "$T/bin/$real"; done

# wlogout takes the text between the quotes as it is, so an escaped quote would reach the shell with its backslash
if grep -q '\\' "$layout"; then bad "the layout has a backslash, which wlogout doesn't read as an escape"; else ok "no escapes in the layout"; fi

# label<TAB>action, one line each (the layout is JSON objects one after the other, not one document)
python3 - "$layout" >"$T/actions" <<'PY' || { echo "wlogout-layout: $layout can't be read"; exit 2; }
import json, sys
text = open(sys.argv[1], encoding="utf-8").read()
dec, at = json.JSONDecoder(), 0
while text[at:].strip():
    at += len(text[at:]) - len(text[at:].lstrip())
    obj, at = dec.raw_decode(text, at)
    print(obj["label"] + "\t" + obj["action"].replace("\n", " "))
PY

# Runs the action of LABEL as wlogout does; what was called is in $calls afterwards. $2: what fails this time (a tool, or a
# tool and its first argument: uwsm-check)
run_action() {
  local label=$1 action
  action=$(awk -F'\t' -v l="$label" '$1 == l { print $2 }' "$T/actions")
  rm -rf "$T/calls.log" "$T/rc"; mkdir "$T/rc"
  for t in ${2:-}; do echo 1 >"$T/rc/$t"; done
  [[ -n $action ]] || { calls="(no action)"; return 1; }
  env -i PATH="$T/bin" HOME="$T" USER=tester XDG_SESSION_ID=7 sh -c "$action" >/dev/null 2>&1
  calls=$(cat "$T/calls.log" 2>/dev/null)
}
one_line() { tr '\n' ';' <<<"$1"; }

for label in lock hibernate logout shutdown suspend reboot; do
  grep -q "^$label	" "$T/actions" && ok "the layout has $label" || bad "the layout has no $label"
done

# Log out of the managed session: uwsm stops it, and nothing else is ended. (A look at whether its unit runs is fine)
run_action logout
[[ $(grep -vE '^(uwsm check|systemctl --user .*is-active) ' <<<"$calls") == "uwsm stop" ]] && ok "log out: uwsm stop and nothing else" || bad "log out runs: $(one_line "$calls")"
# A session uwsm doesn't manage. `uwsm stop` (0.28) says "Compositor is not running." there and ends with 0, as if it had
# logged out; only its unit, wayland-wm@NAME.service, tells. And a stop that fails, and no uwsm at all. This login session is ended
# then: no kill by name and not the whole account
for case in "a session uwsm doesn't manage:systemctl uwsm-check" "uwsm stop fails:uwsm-stop" "uwsm doesn't work at all:uwsm"; do
  what=${case%:*}
  run_action logout "${case##*:}"
  grep -q '^loginctl terminate-session 7$' <<<"$calls" && ok "log out, $what: this login session is ended" || bad "log out, $what: the session goes on: $(one_line "$calls")"
  if grep -qE '^(pkill|killall|kill) ' <<<"$calls"; then bad "log out, $what: kills processes: $(one_line "$calls")"; else ok "log out, $what: no process is killed"; fi
  if grep -q 'terminate-user' <<<"$calls"; then bad "log out, $what: ends every session of the account: $(one_line "$calls")"; else ok "log out, $what: not the whole account"; fi
done

# Shut down and restart: the request only; it may be refused, and then the open programs must still be there
for pair in shutdown:poweroff reboot:reboot; do
  label=${pair%%:*} verb=${pair##*:}
  run_action "$label"
  [[ $calls == "systemctl $verb" ]] && ok "$label: systemctl $verb and nothing else" || bad "$label runs: $(one_line "$calls")"
  run_action "$label" "systemctl loginctl"
  if grep -qE '^(pkill|killall|kill|hyprctl) ' <<<"$calls"; then bad "$label, refused: the open programs were closed all the same: $(one_line "$calls")"; else ok "$label, refused: the open programs are left alone"; fi
done

# The others lose no work and stay as they were (the pair to the checks above: the stand-ins do record a call)
run_action lock
[[ $calls == "loginctl lock-session" ]] && ok "lock: loginctl lock-session" || bad "lock runs: $(one_line "$calls")"
run_action suspend
[[ $calls == "systemctl suspend" ]] && ok "suspend: systemctl suspend" || bad "suspend runs: $(one_line "$calls")"

((fails == 0)) || { echo "wlogout-layout tests: $fails FAILED"; exit 1; }
echo "wlogout-layout tests: OK"
