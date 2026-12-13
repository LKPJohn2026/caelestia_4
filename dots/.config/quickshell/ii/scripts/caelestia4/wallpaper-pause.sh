#!/usr/bin/env bash
# caelestia4: pause / play the video wallpaper (Caelestia's "wallpaper playing" quick toggle, upstream b7959294).
# end-4's switchwall.sh starts one mpvpaper per monitor with an mpv IPC socket
# ($XDG_RUNTIME_DIR/caelestia4-mpvpaper-<monitor>.sock); this sets mpv's "pause" property on each of them.
# The choice is kept in $XDG_STATE_HOME/caelestia4/wallpaper-paused (present = paused), so a video wallpaper restored
# at login, or newly picked, starts paused too.
# Auto-pause (upstream 795e4350): the shell pauses one monitor's video while a fullscreen window covers it or the
# session is locked (adapters/Wallpapers.qml), marked by $XDG_RUNTIME_DIR/caelestia4-mpvpaper-<monitor>.autopaused.
# Resuming it leaves a video the toggle paused alone, and the toggle's "play" leaves an auto-paused monitor paused.
# Only mpv's own pause over the socket: no signals, so nothing else is stopped and a mpvpaper that isn't there is a
# no-op.
# Usage: wallpaper-pause.sh [toggle|pause|play|status]   (status prints "paused" or "playing")
#        wallpaper-pause.sh auto <monitor> <on|off>
state="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4/wallpaper-paused"
run="${XDG_RUNTIME_DIR:-/run/user/$UID}"

send_one() { # send_one <socket> <true|false>
    [[ -S "$1" ]] || return 0
    printf '{"command":["set_property","pause",%s]}\n' "$2" | socat -t 1 - "UNIX-CONNECT:$1" >/dev/null 2>&1
}

send() { # send <true|false>: every monitor's mpvpaper, except an auto-paused one when resuming
    local sock
    for sock in "$run"/caelestia4-mpvpaper-*.sock; do
        [[ "$1" == false && -e "${sock%.sock}.autopaused" ]] && continue
        send_one "$sock" "$1"
    done
}

case "${1:-toggle}" in
    pause) mkdir -p "$(dirname "$state")"; : > "$state"; send true ;;
    play) rm -f -- "$state"; send false ;;
    toggle) if [[ -e "$state" ]]; then "$0" play; else "$0" pause; fi ;;
    status) [[ -e "$state" ]] && echo paused || echo playing ;;
    auto)
        mon="${2:-}"
        # a monitor name from the compositor; one with a path in it would point outside $run
        if [[ -z "$mon" || "$mon" == */* || ( "${3:-}" != on && "${3:-}" != off ) ]]; then
            echo "usage: $0 auto <monitor> <on|off>" >&2; exit 2
        fi
        base="$run/caelestia4-mpvpaper-$mon"
        if [[ "$3" == on ]]; then
            : > "$base.autopaused"
            # caelestia4: a video just picked (or restored at login) may get its mpvpaper a moment after the cover
            # began, and a mpvpaper switchwall.sh started before the marker existed isn't paused: wait up to 4 s for
            # its socket rather than lose the pause (the shell runs one call per monitor at a time)
            for _ in {1..40}; do [[ -S "$base.sock" ]] && break; sleep 0.1; done
            send_one "$base.sock" true
        else
            rm -f -- "$base.autopaused"
            [[ -e "$state" ]] || send_one "$base.sock" false
        fi
        ;;
    *) echo "usage: $0 [toggle|pause|play|status] | auto <monitor> <on|off>" >&2; exit 2 ;;
esac
