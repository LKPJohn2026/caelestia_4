#!/usr/bin/env bash
# caelestia4: screen recording with gpu-screen-recorder (as Caelestia's `caelestia record`), replacing end-4's
# wf-recorder: NVENC encoding (HEVC, so screens wider than H.264's limit record) and a real pause.
# Same flags as end-4's script, so every caller keeps working:
#   record.sh [--fullscreen] [--sound] [--region "X,Y WxH"]   start; or stop if a recording is running
#   record.sh --pause                                           pause / resume the running recording
# Stopping puts the recording on the clipboard as a file (text/uri-list), like `caelestia record -c`.
# Without --fullscreen or --region a region is picked with slurp. Coordinates are logical (layout) pixels, like
# slurp's; gpu-screen-recorder scales them itself. The recorder runs as its own unit (uwsm-app), so restarting the
# shell doesn't cut a recording. gpu-screen-recorder can't report whether it's paused, so the pause state is kept
# in $XDG_RUNTIME_DIR/caelestia4-recording-paused (read by the shell's Recorder adapter).

source "$(dirname "$(readlink -f "$0")")/../caelestia4/tr.sh"

RECORDER=gpu-screen-recorder
CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json" # caelestia4: honour XDG_CONFIG_HOME
PAUSED_FILE="${XDG_RUNTIME_DIR:-/tmp}/caelestia4-recording-paused"

CUSTOM_PATH=$(jq -r '.screenRecord.savePath // empty' "$CONFIG_FILE" 2>/dev/null)
case "$CUSTOM_PATH" in "~" | "~/"*) CUSTOM_PATH="$HOME${CUSTOM_PATH#\~}" ;; esac
# xdg-user-dir says the home folder for a folder that isn't set: Videos then, as the shell's list expects
VIDEOS_DIR=$(xdg-user-dir VIDEOS 2>/dev/null)
VIDEOS_DIR="${VIDEOS_DIR%/}"
[[ -n "$VIDEOS_DIR" && "$VIDEOS_DIR" != "$HOME" ]] || VIDEOS_DIR="$HOME/Videos"
RECORDING_DIR="${CUSTOM_PATH:-$VIDEOS_DIR}"

# Only the recording this script started, also before an update or a restart of the shell (own-pids.sh tells it by its
# command line): the user's own recorder or instant replay goes on, and isn't taken for a recording to stop
recorder_pids() { bash "$(dirname "$(readlink -f "$0")")/../caelestia4/own-pids.sh" recorder; }
running() { recorder_pids >/dev/null; }
signal() { local pids; pids=$(recorder_pids) && kill "-$1" $pids; }

REGION=""
SOUND=0
FULLSCREEN=0
PAUSE=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --region)
            [[ -n "${2:-}" ]] || { notify-send -a Recorder "$(tr_ "Screen recording cancelled")" "$(tr_ "--region needs a region")"; exit 1; }
            REGION="$2"; shift 2 ;;
        --sound) SOUND=1; shift ;;
        --fullscreen) FULLSCREEN=1; shift ;;
        --pause) PAUSE=1; shift ;;
        *) shift ;;
    esac
done

# ---------------------------------------------------------------- pause / resume
if [[ $PAUSE -eq 1 ]]; then
    running || exit 0
    signal USR2
    if [[ -e "$PAUSED_FILE" ]]; then rm -f -- "$PAUSED_FILE"; else : > "$PAUSED_FILE"; fi
    exit 0
fi

# ---------------------------------------------------------------- stop
if pid=$(recorder_pids | head -n 1) && [[ -n "$pid" ]]; then
    # The file that recording writes, from its own command line (-o is last): the newest one in the folder may be of a
    # recorder the user runs beside it
    last=$(tr '\0' '\n' <"/proc/$pid/cmdline" 2>/dev/null | tail -n 1)
    signal INT # finish and close the file properly
    for _ in $(seq 1 100); do running || break; sleep 0.1; done
    rm -f -- "$PAUSED_FILE"
    [[ -f "$last" ]] || last=""
    # As `caelestia record -c`: the file on the clipboard (as a file, so it pastes into chats and file managers)
    if [[ -n "$last" ]]; then
        python3 -c 'import pathlib, sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$last" | wl-copy --type text/uri-list
    fi
    # The notification waits for a click, so it lives in its own process
    (
        action=$(notify-send -a Recorder -A watch="$(tr_ "Watch")" -A open="$(tr_ "Open folder")" \
            "$(tr_ "Screen recording stopped")" \
            "$(if [[ -n "$last" ]]; then tr_ "Saved %1 (copied to the clipboard)" "$last"; else tr_ "Saved to %1" "$RECORDING_DIR"; fi)") || exit 0
        case "$action" in
            watch) [[ -n "$last" ]] && exec xdg-open "$last" ;;
            open) exec xdg-open "$RECORDING_DIR" ;;
        esac
    ) </dev/null >/dev/null 2>&1 &
    disown
    exit 0
fi

# ---------------------------------------------------------------- start
mkdir -p "$RECORDING_DIR"
monitors=$(hyprctl monitors -j)
args=()

if [[ $FULLSCREEN -eq 1 ]]; then
    read -r name rate < <(jq -r '.[] | select(.focused) | "\(.name) \(.refreshRate | round)"' <<<"$monitors")
    args+=(-w "$name" -f "${rate:-60}")
else
    if [[ -n "$REGION" ]]; then
        # end-4 / slurp "X,Y WxH" -> gpu-screen-recorder "WxH+X+Y": layout coordinates across all screens, as slurp gives
        if [[ "$REGION" =~ ^(-?[0-9]+),(-?[0-9]+)\ ([0-9]+)x([0-9]+)$ ]]; then
            REGION="${BASH_REMATCH[3]}x${BASH_REMATCH[4]}+${BASH_REMATCH[1]}+${BASH_REMATCH[2]}"
        fi
    elif ! REGION=$(slurp -f '%wx%h+%x+%y'); then
        notify-send -a Recorder "$(tr_ "Screen recording cancelled")" "$(tr_ "No region selected")"
        exit 1
    fi
    # Frame rate of the fastest monitor the region touches
    rate=$(jq -r --arg r "$REGION" '
        ($r | capture("(?<w>[0-9]+)x(?<h>[0-9]+)\\+(?<x>-?[0-9]+)\\+(?<y>-?[0-9]+)") | map_values(tonumber)) as $g
        | [.[] | (if .transform % 2 == 1 then [.height, .width] else [.width, .height] end) as [$w, $h]
               | select(.x < $g.x + $g.w and .x + $w / .scale > $g.x and .y < $g.y + $g.h and .y + $h / .scale > $g.y)
               | .refreshRate | round] | max // 60' <<<"$monitors")
    args+=(-w region -region "$REGION" -f "${rate:-60}")
fi

[[ $SOUND -eq 1 ]] && args+=(-a default_output)

file="$RECORDING_DIR/recording_$(date '+%Y-%m-%d_%H.%M.%S').mp4"
rm -f -- "$PAUSED_FILE"
# In the background: for a scope unit uwsm-app becomes the recorder itself and would only return when it ends
uwsm-app -- "$RECORDER" "${args[@]}" -o "$file" </dev/null >/dev/null 2>&1 &
starter=$!
disown

# Up to 10 s until the recorder is there (a busy machine), unless what starts it has ended; then a moment, as it may
# end at once
for _ in $(seq 1 100); do running || ! kill -0 "$starter" 2>/dev/null && break; sleep 0.1; done
sleep 0.8
if running; then
    # The bar's recording sign: the shell doesn't look for recordings by itself while idle (adapters/Recorder.qml)
    qs -c ii ipc call recorder check </dev/null >/dev/null 2>&1 &
    notify-send -a Recorder "$(tr_ "Recording the screen")" "$(basename "$file")"
else
    notify-send -a Recorder -u critical "$(tr_ "Couldn't record the screen")" "$(tr_ "%1 exited at once. See: journalctl --user -n 20" "$RECORDER ${args[*]}")"
fi
