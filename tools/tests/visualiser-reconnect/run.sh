#!/usr/bin/env bash
# caelestia4: the plugin's sound visualiser (AudioCollector) comes back after PipeWire was restarted or crashed. The real
# plugin runs offscreen against a PipeWire of the test's own, in a runtime folder of its own, which knows no sound device
# (pipewire.conf); pw-cli tells whether the visualiser's stream is there.
# Usage: tools/tests/visualiser-reconnect/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for tool in qs pipewire pw-cli timeout; do
  command -v "$tool" >/dev/null || { echo "visualiser-reconnect: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "visualiser-reconnect: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-vis.XXXXXX") || exit 2
mkdir -p "$T"/{home,run,shell}; chmod 700 "$T/run"
cp "$here/shell.qml" "$T/shell/"
fails=0 pw="" shell=""
trap 'kill -9 $pw $shell 2>/dev/null; rm -rf -- "$T"' EXIT
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
# An array, not a function: with & a function would be a shell of its own, and its number not the program's
run=(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen
  QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1)
# Up to 30 s for something that takes one or two
wait_for() { for _ in {1..300}; do "$@" && return 0; sleep .1; done; return 1; }
answers() { "${run[@]}" timeout 10 pw-cli info 0 >/dev/null 2>&1; }
stream() { grep -q 'node.name = "caelestia-shell"' <<<"$("${run[@]}" timeout 10 pw-cli ls Node 2>/dev/null)"; }
no_stream() { ! stream; }
lingers() { grep -q 'node.linger = "true"' <<<"$("${run[@]}" timeout 10 pw-cli info caelestia-shell 2>/dev/null)"; }
start_pipewire() { "${run[@]}" pipewire -c "$here/pipewire.conf" >> "$T/pipewire.log" 2>&1 & pw=$!; wait_for answers; }
crash_pipewire() { kill -9 "$pw"; wait "$pw" 2>/dev/null; pw=""; }
ipc() { "${run[@]}" timeout 60 qs -p "$T/shell" ipc call visualiser "$1" >/dev/null 2>&1; }

check "the test's own PipeWire starts" start_pipewire
"${run[@]}" timeout 200 qs -p "$T/shell" --no-color > "$T/shell.log" 2>&1 & shell=$!
check "the visualiser listens" 'wait_for stream'
# WirePlumber (not part of this test) ends a stream that doesn't ask for this with an error while there is no output
check "and asks to be kept while there is no output" lingers
crash_pipewire
check "PipeWire is started again" start_pipewire
check "and the visualiser listens again" 'wait_for stream'
crash_pipewire
start_pipewire
check "a second time too" 'wait_for stream'
check "each time it says so once" '[[ $(grep -c "lost PipeWire" "$T/shell.log") -eq 2 ]]'
ipc turnOff
check "nothing shows it any more: it lets go" 'wait_for no_stream'
ipc turnOn
check "shown again: it listens" 'wait_for stream'
crash_pipewire
wait_for eval '[[ $(grep -c "lost PipeWire" "$T/shell.log") -eq 3 ]]'
check "hidden while PipeWire is away: the shell goes on" 'ipc turnOff && wait_for grep -q HIDDEN "$T/shell.log" && kill -0 "$shell"'
start_pipewire
ipc turnOn
check "and it listens once it is shown again" 'wait_for stream'

if ((fails > 0)); then
  sed "s#$T#T#g" "$T/shell.log" "$T/pipewire.log" | tail -30
  echo "visualiser-reconnect tests: FAILED"; exit 1
fi
echo "visualiser-reconnect tests: OK"; echo "SMOKE OK"
