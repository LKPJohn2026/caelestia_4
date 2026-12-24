#!/usr/bin/env bash
# caelestia4: publish the size X11 programs should draw at, in the X server's resources: Xft.dpi, and the pointer's size
# and theme. hyprland/x11scale.lua runs it in the background at login and when the scale changes. Nothing is changed
# when the values are there already, and without xrdb (xorg-xrdb) or an X server it quietly does nothing.
# Usage: x11-scale.sh DPI CURSOR_SIZE [CURSOR_THEME]
[[ -n "${DISPLAY:-}" && "${1:-}" =~ ^[0-9]+$ && "${2:-}" =~ ^[0-9]+$ ]] || exit 0
command -v xrdb >/dev/null || exit 0
dpi=$1 size=$2 theme=${3:-}

# Two of these can wait for an Xwayland that is still starting: the last one asked for wins, whichever comes first
if [[ -d "${XDG_RUNTIME_DIR:-}" ]]; then
    wish="$XDG_RUNTIME_DIR/caelestia4-x11-scale"
    printf '%s\n' "$dpi" "$size" "$theme" >"$wish.$$" && mv -f -- "$wish.$$" "$wish"
    exec 9>"$wish.lock" && flock -w 30 9
    { read -r dpi; read -r size; read -r theme; } <"$wish"
fi

want=$(printf 'Xcursor.size:\t%s\n' "$size"
    [[ "$theme" =~ ^[[:alnum:]._+\ -]+$ ]] && printf 'Xcursor.theme:\t%s\n' "$theme"
    printf 'Xft.dpi:\t%s\n' "$dpi")
have=$(timeout 10 xrdb -query 2>/dev/null) || exit 0
while IFS= read -r line; do
    # -nocpp: these are plain lines, and the C preprocessor isn't always installed. -merge keeps the user's others
    grep -qxF -- "$line" <<<"$have" || { timeout 10 xrdb -nocpp -merge - <<<"$want" 2>/dev/null; break; }
done <<<"$want"
exit 0
