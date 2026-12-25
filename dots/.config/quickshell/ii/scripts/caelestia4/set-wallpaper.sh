#!/usr/bin/env bash
# caelestia4: one picture or video as the wallpaper, for "Set as wallpaper" in a file manager: Atlas' menu entry
# (atlas-actions.sh writes it) and Thunar's custom action (modules/caelestia/assets/apps/thunar/uca.xml).
# The shell applies it, as when it is picked in Nexus: light or dark stays, and with a wallpaper for each workspace on,
# the focused workspace gets it. Without the shell switchwall.sh does it alone. Says something only when it fails.
# Usage: set-wallpaper.sh [PATH]   (without PATH: the first file selected in Atlas, from ATLAS_SELECTED_PATHS)
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
source "$here/tr.sh"
fail() {
    notify-send -a "Wallpaper switcher" "$(tr_ "Couldn't switch wallpaper")" "$1"
    exit 1
}

given=${1:-}
[[ $# -gt 0 ]] || { given=${ATLAS_SELECTED_PATHS:-}; given=${given%%$'\n'*}; } # one path on each line
[[ "$given" != *[[:cntrl:]]* ]] || fail "$(tr_ "Its name has a line break or another control character: rename the file")"
# In a Plasma session it would change Hyprland's colours and terminals, but not the wallpaper on the screen
[[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] || fail "$(tr_ "The wallpaper can only be changed in the Hyprland session")"
path=$(realpath -e -- "$given" 2>/dev/null) || fail "$(tr_ "No such file: %1" "$given")"
[[ "$path" != *[[:cntrl:]]* ]] || fail "$(tr_ "Its name has a line break or another control character: rename the file")"
# The same types as services/Wallpapers.qml
name=${path##*/} type=${path##*.}
case ${type,,} in
    jpg | jpeg | png | webp | avif | bmp | svg | mp4 | webm | mkv | avi | mov) [[ -f "$path" ]] ;;
    *) false ;;
esac || fail "$(tr_ "Not a picture or video that can be a wallpaper: %1" "$name")"

# The wallpaper folder of Nexus and the launcher (paths.wallpaperDir)
walls=$(jq -r '.paths.wallpaperDir | strings' "${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/shell.json" 2>/dev/null)
[[ ! "$walls" =~ ^~(/|$) ]] || walls=$HOME${walls:1}
if [[ "$walls" != /* ]]; then
    walls=$(xdg-user-dir PICTURES 2>/dev/null) || walls=""
    [[ -n "$walls" && "$walls" != "$HOME" ]] || walls="$HOME/Pictures" # (it answers $HOME for a folder nobody set)
    walls+=/Wallpapers
fi
walls=$(realpath -m -- "$walls")

# A file that goes away at the next start or when a drive is taken out is copied into that folder first; any other is
# used where it is, as one picked with Nexus > Browse. Nothing is ever replaced: the same picture there already is
# used, and another one of that name gives the copy a number
case $path in
    "$walls"/*) ;;
    /run/* | /media/* | /tmp/* | /var/tmp/*)
        why=$(tr_ "Couldn't copy the file to your wallpaper folder")
        mkdir -p -- "$walls" || fail "$why"
        copy="$walls/$name" n=1
        while [[ -e "$copy" || -L "$copy" ]] && ! cmp -s -- "$path" "$copy"; do
            n=$((n + 1))
            copy="$walls/${name%.*} ($n).$type"
        done
        if [[ ! -e "$copy" ]]; then
            # Under a hidden name until it is whole, so no list shows half a picture
            part=$(mktemp -- "$walls/.copy-XXXXXX") || fail "$why"
            trap 'rm -f -- "$part"' EXIT
            # (mv -n says nothing when a file of that name turned up in the meantime: compared, not trusted)
            if ! { cp -- "$path" "$part" && chmod "=rw" -- "$part" && mv -nT -- "$part" "$copy" && cmp -s -- "$path" "$copy"; }; then
                fail "$why"
            fi
        fi
        path=$copy
        ;;
esac

timeout 5 qs -c ii ipc call wallpaper set "$path" >/dev/null 2>&1 ||
    "$here/../colors/switchwall.sh" --image "$path" >/dev/null 2>&1 ||
    fail "$name"
