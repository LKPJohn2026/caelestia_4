#!/usr/bin/env bash
# caelestia4: the shell's side of the return to the last good version (services/ShellGuard.qml), run for real in Quickshell
# without a desktop, with a stub shell-guard.sh and notify-send that write down how they were called. Checked: nothing
# before the options are read; one `good` with this process's id; an untold return gives one urgent notification with
# the folder in it and one `seen`; one that was told, or a returned.json that makes no sense, gives neither; a
# notification that can't be shown yet is tried again; without the script nothing goes wrong.
# (The script itself: tools/tests/shell-guard.)
# Usage: tools/tests/shell-guard-qml/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "shell-guard-qml: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-shell-guard.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/shell/services" "$T/bin"
cp -R "$here/stubs/modules" "$T/shell/"
cp "$here"/stubs/services/*.qml dots/.config/quickshell/ii/services/ShellGuard.qml "$T/shell/services/"
cp "$here/shell.qml" "$T/shell/"
# One line for a call, its arguments between |; the first SG_REFUSE calls fail, as without a notification server
cat >"$T/bin/notify-send" <<'SH'
#!/bin/sh
{ printf 'notify'; printf '|%s' "$@"; echo; } >>"$SG_LOG"
[ "$(grep -c '^notify' "$SG_LOG")" -gt "${SG_REFUSE:-0}" ]
SH
chmod +x "$T/bin/notify-send"
[[ $(env -i PATH="$T/bin:$PATH" sh -c "command -v notify-send") == "$T/bin/notify-send" ]] ||
  { echo "shell-guard-qml: the stub notify-send is not first on PATH"; exit 2; }

fail=0
check() { if [[ "$2" == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: got '$2', want '$3'"; fail=1; fi; }
said() { sed -n "s/^.*qml: $1 //p" <<<"$out"; }
run() { # run <case> <the log line that ends it> <returned.json, or -> [VAR=value...]
  home="$T/$1" last=$2 returned=$3
  shift 3
  state="$home/.local/state/caelestia4/shell-guard" guard="$home/.local/lib/caelestia4/shell-guard.sh"
  mkdir -p "$home/run" "$state/good" "${guard%/*}"
  chmod 700 "$home/run"
  echo '2026-12-24T09:30:00+07:00' >"$state/good/time"
  [[ $returned == - ]] || printf '%s' "$returned" >"$state/returned.json"
  # shellcheck disable=SC2016 # (expanded when it runs)
  printf 'echo "guard $*" >>"$SG_LOG"\n' >"$guard"
  out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_RUNTIME_DIR="$home/run" XDG_CACHE_HOME="$home/.cache" \
    QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 SG_LOG="$home/log" SG_LAST="$last" "$@" \
    dbus-run-session -- timeout 120 qs -p "$T/shell" --no-color 2>&1)
  if ! grep -q 'LOOP DONE' <<<"$out"; then
    echo "FAIL: the run did not finish"; tail -15 <<<"$out"; fail=1
  fi
  if grep 'WARN.*ShellGuard\.qml' <<<"$out"; then echo "FAIL: ShellGuard.qml has warnings"; fail=1; fi
}
calls() { grep -c "$1" "$home/log"; }
kept="/home/a <b> & c/failed-1"
untold='{"at": "x", "keptAs": "'$kept'", "by": "guard", "seen": false}'
notice="notify|-u|critical|-a|caelestia4|--|The new version of the shell didn't start|The last good version is back. The new one was kept in /home/a &lt;b&gt; &amp; c/failed-1"

run plain '^guard good' -
check "nothing is called before the options are read" "$(said EARLY)" nothing
check "one call: this process has run long enough" "$(cat "$home/log")" "guard good $(said PID)"
check "the time of the last good version" "$(said GOOD)" 2026-12-24T02:30:00.000Z

run untold '^guard seen' "$untold"
check "a return is told once, urgently, with the folder" "$(grep '^notify' "$home/log")" "$notice"
check "and noted once" "$(calls '^guard seen$')" 1
check "nothing is left to tell" "$(said KEPT)" nothing

run told '^guard good' "${untold/false/true}"
check "a return that was told: no notification" "$(cat "$home/log")" "guard good $(said PID)"
run broken '^guard good' '[1, "seen'
check "a file that makes no sense: no notification" "$(calls '^notify')" 0

run refused '^guard seen' "$untold" SG_REFUSE=2
check "tried again until it is shown" "$(calls '^notify')" 3
check "and noted only then" "$(tail -1 "$home/log")" "guard seen"

if [[ $fail -eq 0 ]]; then echo "shell-guard-qml tests: OK"; echo "SMOKE OK"
else echo "shell-guard-qml tests: FAILED"; fi
exit $fail
