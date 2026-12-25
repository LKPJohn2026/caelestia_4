#!/usr/bin/env bash
# caelestia4: takes a screenshot: to the clipboard, and into a folder with a notification that opens it.
#   screenshot.sh --crop WxH+X+Y [--save DIR] FILE   the region selector's: this part of FILE, a temporary picture of the
#                                                    screen that is removed whatever happens. Without --save: clipboard only
#   screenshot.sh --screen                           Ctrl+Print: the focused screen, into "Save screenshots to", or
#                                                    Pictures/Screenshots when that is empty
#   screenshot.sh --drawn copy|save FILE             a screenshot that was drawn on (modules/caelestia/shot), all of FILE,
#                                                    which is removed whatever happens. copy: to the clipboard, and into
#                                                    "Save screenshots to" when that is set, as --crop. save: a file only,
#                                                    where --screen puts it. Exit 0 only when all of that is done
# Clipboard only says nothing: there is no file to open. When the file can't be written the clipboard still gets it.
# Works without the shell too: only the notification is missing then.

source "$(dirname "$(readlink -f "$0")")/../caelestia4/tr.sh"

CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"

mode="" geometry="" want="" folder="" image="" tmp="" taking="" file="" name=screenshot
while [[ $# -gt 0 ]]; do
    case "$1" in
        --screen) mode=screen name=Screenshot; shift ;;
        --crop) mode=crop geometry=${2:-}; shift 2 || shift ;;
        --drawn) mode=drawn want=${2:-}; shift 2 || shift ;;
        --save) folder=${2:-}; shift 2 || shift ;;
        *) image=$1; shift ;;
    esac
done

# shellcheck disable=SC2317,SC2329 # run by the trap
clean() {
    [[ -n "$taking" ]] && kill "$taking" 2>/dev/null && wait "$taking" 2>/dev/null
    [[ -n "$image" ]] && rm -f -- "$image"
    [[ -n "$tmp" ]] && rm -f -- "$tmp"
}
trap clean EXIT
trap 'exit 1' HUP INT TERM
# notify-send reads \n, \t, \101 and the like in the text, so a backslash in a folder's name is doubled for it
literal() { printf %s "${1//\\/\\\\}"; }
say() { notify-send -a Shell -- "$(tr_ "Couldn't take the screenshot")" "$(literal "$1")"; }

# "Save screenshots to"; with any, Pictures/Screenshots when that is empty
set_folder() {
    folder=$(jq -r '.screenSnip.savePath // empty' "$CONFIG_FILE" 2>/dev/null)
    [[ -z "$folder" && "${1:-}" == any ]] || return 0
    # xdg-user-dir says the home folder for a folder that isn't set: Pictures then
    folder=$(xdg-user-dir PICTURES 2>/dev/null)
    folder=${folder%/}
    [[ -n "$folder" && "$folder" != "$HOME" ]] || folder="$HOME/Pictures"
    folder+=/Screenshots
}

case "$mode" in
    crop)
        [[ "$geometry" =~ ^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$ && -n "$image" ]] || { echo "screenshot.sh: --crop WxH+X+Y FILE" >&2; exit 2; } ;;
    screen)
        # The screen in use, asked for now: nothing here knows its name
        monitor=$(hyprctl activeworkspace -j | jq -r '.monitor // empty')
        set_folder any ;;
    drawn)
        [[ -n "$image" ]] || { echo "screenshot.sh: --drawn copy|save FILE" >&2; exit 2; }
        case "$want" in copy) set_folder ;; save) set_folder any ;; *) echo "screenshot.sh: --drawn copy or save" >&2; exit 2 ;; esac ;;
    *) echo "screenshot.sh: --crop, --screen or --drawn" >&2; exit 2 ;;
esac
# shellcheck disable=SC2088 # a setting's text, so it is expanded here
case "$folder" in "~" | "~/"*) folder="$HOME${folder#\~}" ;; esac
[[ -z "$folder" || "$folder" == /* ]] || folder="$HOME/$folder"

# In the background, as only waiting for it lets a signal through
take() {
    if [[ $mode == crop ]]; then magick "$image" -crop "$geometry" +repage "PNG:$tmp" 2>/dev/null &
    elif [[ $mode == drawn ]]; then magick "$image" -strip "PNG:$tmp" 2>/dev/null &
    else grim -o "$monitor" "$tmp" 2>/dev/null & fi
    taking=$!
    local status
    wait "$taking"; status=$?
    taking=""
    [[ $status -eq 0 && -s "$tmp" ]]
}

# In the folder itself, under a name that file managers hide, then renamed: a half-written picture is never seen
taken=0
if [[ -n "$folder" ]]; then
    if mkdir -p -- "$folder" 2>/dev/null && tmp=$(mktemp -p "$folder" .screenshot.XXXXXX 2>/dev/null) && take; then
        taken=1
        chmod "$(printf %o $((0666 & ~$(umask))))" "$tmp" # mktemp's file is only for this user; a saved picture is as any other
        base="$folder/${name}_$(date '+%Y-%m-%d_%H.%M.%S')"
        [[ $mode == screen ]] || base="$folder/$name-$(date '+%Y-%m-%d_%H.%M.%S')"
        for ((n = 1; n < 100; n++)); do
            file=$base.png
            [[ $n -eq 1 ]] || file=$base-$n.png
            mv -n -- "$tmp" "$file" 2>/dev/null
            [[ -e "$tmp" ]] || break # -n leaves it when there is such a file already
            file=""
        done
    fi
fi
if [[ $taken -eq 0 ]]; then
    # The clipboard alone; also when the folder can't be written or is full
    [[ -z "$tmp" ]] || rm -f -- "$tmp"
    [[ "$want" != save ]] || { say "$(tr_ "The picture couldn't be saved to %1" "$folder")"; exit 1; }
    tmp=$(mktemp -p "${XDG_RUNTIME_DIR:-/tmp}" caelestia4-screenshot.XXXXXX) || { say ""; exit 1; }
    if ! take; then
        if [[ $mode != screen ]]; then say "$(tr_ "The picture couldn't be read")"; else say ""; fi
        exit 1
    fi
fi

if [[ "$want" != save ]] && ! wl-copy --type image/png <"${file:-$tmp}" && [[ $mode == drawn ]]; then
    say "$(tr_ "Couldn't copy the screenshot")"
    exit 1
fi

if [[ -z "$file" ]]; then
    [[ -z "$folder" ]] || { say "$(tr_ "The picture couldn't be saved to %1" "$folder")"; exit 1; }
    exit 0
fi
[[ $(jq -r '.screenSnip.notify == false' "$CONFIG_FILE" 2>/dev/null) != true ]] || exit 0

# uwsm-app: a viewer started here is not part of the shell, which would close it when it restarts
open_path() {
    if command -v uwsm-app >/dev/null; then exec uwsm-app -- xdg-open "$1"; else exec xdg-open "$1"; fi
}
# The notification waits for a click, so it lives in its own process. -e: it leaves with its popup and doesn't fill the
# history. In Do not disturb it stays in the sidebar, and after an hour nothing waits for it any more. The two hints are
# the shell's own (modules/caelestia/notifications/Notification.qml): open with its buttons, and no Markdown in the path
(
    action=$(timeout 1h notify-send -e -a Shell -h "string:image-path:$file" -h boolean:x-caelestia4-expand:true \
        -h boolean:x-caelestia4-plain:true -A open="$(tr_ "Open")" -A folder="$(tr_ "Show in folder")" \
        -A path="$(tr_ "Copy path")" -- "$(tr_ "Screenshot saved")" "$(literal "$file")") || exit 0
    case "$action" in
        open) open_path "$file" ;;
        folder) open_path "$(dirname -- "$file")" ;;
        path) printf %s "$file" | wl-copy --type text/plain ;;
    esac
) </dev/null >/dev/null 2>&1 &
disown
