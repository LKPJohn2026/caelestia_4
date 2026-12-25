#!/usr/bin/env bash
# caelestia4: "Ask about selected text" (Super+Ctrl+E): services/SelectionAsk.qml run for real in Quickshell without a
# desktop, with the real scripts/caelestia4/selection.sh, handoff.js and AssistantHandoff.qml and a stub wl-paste
# (bin/): only the primary selection is ever read; a selection marked as a password, one without text and an app on the
# block list are never asked for their text; quotes, $( ) and line breaks arrive as they were; a huge selection is cut;
# failures and a program that never answers (a stub timeout, nothing waits); one read at a time; nothing while it is
# off. Then the script on its own (its exit codes and its limit in bytes), and that no text reached a log or a file.
# Isolation: a temporary shell root, offscreen, env -i, a made-up HOME and runtime directory, a private D-Bus, PATH with
# the stubs first. Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/selection-ask/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "selection-ask: $tool is not installed"; exit 2; }
done
realTimeout=$(command -v timeout)
T=$(mktemp -d /var/tmp/c4-selection-ask.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$shell"/{services/ai,services/acp,scripts/caelestia4} "$T"/{run,selection} \
  "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/services/"{SelectionAsk.qml,AssistantHandoff.qml} "$shell/services/"
cp "$II/services/ai/"{handoff.js,safety.js} "$shell/services/ai/"
cp "$II/services/acp/present.js" "$shell/services/acp/"
cp "$II/scripts/caelestia4/selection.sh" "$shell/scripts/caelestia4/"
envs=(env -i PATH="$here/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config"
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share"
  XDG_RUNTIME_DIR="$T/run" SELECTION_DIR="$T/selection" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1)
if [[ $("${envs[@]}" sh -c 'command -v wl-paste') != "$here/bin/wl-paste" ]]; then
  echo "selection-ask: the stub wl-paste is not first on PATH"; exit 2
fi
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

out=$("${envs[@]}" dbus-run-session -- "$realTimeout" 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${SELECTION_ASK_DEBUG:-} ]] && printf '%s\n' "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'ASK DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'ASK DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
if grep -E 'WARN.*(SelectionAsk|AssistantHandoff)\.qml' <<<"$out" | sed "s#$T#T#g"; then bad "the services have warnings"; fi

# The text is in no log and in no file but the stub's own
rm -rf -- "$T/selection"/*
if grep -qE 'MARKER' <<<"$out" || grep -rqE 'MARKER' "$home" "$T/run"; then bad "the selected text is in a log or a file"
else ok "the selected text is in no log and no file"; fi
[[ -z $(find "$T" "$here" -name pwned) ]] && ok "nothing in the text was run" || bad "the text was run"

# The script on its own
script="$II/scripts/caelestia4/selection.sh"
run() { "${envs[@]}" bash "$script" "$@" > "$T/got" 2> "$T/err"; rc=$?; }
is() { # is EXIT BYTES WHAT
  if [[ $rc -eq $1 && $(stat -c %s "$T/got") -eq $2 && ! -s $T/err ]]; then ok "selection.sh: $3"
  else bad "selection.sh: $3 (exit $rc, $(stat -c %s "$T/got") bytes, stderr: $(<"$T/err"))"; fi
}
printf 'text/plain\n' > "$T/selection/types"
head -c 5000000 /dev/zero | tr '\0' 'a' > "$T/selection/text"
run 4004; is 0 4004 "no more than the limit of 5 MB"
printf 'é%.0s' {1..10} > "$T/selection/text"
run 5; is 0 5 "the limit counts bytes"
run 20; is 0 20 "a text of exactly the limit"
printf 'MARKER' > "$T/selection/text"; : > "$T/selection/fail"
run 100; is 1 0 "a failed read: exit 1, and wl-paste's own words are not passed on"
rm "$T/selection/fail"
for args in "" "0" "-1" "12x" "5 5" '$(id)'; do
  : > "$T/selection/calls"
  # shellcheck disable=SC2086 # as separate arguments
  run $args
  [[ -s $T/selection/calls ]] && bad "selection.sh reads with the limit '$args'"
  is 2 0 "the limit '$args' is refused, nothing is read"
done
: > "$T/selection/types"; run 100; is 3 0 "nothing selected: exit 3"
printf 'STRING\nx-kde-passwordManagerHint\n' > "$T/selection/types"; run 100; is 4 0 "a password: exit 4"
# No wl-paste at all: an error, not "nothing selected"
mkdir "$T/bin"; ln -s "$(command -v bash)" "$T/bin/bash"; ln -s "$realTimeout" "$T/bin/timeout"
env -i PATH="$T/bin" bash "$script" 100 > "$T/got" 2> "$T/err"; rc=$?; is 1 0 "without wl-clipboard: exit 1"

if [[ $fail -eq 0 ]]; then echo "selection-ask tests: OK"; echo "SMOKE OK"; else echo "selection-ask tests: FAILED"; fi
exit $fail
