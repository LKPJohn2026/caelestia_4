#!/usr/bin/env bash
# caelestia4: dictation (services/Dictation.qml) run for real in Quickshell without a desktop, against the stub voxtype
# (tools/tests/voxtype-stub) on PATH: off means no process at all; the probe (not installed, daemon down, too old, a
# bad command); the daemon's state from `status --follow`, a recording we did not start, and the follow restarted when
# it ends; the exact `record start` argv and the 0700 folder; the result by T.done (ok, empty, error, garbage, over
# 4 KiB); Voxtype's error message as failDetail, cleaned and cut, never logged; no speech as Voxtype 1.3.2 has it (no
# T.done, the daemon idle again); a hung daemon and the timeout; the daemon stopped while recording; cancel; the longest
# recording ending one nobody stops, one Voxtype stopped on its own and still transcribes waited for, and a stop long
# after the start still read; Voxtype's --file override naming our
# file removed at each end with no transcript (no speech after a daemon restart, daemon down, a cancel while starting
# after `record start` went out), one naming another file left alone; and a cancelled recording's late write never
# taken as the next one's; a reload while recording; no start while Voxtype is busy for someone else (also when the
# follow lags); a start before the probe has answered; the process queue when a job queues another (shell.qml). DictationHost.qml is Dictation.qml made a plain type
# (only its pragma Singleton line and root type changed), so the test can destroy one as a shell reload does. Never
# the real Voxtype, never anything typed or pasted.
# The plan mostly waits, so its two halves (shell.qml) run side by side, each with a stub, home and runtime folder of
# its own.
#
# Isolation: a temporary shell root holding a copy of Dictation.qml with stub Config and Directories singletons
# (stubs/), the offscreen Qt platform (no compositor, no window), env -i, a made-up HOME and runtime directory, a
# private D-Bus session, PATH with the stub first. The temporary folder is under /var/tmp, like acp-loop's.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell. Prints "SMOKE OK" when all passed.
# Usage: tools/tests/dictation-loop/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs python3 dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "dictation-loop: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-dictation-loop.XXXXXX) || exit 2
trap 'pkill -KILL -f "$T/" 2>/dev/null; rm -rf -- "$T"' EXIT
shell="$T/shell"
mkdir -p "$shell/services" "$T/bin"
for half in first second; do
  mkdir -p "$T/$half"/{vox,run} "$T/$half/home"/{.config,.local/state,.cache,.local/share}
  chmod 700 "$T/$half/run"
  : > "$T/$half/vox/argv.log"
done
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/services/Dictation.qml" "$shell/services/"
host="$shell/services/DictationHost.qml"
sed -e '/^pragma Singleton$/d' -e 's/^Singleton {$/Scope {/' "$II/services/Dictation.qml" > "$host"
if grep -q '^pragma Singleton$' "$host" || ! grep -q '^Scope {$' "$host"; then
  echo "dictation-loop: Dictation.qml no longer has the pragma Singleton line and the 'Singleton {' root"; exit 2
fi
cp tools/tests/voxtype-stub/voxtype "$T/bin/voxtype" # in $T, so a process left behind is found by its command line
chmod +x "$T/bin/voxtype"
# Never the real Voxtype (it may be installed and running): the stub is the one any `voxtype` resolves to, and the
# command option names it by its full path
if [[ $(env -i PATH="$T/bin:$PATH" sh -c 'command -v voxtype') != "$T/bin/voxtype" ]]; then
  echo "dictation-loop: the stub voxtype is not first on PATH"; exit 2
fi

run_half() { # run_half first|second: that half of the plan; its output goes to $T/<half>/out, qs's exit status is ours
  local p="$T/$1"
  env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$p/home" XDG_CONFIG_HOME="$p/home/.config" \
    XDG_STATE_HOME="$p/home/.local/state" XDG_CACHE_HOME="$p/home/.cache" XDG_DATA_HOME="$p/home/.local/share" \
    XDG_RUNTIME_DIR="$p/run" VOXSTUB_DIR="$p/vox" VOXSTUB_CMD="$T/bin/voxtype" DICTATION_PART="$1" \
    QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 \
    dbus-run-session -- timeout 300 qs -p "$shell" --no-color > "$p/out" 2>&1
}
declare -A pid
run_half first & pid[first]=$!
run_half second & pid[second]=$!
fail=0 out=""
for half in first second; do
  wait "${pid[$half]}"; status=$?
  got=$(<"$T/$half/out")
  out+="$got"$'\n'
  [[ -n ${DICTATION_LOOP_DEBUG:-} ]] && printf "%s\n" "$got" | sed "s#$T#T#g"
  grep -E "PASS |FAIL |NOTE " <<<"$got" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
  grep -q 'LOOP DONE fails=0' <<<"$got" || fail=1
  if ! grep -q 'LOOP DONE' <<<"$got"; then
    echo "FAIL: the $half half did not finish (qs exit $status)"
    grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$got" | grep -v 'Failed to start IPC server' |
      sed "s#$T#T#g" | tail -15
  fi
done
# Voxtype's own message and the transcripts are never logged
if grep -qF -e 'VOXSTUB-ERROR-MESSAGE' -e 'said something private' -e 'DIRTY-DETAIL' -e 'TRANSCRIPT-MARKER' \
  -e 'LATE-ONE' -e 'HUGE-TRANSCRIPT' <<<"$out"; then
  echo "FAIL: a transcript or Voxtype's message is in the shell's output"; fail=1
else echo "ok: no transcript and no message of Voxtype's in the shell's output"; fi
# Only the message's length is: the stub's ERROR_MESSAGE, and the long one (over 400 characters)
msg=$(sed -n 's/^ERROR_MESSAGE = "\(.*\)"$/\1/p' tools/tests/voxtype-stub/voxtype)
if [[ -n $msg ]] && grep -qF "Voxtype reported a failure (message: ${#msg} chars)" <<<"$out" &&
  grep -qE 'Voxtype reported a failure \(message: [4-9][0-9]{2} chars\)' <<<"$out"; then
  echo "ok: Voxtype's messages are logged by their length only"
else echo "FAIL: no log line with the length of Voxtype's message"; fail=1; fi
# No argument of an output mode that types or pastes, and no setup or config call, ever
if grep -E '"--(type|paste|clipboard|output)|"setup"|"config"' "$T/first/vox/argv.log" "$T/second/vox/argv.log"; then
  echo "FAIL: the stub was called with an output mode, setup or config"; fail=1
else echo "ok: no output mode, setup or config in any call"; fi
# A refused command never reaches a process start (only the missing one of the not-installed step does)
if grep -F 'Process failed to start' <<<"$out" | grep -vF 'QList("voxtype-not-installed-here"'; then
  echo "FAIL: a refused command was started"; fail=1
else echo "ok: no refused command started"; fi
# A binding of the service that fails shows as a warning of its file
if grep -E 'WARN.*Dictation\.qml' <<<"$out" | sed "s#$T#T#g"; then echo "FAIL: Dictation.qml has warnings"; fail=1; fi
# (up to 10 s: they are ending; one that was left would run on)
for _ in {1..100}; do pgrep -f "$T/bin/" >/dev/null || break; sleep 0.1; done
if pgrep -f "$T/bin/" >/dev/null; then
  echo "FAIL: a stub process is left: $(pgrep -a -f "$T/bin/" | sed "s#$T#T#g" | sed -n 1,3p)"; fail=1
else echo "ok: no stub process left"; fi

if [[ $fail -eq 0 ]]; then echo "dictation-loop tests: OK"; echo "SMOKE OK"
else echo "dictation-loop tests: FAILED"; fi
exit $fail
