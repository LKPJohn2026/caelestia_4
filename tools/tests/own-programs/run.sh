#!/usr/bin/env bash
# caelestia4: a new wallpaper and the recording shortcuts act on what this shell started, never on the user's own players
# and recorders. The real switchwall.sh, the restore script it writes, install-main.sh's change to an older one, and the
# real record.sh, with the real pgrep, pkill and ps on real processes: stand-ins (fake.c) that have the command lines of
# mpvpaper, gpu-screen-recorder and an editor.
#  1. Wallpapers. A picture stops the shell's players, also those an older version started (with its socket, or with
#     end-4's options only) and one that is still starting; the user's own player goes on, and so does a program that only
#     has the word, or the whole command, among its arguments. A video gets one player per monitor.
#     A picture picked while a video is still being set up stays the wallpaper, also at the next login.
#  2. The restore script at login: the same, also one that an older version wrote, once the installer has been there.
#  3. Recordings. With the user's own recording and instant replay running: pause does nothing, the shortcut starts a
#     recording instead of ending theirs, then pauses and stops that one only, and the clipboard gets that one's file. One
#     an older version started is still paused and stopped. One that doesn't start is reported.
# tools/tests/own-programs-ui has the shell's side. The stand-in is built with cc (in the CI images' base-devel).
# Usage: tools/tests/own-programs/run.sh
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
# A session of its own: pgrep and pkill (below) look in there only, so two runs side by side don't see each other
[[ -n ${C4_OWN_SESSION:-} ]] || C4_OWN_SESSION=1 exec setsid -w "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
ii="$repo/dots/.config/quickshell/ii"
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-own.XXXXXX")
real_pgrep=$(type -P pgrep) real_pkill=$(type -P pkill)
ours() { "$real_pgrep" -s $$ "$@"; }
end_all() { # every stand-in and what is starting one, twice: a starter can become one in between
  local _
  for _ in 1 2; do ours -x 'mpvpaper|gpu-screen-reco|editor|uwsm-app' | xargs -r kill -KILL 2>/dev/null; done
}
trap 'end_all; rm -rf -- "${T:?}"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
is() { [[ "$2" == "$3" ]] && ok "$1" || bad "$1: got '$2', wanted '$3'"; } # is WHAT GOT WANTED
wait_for() { for _ in {1..200}; do eval "$1" && return 0; sleep .05; done; return 1; }

home="$T/home" run="$T/run" walls="$T/walls" bin="$T/bin" log="$T/signals"
cfg="$home/.config/illogical-impulse/config.json" restore="$home/.config/hypr/custom/scripts/__restore_video_wallpaper.sh"
mkdir -p "$home/.config/illogical-impulse" "$home/.config/quickshell" "$(dirname "$restore")" "$home/My videos" "$run" "$walls" "$bin"
chmod 700 "$run"
ln -s "$ii" "$home/.config/quickshell/ii"
cc -O1 -Wall -o "$bin/mpvpaper" "$here/fake.c" || { echo "FAIL: cc couldn't build the stand-in"; exit 1; }
cp "$bin/mpvpaper" "$bin/gpu-screen-recorder"; cp "$bin/mpvpaper" "$bin/editor"

stub() { printf '#!/bin/bash\n%s\n' "$2" >"$bin/$1"; chmod +x "$bin/$1"; }
stub pgrep "exec '$real_pgrep' -s $$ \"\$@\""
stub pkill "exec '$real_pkill' -s $$ \"\$@\""
# As the real one for a scope: this process becomes the program, by its full path
stub uwsm-app 'while [[ $1 != -- ]]; do shift; done; [[ -z ${SLOW:-} ]] || sleep "$SLOW"; exec "$(type -P "$2")" "${@:3}"'
stub hyprctl 'case "$1" in monitors) echo "[{\"name\":\"A-1\",\"focused\":true,\"scale\":1,\"x\":0,\"y\":0,\"width\":20,\"height\":20,\"refreshRate\":60},
  {\"name\":\"B-2\",\"focused\":false,\"scale\":1,\"x\":20,\"y\":0,\"width\":20,\"height\":20,\"refreshRate\":60}]";; *) echo "{\"x\":0,\"y\":0}";; esac'
stub ffmpeg '[[ -z ${FF_SLOW:-} ]] || sleep "$FF_SLOW"; echo x >"${!#}"'
stub bc 'cat >/dev/null; echo 0'
stub notify-send 'printf "%s|" "$@" >>"$HOME/said"; echo >>"$HOME/said"'
stub wl-copy 'cat >"$HOME/copied.part"; mv "$HOME/copied.part" "$HOME/copied"'
stub xdg-user-dir 'echo "$HOME/My videos"'
for t in matugen gsettings kitty qs; do stub "$t" :; done
in_home() { env -i PATH="$bin:$PATH" HOME="$home" XDG_RUNTIME_DIR="$run" LANG=C.UTF-8 FAKE_LOG="$log" "$@" </dev/null >>"$T/out" 2>&1; }
# start ID PROGRAM ARG...: one that the scripts under test didn't start, and wait until it is there
start() {
  local id=$1 n; n=$(grep -cxF "START $id" "$log" 2>/dev/null)
  (in_home FAKE_ID="$id" "$bin/$2" "${@:3}" &) 2>/dev/null # (so that bash doesn't tell when it is killed)
  wait_for "[[ \$(grep -cxF 'START $id' '$log' 2>/dev/null) -gt ${n:-0} ]]" || bad "$id didn't start"
}
# pids ID: the running ones of that name ("shell": what the scripts started)
pids() {
  local p id
  for p in $(ours -x 'mpvpaper|gpu-screen-reco|editor'); do
    id=$(tr '\0' '\n' 2>/dev/null <"/proc/$p/environ" | sed -n 's/^FAKE_ID=//p')
    [[ "${id:-shell}" == "$1" ]] && echo "$p"
  done
}
running() { local id out=(); for id in "$@"; do [[ -n $(pids "$id") ]] && out+=("$id"); done; echo "${out[*]}"; }

# ---- 1. Wallpapers
config() {
  jq -n --arg w "$walls/old.png" '{background: {wallpaperPath: $w, wallpaperFit: {enable: true}, widgets: {clock: {cookie: {aiStyling: false}}}},
    appearance: {palette: {type: "scheme-tonal-spot", accentColor: ""}, wallpaperTheming: {enableAppsAndShell: false}}}' >"$cfg"
}
switch() { config; in_home bash "$ii/scripts/colors/switchwall.sh" --image "$1"; }
saved() { jq -r .background.wallpaperPath "$cfg"; }
for f in old.png new.png mpvpaper.png rain.mp4; do echo x >"$walls/$f"; done
# What end-4's script and every version of this one gave their players first
end4="no-audio loop hwdec=auto scale=bilinear interpolation=no video-sync=display-resample panscan=1.0 video-scale-x=1.0 video-scale-y=1.0 video-align-x=0.5 video-align-y=0.5 load-scripts=no"
theirs=(their-player their-socket their-file editor editor-command)
start_theirs() {
  start their-player mpvpaper -o "no-audio loop" C-3 "$walls/rain.mp4"
  start their-socket mpvpaper -o "loop input-ipc-server=$run/mpv.sock" C-3 "$walls/rain.mp4"
  start their-file mpvpaper -o "loop" C-3 "$walls/caelestia4-mpvpaper-A-1.sock"
  start editor editor "$home/mpvpaper-notes.txt"
  start editor-command editor "mpvpaper -o $end4 input-ipc-server=$run/caelestia4-mpvpaper-A-1.sock A-1 $walls/rain.mp4"
}

start_theirs
start older mpvpaper -o "$end4 input-ipc-server=$run/caelestia4-mpvpaper-A-1.sock pause=yes" A-1 "$walls/rain.mp4"
start oldest mpvpaper -o "$end4" B-2 "$walls/rain.mp4"
switch "$walls/new.png"
is "a picture is the wallpaper" "$(saved)" "$walls/new.png"
is "a picture stops the players of an older version" "$(running older oldest)" ""
is "a picture leaves the user's own programs alone" "$(running "${theirs[@]}")" "${theirs[*]}"
end_all

(in_home SLOW=2 FAKE_ID=starting uwsm-app -s b -- mpvpaper -o "$end4 input-ipc-server=$run/caelestia4-mpvpaper-A-1.sock" A-1 "$walls/rain.mp4" &) 2>/dev/null
wait_for '[[ -n $(ours -x uwsm-app) ]]' || bad "nothing was starting"
switch "$walls/new.png"
wait_for '[[ -z $(ours -x uwsm-app) ]]'; sleep .3
is "a picture also stops a player that is still starting" "$(running starting)" ""

switch "$walls/mpvpaper.png"
is "a picture named mpvpaper.png can be the wallpaper" "$(saved)" "$walls/mpvpaper.png"

start_theirs
switch "$walls/rain.mp4"
wait_for '[[ $(pids shell | wc -l) -ge 2 ]]'
is "a video has one player per monitor" "$(saved) $(pids shell | wc -l)" "$walls/rain.mp4 2"
before=$(pids shell)
switch "$walls/rain.mp4"
wait_for '[[ $(pids shell | wc -l) -ge 2 ]]'
is "picked again, still one per monitor" "$(pids shell | wc -l)" 2
[[ -z $(grep -xF -f <(echo "$before") <(pids shell)) ]] && ok "and they are new ones" || bad "a player of before is still there"
is "a video leaves the user's own programs alone" "$(running "${theirs[@]}")" "${theirs[*]}"

# A picture picked while the video's first frame is still being made: that earlier run must not go on to write the
# restore script (it used to end there, because the kill by the word reached its ffmpeg too)
end_all
config; rm -rf -- "$(dirname "$restore")/mpvpaper_thumbnails"
(in_home FF_SLOW=1.5 bash "$ii/scripts/colors/switchwall.sh" --image "$walls/rain.mp4" &) 2>/dev/null
wait_for '[[ $(pids shell | wc -l) -ge 2 && $(saved) == */rain.mp4 ]]' || bad "the video didn't start"
in_home bash "$ii/scripts/colors/switchwall.sh" --image "$walls/new.png"
wait_for '[[ -z $(ours -f "switchwall\.sh") ]]'
is "a picture picked while a video is being set up stays, also at the next login" \
  "$(saved) $(pids shell | wc -l) $(grep -c uwsm-app "$restore") $(jq -r '.background.thumbnailPath // ""' "$cfg")" "$walls/new.png 0 0 "
switch "$walls/rain.mp4"
wait_for '[[ $(pids shell | wc -l) -ge 2 ]]'
is "a video that nothing follows is started again at the next login" "$(grep -c uwsm-app "$restore")" 1

# ---- 2. The restore script at login
restored() { # restored WHAT: run it as the login does, with everything of the last case still there
  local old; old=$(pids shell)
  end_all; start_theirs
  start older mpvpaper -o "$end4 input-ipc-server=$run/caelestia4-mpvpaper-A-1.sock" A-1 "$walls/rain.mp4"
  in_home "$restore"
  wait_for '[[ $(pids shell | wc -l) -ge 2 ]]'
  is "$1: one player per monitor" "$(pids shell | wc -l) $(running older)" "2 "
  is "$1: the user's own programs go on" "$(running "${theirs[@]}")" "${theirs[*]}"
  [[ -n $old ]] || bad "$1: there was no player before it"
}
restored "the restore script"

# As the version before wrote it, then what the installer does to it
cat >"$restore" <<OLD
#!/bin/bash
# Generated by switchwall.sh - Don't modify it by yourself.
# Time: Fri Jan  1 10:00:00 2027

pkill -f -9 mpvpaper

for monitor in \$(hyprctl monitors -j | jq -r '.[] | .name'); do
    opts="$end4 input-ipc-server=\${XDG_RUNTIME_DIR:-/run/user/\$UID}/caelestia4-mpvpaper-\$monitor.sock"
    [[ -e "\${XDG_STATE_HOME:-\$HOME/.local/state}/caelestia4/wallpaper-paused" ]] && opts+=" pause=yes"
    [[ -e "\${XDG_RUNTIME_DIR:-/run/user/\$UID}/caelestia4-mpvpaper-\$monitor.autopaused" ]] && opts+=" pause=yes"
    uwsm-app -s b -- mpvpaper -o "\$opts" "\$monitor" $walls/rain.mp4 & # caelestia4: own unit, IPC socket, remembered pause
    sleep 0.1
done
OLD
change=$(python3 -I "$here/../install-migrations/extract.py" sed "$repo/tools/install-main.sh" 'pkill -f -9 mpvpaper' 2>/dev/null)
# Run with eval, so only when it changes this file and nothing else
if [[ ${change%' 2>/dev/null || true'} == *' "$CFG/hypr/custom/scripts/__restore_video_wallpaper.sh"' ]]; then
  for _ in 1 2; do (export HOME="$home" CFG="$home/.config"; eval "$change"); done
else bad "install-main.sh doesn't change a restore script of the version before"; fi
restored "one the version before wrote"
end_all

# ---- 3. Recordings
videos="$home/My videos"
record() { in_home ${FAILS:+FAKE_FAILS=1} bash "$ii/scripts/videos/record.sh" "$@"; }
signals() { grep -v '^START' "$log" | sort | paste -sd, ; }
their_recorders() {
  start their-recording gpu-screen-recorder -w screen -f 60 -o "$videos/recording_holiday.mp4"
  start their-replay gpu-screen-recorder -w screen -c mp4 -r 60 -o "$videos"
  start editor-command editor "gpu-screen-recorder -w A-1 -f 60 -o $videos/recording_2027-01-01_10.00.00.mp4"
}
recorders=(their-recording their-replay editor-command)
marker="$run/caelestia4-recording-paused"
fresh() { end_all; rm -f -- "$marker" "$home/said" "$home/copied" "$videos"/*.mp4; : >"$log"; }

fresh; their_recorders
record --pause
is "pause leaves the user's own recorders alone" "$(signals)$([[ -e $marker ]] && echo ' and a marker')" ""
record --fullscreen
is "the shortcut starts a recording beside them" "$(running shell "${recorders[@]}") $(signals)" "shell ${recorders[*]} "
grep -q "Recording the screen" "$home/said" 2>/dev/null && ok "and says so" || bad "it said: $(cat "$home/said" 2>/dev/null)"
pid=$(pids shell | head -n 1) file=""
[[ -n $pid ]] && file=$(tr '\0' '\n' <"/proc/$pid/cmdline" | tail -n 1)
[[ $file =~ /recording_[0-9-]{10}_[0-9.]{8}\.mp4$ && -e $file ]] && ok "under its usual name" || bad "it records to '$file'"

: >"$log"; record --pause
wait_for '[[ -n $(signals) ]]'
is "pause reaches the shell's recording only" "$(signals) $([[ -e $marker ]] && echo marked)" "USR2 shell marked"
record --pause; wait_for '[[ $(signals) == *,* ]]'
is "and resumes it" "$(signals) $([[ -e $marker ]] && echo marked)" "USR2 shell,USR2 shell "

# Their own recording is written to all the time, so its file is the newest one in the folder
touch -d '+1 minute' "$videos/recording_holiday.mp4"
: >"$log"; record --fullscreen
wait_for '[[ -e $home/copied ]]'
is "the shortcut again stops that one only" "$(signals) $(running shell "${recorders[@]}")" "INT shell ${recorders[*]}"
is "its file is on the clipboard" "$(cat "$home/copied" 2>/dev/null)" "file://${file// /%20}"

fresh; their_recorders
start older gpu-screen-recorder -w region -region 800x600+0+0 -f 60 -a default_output -o "$videos/recording_2027-01-01_09.00.00.mp4"
: >"$log"; record --pause; wait_for '[[ -n $(signals) ]]'
is "a recording an older version started is paused" "$(signals)" "USR2 older"
: >"$log"; record; wait_for '[[ -n $(signals) ]]'
is "and stopped" "$(signals) $(running older "${recorders[@]}")" "INT older ${recorders[*]}"

fresh; their_recorders
FAILS=1 record --fullscreen
grep -q "record the screen" "$home/said" 2>/dev/null && ok "one that doesn't start is reported, whatever else records" ||
  bad "it said: $(cat "$home/said" 2>/dev/null)"

((fails == 0)) && echo "own-programs: all passed" || { echo "own-programs: $fails failed"; exit 1; }
