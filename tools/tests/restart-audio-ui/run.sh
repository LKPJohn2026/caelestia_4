#!/usr/bin/env bash
# caelestia4: Restart sound as the shell does it, offscreen: the real SoundRestart.qml, Audio.qml and BackgroundMute.qml, with
# the real restart-audio.sh and a real PipeWire of the test's own (pipewire.conf: an output, a microphone and three
# streams, in a runtime folder of its own). systemctl is a stub that restarts that PipeWire, each time in the way
# shell.qml expects next. Checked: the message for each way it can end, that games muted in the background are unmuted
# before and muted again after, that a stream the user muted is left alone, that an output that comes back isn't called a
# new one, and that neither "Dummy Output" nor the first of several devices is taken for the one that was there.
# Usage: tools/tests/restart-audio-ui/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
II=$here/../../../dots/.config/quickshell/ii
for tool in qs pipewire pw-cli pw-dump pw-metadata jq timeout; do
  command -v "$tool" >/dev/null || { echo "restart-audio-ui: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "restart-audio-ui: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-sound.XXXXXX") || exit 2
trap '[[ ! -e $T/pid ]] || kill -9 "$(<"$T/pid")" 2>/dev/null; rm -rf -- "$T"' EXIT
mkdir -p "$T"/{bin,home,run} "$T/shell/modules/caelestia/adapters" "$T/shell/modules/common/functions" "$T/shell/scripts/caelestia4"
chmod 700 "$T/run"
cp -R "$here/stubs/." "$T/shell/"
cp "$here/shell.qml" "$T/shell/"
cp "$II/modules/caelestia/BackgroundMute.qml" "$T/shell/modules/caelestia/"
cp "$II"/modules/caelestia/adapters/{SoundRestart.qml,Audio.qml,games.js} "$T/shell/modules/caelestia/adapters/"
cp "$II/modules/common/functions/untrusted.js" "$T/shell/modules/common/functions/"
cp "$II/scripts/caelestia4/restart-audio.sh" "$T/shell/scripts/caelestia4/"

# up OUTPUTS: this PipeWire, with these outputs and the first of them as the default one, and a microphone. ("": neither)
cat >"$T/bin/up" <<'STUB'
#!/usr/bin/env bash
[[ ! -e $T/pid ]] || kill -9 "$(<"$T/pid")" 2>/dev/null
# Until it is really gone, and its locks with it: the next one doesn't start beside it
for lock in "$XDG_RUNTIME_DIR"/pipewire-0*.lock; do [[ ! -e $lock ]] || flock -w 20 "$lock" true; done
while IFS= read -r line; do
  case $line in
    '#'*) ;;
    *OUTPUT*) for o in $1; do printf '%s\n' "${line//OUTPUT/$o}"; done ;;
    *INPUT*) [[ -z $1 ]] || printf '%s\n' "${line//INPUT/mic}" ;;
    *) printf '%s\n' "$line" ;;
  esac
done <"$HERE/pipewire.conf" >"$T/pipewire.conf"
setsid pipewire -c "$T/pipewire.conf" >>"$T/pipewire.log" 2>&1 </dev/null &
echo $! >"$T/pid"
for _ in {1..300}; do timeout 10 pw-cli info 0 >/dev/null 2>&1 && break; sleep .1; done
[[ -z $1 ]] || default sink "${1%% *}"
STUB
# default sink|source NAME: makes it the default one, as WirePlumber does
cat >"$T/bin/default" <<'STUB'
#!/usr/bin/env bash
exec pw-metadata 0 "default.audio.$1" "{ \"name\": \"$2\" }" Spa:String:JSON >/dev/null
STUB
cat >"$T/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
muted() { pw-dump | jq -r '[.[] | select(.info.props."media.class"? == "Stream/Output/Audio") |
  "\(.info.props."node.name")=\(.info.params.Props[0].mute)"] | sort | join(" ")'; }
n=$(cat "$T/n" 2>/dev/null || echo 1)
case "$*" in
  *LoadState*) if [[ $n -eq 3 ]]; then echo 4 >"$T/n"; echo not-found; else echo loaded; fi ;;
  *" restart "*)
    echo "$n: $(muted)" >>"$T/asked"
    echo $((n + 1)) >"$T/n"
    case $n in
      # back with two streams muted, as WirePlumber does it: "game" was muted by the shell, "voice" by the user
      1) up out; default source mic; for s in game voice; do pw-cli set-param "$s" Props '{ mute: true }' >/dev/null; done ;;
      2) exit 1 ;;
      4) up "auto_null hdmi out" ;; # "Dummy Output" first: shell.qml says when the devices are found
      5) up auto_null ;;
      6) up "" ;;
      7) up other ;;
    esac ;;
esac
STUB
chmod +x "$T"/bin/*
run=(env -i T="$T" HERE="$here" PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen
  QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1)

"${run[@]}" up out
"${run[@]}" default source mic
fail=0
"${run[@]}" timeout 90 qs -p "$T/shell" --no-color >"$T/log" 2>&1; status=$?
grep -E "PASS |FAIL " "$T/log" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /'
if ! grep -q 'SOUND DONE fails=0' "$T/log"; then
  fail=1
  grep -q 'SOUND DONE' "$T/log" || echo "FAIL: the run did not finish (qs exit $status)"
  sed "s#$T#T#g" "$T/log" "$T/pipewire.log" "$T/asked" | tail -40
fi
if grep -E '(WARN|ERROR).*(SoundRestart|BackgroundMute|Audio)\.qml' "$T/log" | sed "s#$T#T#g" | grep .; then
  echo "FAIL: one of the three files warns"; fail=1
fi
first=$(head -1 "$T/asked" 2>/dev/null)
if [[ $first == "1: game=false music=false voice=true" ]]; then echo "ok: the game muted by the shell is unmuted before the restart, the stream the user muted isn't"
else echo "FAIL: at the first restart: '$first'"; fail=1; fi
if [[ $(grep -c '^1:' "$T/asked") -eq 1 ]]; then echo "ok: asked twice, restarted once"; else echo "FAIL: restarted more than once"; fail=1; fi

if [[ $fail -eq 0 ]]; then echo "restart-audio-ui tests: OK"; echo "SMOKE OK"; else echo "restart-audio-ui tests: FAILED"; fi
exit $fail
