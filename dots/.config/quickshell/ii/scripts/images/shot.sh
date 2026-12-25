#!/usr/bin/env bash
# caelestia4: the files behind pinned pictures and drawing on a screenshot (modules/caelestia/shot).
#   shot.sh crop SRC WxH+X+Y OUT   this part of SRC, a temporary picture of the screen that is removed whatever happens
#   shot.sh png SRC OUT            all of SRC, a temporary picture that is removed whatever happens
#   shot.sh take SRC OUT           moves SRC, the picture of the screen, away from where the next screenshot goes
#   shot.sh clip OUT               the picture on the clipboard; exit 3 when there is none
#   shot.sh copy FILE              FILE to the clipboard
#   shot.sh clean DIR [NAME...]    removes what is in DIR, the folder of the pinned pictures, except for these names
# crop, png and clip print the picture's size, WxH, and leave no OUT behind when they fail. OUT is a PNG with nothing in it
# but the picture: it can be dragged into any app. clean prints which of the names are there.

source "$(dirname "$(readlink -f "$0")")/../caelestia4/tr.sh"
umask 077

usage() { sed -n '3,8s/^# *//p' "$0" >&2; exit 2; }
mode=${1:-}
shift || usage

picture="" part="" working=""
# shellcheck disable=SC2317,SC2329 # run by the trap
clean_up() {
    [[ -n "$working" ]] && kill "$working" 2>/dev/null && wait "$working" 2>/dev/null
    [[ -n "$picture" ]] && rm -f -- "$picture"
    [[ -n "$part" ]] && rm -f -- "$part"
}
trap clean_up EXIT
trap 'exit 1' HUP INT TERM
fail() { notify-send -a Shell -- "$1" "${2:-}"; exit 1; }
# In the background, as only waiting for it lets a signal through
run() {
    "$@" 2>/dev/null &
    working=$!
    local status
    wait "$working"; status=$?
    working=""
    return $status
}
# Under another name until it is whole, so nothing ever shows half a picture
finish() {
    local size
    # PNG: is read as one whatever it holds, and [0] its first picture only
    size=$(magick identify -format '%wx%h' "PNG:${part}[0]" 2>/dev/null)
    [[ "$size" =~ ^[0-9]+x[0-9]+$ ]] && mv -f -- "$part" "$1" || return 1
    part=""
    echo "$size"
}
paste_picture() { timeout 10 wl-paste --type image/png >"$part"; }

case "$mode" in
    crop)
        [[ $# -eq 3 && "$2" =~ ^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$ && "$3" == *.png ]] || usage
        picture=$1 part=$3.part
        mkdir -p -- "$(dirname -- "$3")" && run magick "$1" -crop "$2" +repage -strip "PNG:$part" && finish "$3" ||
            fail "$(tr_ "Couldn't pin the picture")" "$(tr_ "The picture couldn't be read")"
        ;;
    png)
        [[ $# -eq 2 && "$2" == *.png ]] || usage
        picture=$1 part=$2.part
        mkdir -p -- "$(dirname -- "$2")" && run magick "$1" -strip "PNG:$part" && finish "$2" ||
            fail "$(tr_ "Couldn't pin the picture")" "$(tr_ "The picture couldn't be read")"
        ;;
    take)
        [[ $# -eq 2 ]] || usage
        picture=$1
        mkdir -p -- "$(dirname -- "$2")" && mv -f -- "$1" "$2" 2>/dev/null ||
            fail "$(tr_ "Couldn't take the screenshot")" "$(tr_ "The picture couldn't be read")"
        ;;
    clip)
        [[ $# -eq 1 && "$1" == *.png ]] || usage
        timeout 10 wl-paste --list-types 2>/dev/null | grep -qx image/png || exit 3
        part=$1.part
        mkdir -p -- "$(dirname -- "$1")" && run paste_picture && finish "$1" ||
            fail "$(tr_ "Couldn't pin the picture")" "$(tr_ "The picture couldn't be read")"
        ;;
    copy)
        [[ $# -eq 1 ]] || usage
        [[ -s "$1" ]] && wl-copy --type image/png <"$1" || fail "$(tr_ "Couldn't copy the screenshot")"
        ;;
    clean)
        dir=${1:-}
        # Only ever this folder: a wrong argument must not empty another one
        [[ "$dir" == /*/caelestia4-temp/shots && "$dir" != *..* && ! -L "$dir" ]] || usage
        shift
        [[ -d "$dir" ]] || exit 0
        shopt -s nullglob dotglob
        for file in "$dir"/*; do
            for name in "$@"; do
                [[ "${file##*/}" != "$name" ]] || { [[ -s "$file" ]] && echo "$name"; continue 2; }
            done
            [[ -d "$file" && ! -L "$file" ]] || rm -f -- "$file"
        done
        ;;
    *) usage ;;
esac
