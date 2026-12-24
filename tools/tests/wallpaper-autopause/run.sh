#!/usr/bin/env bash
# caelestia4: the video wallpaper's auto-pause (upstream 795e4350, on mpvpaper here). Checks
# scripts/caelestia4/wallpaper-pause.sh against fake mpv IPC sockets (socat stubbed: it logs which socket got what):
#  1. `auto <monitor> on` pauses that monitor's mpvpaper only and leaves its .autopaused marker; `off` clears the
#     marker and plays it again
#  2. `off` leaves a video the "wallpaper playing" toggle paused alone (no play sent)
#  3. the toggle's `play` skips an auto-paused monitor; its `pause` reaches every monitor
#  4. a bad monitor name (empty, or with a /) or state is refused, and nothing is sent or written
#  5. switchwall.sh's video_opts_for starts a new mpvpaper paused on an auto-paused monitor (and only there)
#  6. `auto on` whose mpvpaper's socket turns up only after the call began still sends the pause; with no socket it
#     gives up (bounded wait) and sends nothing
#  7. static: the Wallpapers adapter drives `auto` per screen from Hypr.wallpaperCovered and
#     GlobalStates.screenLocked (with `import qs`), skips the coverage (not the lock) with
#     background.videoPauseWhenCovered off, re-sends when mpvpaper turns up, and Hypr's helper counts
#     fullscreen 2 only
#  8. static: a video's path never becomes the adapter's still (actualCurrent): only a picture's path, or the video's
#     first frame (videoStill), so the lock screen and the Nexus hero draw a picture, not a failed .mp4
# A temporary runtime and state dir and a PATH of stubs and a few real tools; no mpvpaper, Hyprland or shell is reached.
# Usage: tools/tests/wallpaper-autopause/run.sh
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
ii="$repo/dots/.config/quickshell/ii"
script="$ii/scripts/caelestia4/wallpaper-pause.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

bin="$tmp/bin" run="$tmp/run" state="$tmp/state" log="$tmp/socat.log"
mkdir -p "$bin" "$run" "$state"
for t in bash sh cat mkdir dirname rm sleep; do
  p=$(command -v "$t") || { echo "FAIL: $t is needed"; exit 1; }
  ln -s "$p" "$bin/$t"
done
# socat - UNIX-CONNECT:<sock>: log "<sock basename> <pause value>"
cat >"$bin/socat" <<STUB
#!/bin/bash
sock="\${*: -1}"; sock="\${sock#UNIX-CONNECT:}"; read -r line
v="\${line##*\"pause\",}"; echo "\${sock##*/} \${v%%]*}" >>"$log"
STUB
chmod +x "$bin/socat"
# real sockets, so the script's -S test passes
python3 -I -c 'import socket,sys
for p in sys.argv[1:]:
    socket.socket(socket.AF_UNIX).bind(p)' "$run/caelestia4-mpvpaper-A-1.sock" "$run/caelestia4-mpvpaper-B-2.sock"

wp() { env -i PATH="$bin" HOME="$tmp" XDG_RUNTIME_DIR="$run" XDG_STATE_HOME="$state" bash "$script" "$@"; }
sent() { sort "$log" 2>/dev/null | tr '\n' ';'; }

# 1.
: >"$log"; wp auto A-1 on
[[ "$(sent)" == "caelestia4-mpvpaper-A-1.sock true;" ]] && ok "auto on pauses that monitor only" || bad "auto on sent: $(sent)"
[[ -e "$run/caelestia4-mpvpaper-A-1.autopaused" ]] && ok "auto on leaves the marker" || bad "no marker"
: >"$log"; wp auto A-1 off
[[ "$(sent)" == "caelestia4-mpvpaper-A-1.sock false;" ]] && ok "auto off plays it again" || bad "auto off sent: $(sent)"
[[ ! -e "$run/caelestia4-mpvpaper-A-1.autopaused" ]] && ok "auto off clears the marker" || bad "marker left"

# 2.
wp pause; wp auto A-1 on; : >"$log"; wp auto A-1 off
[[ -z "$(sent)" ]] && ok "auto off leaves a toggle-paused video paused" || bad "auto off sent $(sent) while paused by the toggle"

# 3.
wp auto A-1 on; : >"$log"; wp play
[[ "$(sent)" == "caelestia4-mpvpaper-B-2.sock false;" ]] && ok "play skips the auto-paused monitor" || bad "play sent: $(sent)"
: >"$log"; wp pause
[[ "$(sent)" == "caelestia4-mpvpaper-A-1.sock true;caelestia4-mpvpaper-B-2.sock true;" ]] && ok "pause reaches every monitor" || bad "pause sent: $(sent)"
wp play; wp auto A-1 off

# 4.
: >"$log"
for args in "auto" "auto A-1" "auto A-1 maybe" "auto ../x on" "auto a/b off"; do
  code=0; read -ra a <<<"$args"; wp "${a[@]}" 2>/dev/null || code=$?
  [[ $code -eq 2 ]] || bad "'$args' exit $code, not 2"
done
extra=$(find "$run" -mindepth 1 ! -name '*.sock')
[[ -z "$(sent)" && -z "$extra" ]] && ok "bad arguments are refused, nothing sent or written" || bad "bad arguments: sent $(sent), $extra"

# 5.
fn=$(sed -n '/^video_opts_for() {/,/^}/p' "$ii/scripts/colors/switchwall.sh")
[[ -n "$fn" ]] || bad "no video_opts_for in switchwall.sh"
opts() { env -i PATH="$bin" HOME="$tmp" XDG_RUNTIME_DIR="$run" XDG_STATE_HOME="$state" VIDEO_OPTS=base bash -c "$fn"'
video_opts_for "$1"' _ "$1"; }
: >"$run/caelestia4-mpvpaper-A-1.autopaused"
[[ "$(opts A-1)" == *pause=yes* ]] && ok "a new mpvpaper starts paused on an auto-paused monitor" || bad "A-1 opts: $(opts A-1)"
[[ "$(opts B-2)" != *pause=yes* ]] && ok "and not on another" || bad "B-2 opts: $(opts B-2)"
rm -f -- "$run/caelestia4-mpvpaper-A-1.autopaused"
grep -q 'caelestia4-mpvpaper-\\$monitor.autopaused' "$ii/scripts/colors/switchwall.sh" \
  && ok "the login restore script checks the marker too" || bad "the restore script ignores the marker"

# 6.
: >"$log"; wp auto C-3 on & pid=$!
sleep 0.4
python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$run/caelestia4-mpvpaper-C-3.sock"
wait "$pid"
[[ "$(sent)" == "caelestia4-mpvpaper-C-3.sock true;" ]] && ok "a socket that turns up late still gets the pause" || bad "late socket sent: $(sent)"
wp auto C-3 off; rm -f -- "$run/caelestia4-mpvpaper-C-3.sock"
# Bounded by the sleeping it asks for: on the clock, a busy machine makes the same wait longer
real_sleep=$(readlink "$bin/sleep"); rm -f -- "$bin/sleep"
printf '#!/bin/bash\necho "$1" >>"%s"\nexec "%s" "$1"\n' "$tmp/slept" "$real_sleep" >"$bin/sleep"; chmod +x "$bin/sleep"
: >"$log"; : >"$tmp/slept"; start=$SECONDS; wp auto D-4 on
slept=$(awk '{ s += $1 } END { print s + 0 }' "$tmp/slept")
if [[ -z "$(sent)" && $((SECONDS - start)) -le 20 ]] && awk -v s="$slept" 'BEGIN { exit !(s > 0 && s <= 6) }'; then
  ok "no socket: a bounded wait, nothing sent"
else bad "no socket: sent $(sent) after $slept s of waiting, $((SECONDS - start)) s in all"; fi
rm -f -- "$run/caelestia4-mpvpaper-D-4.autopaused"

# 7.
w="$ii/modules/caelestia/adapters/Wallpapers.qml" h="$ii/modules/caelestia/adapters/Hypr.qml"
grep -q '\[root.pauseScript, "auto", modelData.name, covered ? "on" : "off"\]' "$w" && ok "the adapter calls auto per screen" || bad "the adapter doesn't call auto"
grep -q 'Hypr.wallpaperCovered(Hypr.monitorFor(modelData))' "$w" && grep -q 'E4Q.GlobalStates.screenLocked' "$w" \
  && grep -qE '^import qs as E4Q' "$w" && ok "covered: the monitor's windows hide it (Hypr.wallpaperCovered) or locked (qs imported)" || bad "the adapter's covered rule changed"
# background.videoPauseWhenCovered off: windows no longer pause it, the shell's lock still does (the lock is checked
# first, the setting before the coverage)
cov=$(sed -n '/readonly property bool covered: {/,/^            }/p' "$w")
lockAt=$(grep -n 'E4Q.GlobalStates.screenLocked' <<<"$cov" | cut -d: -f1)
gateAt=$(grep -n 'if (E4C.Config.options.background.videoPauseWhenCovered === false)' <<<"$cov" | cut -d: -f1)
hyprAt=$(grep -n 'return Hypr.wallpaperCovered' <<<"$cov" | cut -d: -f1)
[[ -n $lockAt && -n $gateAt && -n $hyprAt ]] && ((lockAt < gateAt && gateAt < hyprAt)) \
  && grep -q 'return false;' <<<"$(grep -A1 'videoPauseWhenCovered === false' <<<"$cov")" \
  && grep -q 'property bool videoPauseWhenCovered: true' "$ii/modules/common/Config.qml" \
  && ok "Pause a video under windows: off skips the coverage, the lock still pauses, on by default" \
  || bad "the videoPauseWhenCovered gate is missing or out of order"
grep -q 'onPlayingChanged' "$w" && grep -q 'readonly property bool playing: root.videoPlaying' "$w" \
  && ok "a late mpvpaper gets the state again" || bad "the adapter doesn't re-send when mpvpaper turns up"
grep -q 'fullscreen > 1' <<<"$(grep -A2 'function hasFullscreenWindowOnWs' "$h")" && ok "Hypr counts fullscreen 2 only" || bad "Hypr's fullscreen rule changed"

# 8.
assigns=$(grep -nE '^\s*actualCurrent = ' "$w" | sed 's/^[0-9]*:\s*//' | sort -u | tr '\n' '|')
[[ "$assigns" == "actualCurrent = end4Current || fallback;|actualCurrent = path;|actualCurrent = videoStill();|" ]] \
  && ok "the still is a picture's path or the video's first frame" || bad "the adapter's still is set from: $assigns"
grep -q 'if (!/' <<<"$(grep -B3 '^\s*actualCurrent = path;' "$w")" && grep -q 'if (!isVideo)' <<<"$(grep -B3 '^\s*actualCurrent = end4Current' "$w")" \
  && ok "a video's own path is never the still" || bad "a video's path can become the still"

[[ $fails -eq 0 ]] && echo "wallpaper-autopause: all passed" || { echo "wallpaper-autopause: $fails failed"; exit 1; }
