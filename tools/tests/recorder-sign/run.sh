#!/usr/bin/env bash
# caelestia4: the bar's recording sign. The real Recorder adapter hears of a recording however it was started (record.sh
# tells it over IPC), finds one that already runs when the shell starts, follows pause and stop, and looks for nothing
# while idle. The real record.sh tells it. pgrep, ps and the recorder are stubs.
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
II=$here/../../../dots/.config/quickshell/ii
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-recorder.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T"/{bin,home,shell/modules/caelestia/adapters}
cp -R "$II/scripts" "$T/shell/"
cp "$here/shell.qml" "$T/shell/"
cp "$II/modules/caelestia/adapters/Recorder.qml" "$T/shell/modules/caelestia/adapters/"
fails=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
stub pgrep 'echo x >> "$XDG_RUNTIME_DIR/looked"; [[ -e $XDG_RUNTIME_DIR/recording ]] && echo 1'
# The age alone, or with the command lines, as it is asked (which recording is the shell's: tools/tests/own-programs-ui)
stub ps 'case "$*" in *args*) echo "   3725 /usr/bin/gpu-screen-recorder -w region -f 60 -o /v/recording_2027-01-01_10.00.00.mp4"
  echo "9999 bash gpu-screen-recorder" ;; *) echo "   3725" ;; esac'
real_qs=$(command -v qs)

run() { # run <case> <command...>: with that case's runtime folder
  local r=$T/$1; shift; mkdir -p "$r"; chmod 700 "$r"
  env -i PATH="$T/bin:$PATH" USER=me LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$r" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 "$@"
}
up() { run "$1" timeout 60 "$real_qs" -p "$T/shell" --no-color > "$T/$1.log" 2>&1 & }
wait_for() { for _ in {1..200}; do grep -q -- "$2" "$T/$1.log" 2>/dev/null && return 0; sleep .05; done; return 1; }
looked() { wc -l < "$T/$1/looked"; }

mkdir -p "$T/late" "$T/early"; touch "$T/early/recording"
up late; late=$!; up early; early=$!
check "minutes and hours" 'wait_for late "UP 0:00 1:05 1:02:05"'
check "one that already runs is found when the shell starts" 'wait_for early "STATE running=true"'
check "with the time it has run" 'wait_for early "CLOCK 1:02:0"'
sleep 2.5
check "nothing is looked for while idle" '[[ $(looked late) -eq 1 ]]'
touch "$T/late/recording"
run late "$real_qs" -p "$T/shell" ipc call recorder check >/dev/null 2>&1
check "one started elsewhere shows once the shell is told" 'wait_for late "STATE running=true paused=false"'
touch "$T/late/caelestia4-recording-paused"
check "paused" 'wait_for late "STATE running=true paused=true"'
rm -f -- "$T/late/caelestia4-recording-paused" "$T/late/recording"
check "and gone when it ends" 'wait_for late "STATE running=false paused=false"'
kill "$late" "$early" 2>/dev/null; wait 2>/dev/null
check "no warnings from the adapter" '! grep -E "WARN.*Recorder|ERROR" "$T"/late.log "$T"/early.log'

# record.sh, on stubs of all it starts
stub qs 'echo "$*" >> "$XDG_RUNTIME_DIR/told"'
stub hyprctl 'echo "[{\"name\": \"A\", \"focused\": true, \"refreshRate\": 60}]"'
stub uwsm-app '[[ -z "${SLOW:-}" ]] || sleep "$SLOW"; [[ -n "${WILL_FAIL:-}" ]] || touch "$XDG_RUNTIME_DIR/recording"'
stub notify-send 'echo "$*" >> "$XDG_RUNTIME_DIR/said"'
stub xdg-user-dir 'echo "$HOME/Videos"'
run script "$II/scripts/videos/record.sh" --fullscreen
run failed WILL_FAIL=1 "$II/scripts/videos/record.sh" --fullscreen
run slow SLOW=2.5 "$II/scripts/videos/record.sh" --fullscreen
for _ in {1..200}; do [[ -e $T/slow/told ]] && grep -q "Recording the screen" "$T/slow/said" && break; sleep .05; done
sleep .3
check "record.sh tells the shell" '[[ $(<"$T/script/told") == "-c ii ipc call recorder check" ]]'
check "also of one that takes its time to start" '[[ -e $T/slow/told ]] && grep -q "Recording the screen" "$T/slow/said"'
check "but not of a recording that didn't start" '[[ ! -e $T/failed/told ]] && grep -q "record the screen" "$T/failed/said"'

[[ $fails -eq 0 ]] && echo "SMOKE OK" || { cat "$T"/*.log; echo "$fails failed"; exit 1; }
