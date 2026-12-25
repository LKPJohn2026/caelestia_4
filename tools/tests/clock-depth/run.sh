#!/usr/bin/env bash
# caelestia4: the desktop clock behind the wallpaper's subject (background.depth), with the shell's real background (its
# wallpaper renderer, transition, parallax, both kinds of clock) on the screen of a private headless sway, drawn by
# OpenGL in software. shell.qml works it step by step and saves pictures of it; check.py looks at their pixels:
#   - where the mask is, the clock is gone and the wallpaper is as without a clock, also around the text with a soft edge;
#     beside it the clock is there; about half of it at a mask of a half; and all of that in the right place on a cropped
#     wallpaper, after the parallax has moved it, and after the clock was moved
#   - the clock is whole when the subject would hide too much of it, a digit of its time or next to nothing, on a locked
#     screen, with a video, for a wallpaper that is left out, and through a wallpaper transition; while it is dragged
#     nothing changes
#   - the colour of the text is chosen for the part that is seen
#   - services/SubjectCut.qml: what the script is given, when, and what is said of each ending; and Nexus' page of the
#     clock: turned on without the model it asks, stays off when that is refused or fails, and nothing but that question
#     starts a download
# subject-cut.py and its wrapper are stand-ins that write down how they were called (tools/tests/subject-cut has the
# real one); the masks are made by check.py.
#
# Isolation: a temporary copy of the shell, env -i, a made-up HOME and runtime directory, a private D-Bus, stubs for the
# commands. Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed. CLOCK_DEPTH_OUT=DIR keeps the pictures,
# CLOCK_DEPTH_LIMIT is for how many seconds it may run.
# Usage: tools/tests/clock-depth/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs sway dbus-run-session timeout python3; do
  command -v "$tool" >/dev/null || { echo "clock-depth: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir && -e $plugin/Caelestia4/Native/qmldir ]] ||
  { echo "clock-depth: no Caelestia plugin or native module in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-clock-depth.XXXXXX) || exit 2
sway_pid=""
cleanup() { [[ -z $sway_pid ]] || kill "$sway_pid" 2>/dev/null; wait 2>/dev/null; rm -rf -- "$T"; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
shell="$T/shell" home="$T/home"
mkdir -p "$T"/{run,bin,pics,out} "$home"/{.config/{caelestia,illogical-impulse},.local/state,.cache/caelestia4/subject,.local/share}
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
cp "$here/shell.qml" "$shell/shell.qml"

# The two scripts: each writes its arguments on a line and ends as the file beside the log says. The first also brings
# the index, once there is one to bring
s=$shell/scripts/caelestia4
cat >"$s/subject-cut-venv.sh" <<EOF
#!/usr/bin/env bash
(IFS='|'; echo "cut|\$*" >>"$T/calls")
[[ \$(cat "$T/cut.exit") -ne 0 || ! -e "$T/index.next" ]] || mv "$T/index.next" "$home/.cache/caelestia4/subject/index.json"
exit "\$(cat "$T/cut.exit")"
EOF
cat >"$s/subject-cut.py" <<EOF
import sys
open("$T/calls", "a").write("model|" + "|".join(sys.argv[1:]) + "\n")
sys.exit(int(open("$T/model.exit").read()))
EOF
chmod +x "$s/subject-cut-venv.sh"
echo 4 >"$T/cut.exit"; echo 4 >"$T/model.exit"; : >"$T/calls"
# What the shell starts on its way: commands that do nothing. pgrep says that mpvpaper runs, for the video
for cmd in nmcli bluetoothctl notify-send hyprctl systemctl loginctl playerctl cava pkill mpvpaper matugen ddcutil brightnessctl wpctl; do
  printf '#!/bin/sh\nexit 0\n' >"$T/bin/$cmd"; chmod +x "$T/bin/$cmd"
done
printf '#!/bin/sh\necho 1\n' >"$T/bin/pgrep"; chmod +x "$T/bin/pgrep"

python3 -I "$here/check.py" make "$T" || exit 2
clean=(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state"
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run")
# (tiled, Nexus' window would cover the background, and a window nobody sees is never told to draw)
echo 'for_window [title=".*"] floating enable' >"$T/sway.conf"
"${clean[@]}" WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
  sway -c "$T/sway.conf" >"$T/sway.log" 2>&1 &
sway_pid=$!
wl=""
for _ in {1..300}; do
  for f in "$T/run"/wayland-*; do [[ -S $f ]] && wl=${f##*/}; done
  [[ -z $wl ]] || break
  sleep .1
done
[[ -n $wl ]] || { echo "clock-depth: headless sway failed to start"; tail -5 "$T/sway.log"; exit 2; }

"${clean[@]}" WAYLAND_DISPLAY="$wl" QT_QPA_PLATFORM=wayland QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  DEPTH_DIR="$T" dbus-run-session -- timeout "${CLOCK_DEPTH_LIMIT:-150}" qs -p "$shell" --no-color >"$T/log" 2>&1
status=$?
[[ -z ${CLOCK_DEPTH_OUT:-} ]] || cp -R "$T/out/." "$T/log" "$T/calls" "$CLOCK_DEPTH_OUT"
fail=0
grep -E "PASS |FAIL " "$T/log" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'DEPTH DONE fails=0' "$T/log"; then
  fail=1
  grep -q 'DEPTH DONE' "$T/log" || { echo "FAIL: the run did not finish (qs exit $status)"; grep 'step:' "$T/log" | tail -1; }
  grep -E 'ERROR|caused by|is not a type|rror:' "$T/log" | sed "s#$T#T#g" | sort -u | tail -15
fi
python3 -I "$here/check.py" read "$T" || fail=1
if grep -E '(WARN|ERROR).*(SubjectCut|SubjectMask|ClockBehindSubject|DesktopClock|ClockWidget|ClockWidgetPage|AbstractBackgroundWidget|WallpaperImpl|Background|Wallpaper)\.qml' "$T/log" |
  sed "s#$T#T#g" | sort -u | sed -n 1,20p | grep .; then
  echo "FAIL: a file under test warns"; fail=1
else echo "ok: no warning from the files under test"; fi
[[ $fail -eq 0 ]] && echo "SMOKE OK" || exit 1
