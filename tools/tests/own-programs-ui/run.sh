#!/usr/bin/env bash
# caelestia4: what the shell shows as its own recording and its own video wallpaper is its own. With only the user's
# recorder, instant replay and player running: no recording (the bar's sign, its pause and stop; the region tool, which
# would stop it instead of starting one) and no video under a see-through desktop. With the shell's beside them: all
# there, and the recording's age is its own, not the older one's.
# The real Recorder adapter, and the process checks of both region selectors and of the Wallpapers adapter, taken out of
# their files as they are, with the real pgrep and ps on real processes (../own-programs/fake.c). The scripts' side is
# tools/tests/own-programs.
# Usage: tools/tests/own-programs-ui/run.sh
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
# A session of its own: pgrep and ps (below) tell of the processes in there only
[[ -n ${C4_OWN_SESSION:-} ]] || C4_OWN_SESSION=1 exec setsid -w "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
II=$here/../../../dots/.config/quickshell/ii
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-own-ui.XXXXXX")
real_pgrep=$(type -P pgrep)
ours() { "$real_pgrep" -s $$ "$@"; }
trap 'ours -x "mpvpaper|gpu-screen-reco|uwsm-app|qs|quickshell" | xargs -r kill -KILL 2>/dev/null; rm -rf -- "${T:?}"' EXIT
fails=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

mkdir -p "$T"/{bin,home/Videos,run,shell/modules/caelestia/adapters}
chmod 700 "$T/run"
cp "$here/shell.qml" "$T/shell/"
cp -R "$II/scripts" "$T/shell/"
cp "$II/modules/caelestia/adapters/Recorder.qml" "$T/shell/modules/caelestia/adapters/"
# block FILE ID: the Process with that id, as it is in the file
block() {
  awk -v id="id: $2" '/^ *Process \{$/ { s = ""; on = 1; match($0, /^ */); close_at = sprintf("%" RLENGTH "s}", "") }
    on { s = s $0 "\n" } index($0, id) { mine = 1 } on && $0 == close_at { if (mine) { printf "%s", s; exit } on = 0 }' "$II/$1"
}
# wrap NAME ID PROPERTY FILE: that block in a type of its own, with what it refers to; PROPERTY is what it finds out
wrap() {
  local body; body=$(block "$4" "$2")
  [[ -n $body ]] || { echo "FAIL: no Process $2 in $4"; exit 1; }
  cat >"$T/shell/$1.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property bool isRecording: false
    property bool isVideo: true
    property bool preparationDone: false
    property bool recordingShouldStop: false
    property bool videoPlaying: false
    property QtObject screenshotProc: QtObject { property bool running: false }
    signal answered(yes: bool)

    function look(): void {
        isRecording = true; // the region selector's runs by this
        $2.running = true;
    }

$body

    Connections {
        target: $2
        function onExited(): void { Qt.callLater(() => root.answered(root.$3)); }
    }
}
QML
}
wrap RegionCaelestia checkRecordingProc recordingShouldStop modules/caelestia/regionSelector/RegionSelection.qml
wrap RegionEnd4 checkRecordingProc recordingShouldStop modules/ii/regionSelector/RegionSelection.qml
wrap Players mpvpaperCheck videoPlaying modules/caelestia/adapters/Wallpapers.qml

cc -O1 -Wall -o "$T/bin/mpvpaper" "$here/../own-programs/fake.c" || { echo "FAIL: cc couldn't build the stand-in"; exit 1; }
cp "$T/bin/mpvpaper" "$T/bin/gpu-screen-recorder"
printf '#!/bin/bash\nexec "%s" -s %s "$@"\n' "$real_pgrep" $$ >"$T/bin/pgrep"; chmod +x "$T/bin/pgrep"
me=$(id -un) real_qs=$(type -P qs)
run() { env -i PATH="$T/bin:$PATH" USER="$me" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" FAKE_LOG="$T/signals" \
  QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 "$@"; }
start() { # start ID PROGRAM ARG...: and wait until it is there
  (run FAKE_ID="$1" "$T/bin/$2" "${@:3}" </dev/null >/dev/null 2>&1 &)
  for _ in {1..200}; do grep -qxF "START $1" "$T/signals" 2>/dev/null && return; sleep .05; done
  echo "FAIL: $1 didn't start"; fails=$((fails + 1))
}
# ask N: the shell looks once more; its answers in "$T/N"
ask() {
  run "$real_qs" -p "$T/shell" ipc call test look "$1" >/dev/null 2>&1
  for _ in {1..400}; do grep -q "ANSWERS $1 " "$T/log" && break; sleep .05; done
  sed -n "s/^.*ANSWERS $1 //p" "$T/log" | tail -n 1 >"$T/$1"
  echo "   $1: $(<"$T/$1")"
}
says() { grep -qw -- "$2" "$T/$1"; }

start their-recording gpu-screen-recorder -w screen -f 60 -o "$T/home/Videos/holiday.mp4"
start their-replay gpu-screen-recorder -w screen -c mp4 -r 60 -o "$T/home/Videos"
start their-player mpvpaper -o "no-audio loop" C-3 "$T/home/rain.mp4"
# The shell's own as switchwall.sh starts it. One that is still starting draws nothing yet: the desktop stays as it is
video_opts="no-audio loop hwdec=auto scale=bilinear interpolation=no video-sync=display-resample panscan=1.0 video-scale-x=1.0 video-scale-y=1.0 video-align-x=0.5 video-align-y=0.5 load-scripts=no"
video_opts+=" input-ipc-server=$T/run/caelestia4-mpvpaper-A-1.sock"
printf '#!/bin/bash\nwhile :; do sleep 1; done\n' >"$T/bin/uwsm-app"; chmod +x "$T/bin/uwsm-app"
(run uwsm-app -s b -- mpvpaper -o "$video_opts" A-1 "$T/home/rain.mp4" </dev/null >/dev/null 2>&1 &)
run timeout 90 "$real_qs" -p "$T/shell" --no-color >"$T/log" 2>&1 &
for _ in {1..400}; do grep -q "TEST UP" "$T/log" && break; sleep .05; done
check "the shell is up" 'grep -q "TEST UP" "$T/log"'

ask theirs
check "the user's own recorder is no recording of the shell's" 'says theirs recorder=false'
check "the region tool doesn't take it for one to stop" 'says theirs region=false'
check "nor does end-4's" 'says theirs region-end4=false'
check "neither the user's own player nor one that is still starting is the wallpaper" 'says theirs players=false'

# Until theirs is clearly older than the shell's will be when it is asked about
age() { ps -o etimes= -p "$(ours -x gpu-screen-reco | head -n 1)" | tr -d ' '; }
while [[ $(age) -lt 12 ]]; do sleep .2; done
older=$(age)
start recording gpu-screen-recorder -w A-1 -f 60 -o "$T/home/Videos/recording_2027-01-01_10.00.00.mp4"
start player mpvpaper -o "$video_opts" A-1 "$T/home/rain.mp4"
ask both
check "the shell's own recording shows" 'says both recorder=true'
check "the region tool stops it" 'says both region=true'
check "and end-4's does" 'says both region-end4=true'
check "the shell's own player is the wallpaper" 'says both players=true'
# (the adapter finds the age out a moment after, and then counts on by the second)
elapsed=$(sed -n 's/^.*both .*elapsed=\([0-9]*\).*/\1/p' "$T/log" | tail -n 1)
check "its age is its own ($elapsed s; theirs: $older s or more)" '[[ -n $elapsed && $elapsed -lt $older ]]'
check "no warnings" '! grep -E "WARN.*(Recorder|Region|Players|shell\.qml)|ERROR|TypeError|ReferenceError" "$T/log"'

[[ $fails -eq 0 ]] && echo "SMOKE OK" || { tail -n 20 "$T/log"; echo "$fails failed"; exit 1; }
