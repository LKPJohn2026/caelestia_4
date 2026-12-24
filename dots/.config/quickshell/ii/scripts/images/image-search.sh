#!/usr/bin/env bash
# caelestia4: searches for a picture with Google Lens (the region selector's Search action, Super+Shift+A).
#   image-search.sh [--remove] [--crop WxH+X+Y] FILE
# --remove: FILE is a temporary one, removed whatever happens. --crop: only this part of it
# The picture goes from the browser straight to Google: a small page, readable only by this user, holds it and posts
# Lens's own upload form. It used to go to uguu.se first, a public file host, where anyone with the link could open it
# for hours. Only another address set in Nexus (Image search address) still needs that: such an address takes a link
# to a picture that is on the web, so there is no other way to use one.

source "$(dirname "$(readlink -f "$0")")/../caelestia4/tr.sh"

CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
LENS_FORM="https://lens.google.com/v3/upload"
UPLOAD="https://uguu.se/upload"
PAGE_LIFE="${CAELESTIA4_SEARCH_PAGE_LIFE:-60}" # seconds until the page is removed: a browser may have to start first

remove=0 crop=() work="" small="" page="" converting=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --remove) remove=1; shift ;;
        --crop) crop=(-crop "$2" +repage); shift 2 ;;
        *) break ;;
    esac
done
image=${1:-}

# shellcheck disable=SC2317,SC2329 # run by the trap
clean() {
    [[ -n "$converting" ]] && kill "$converting" 2>/dev/null && wait "$converting" 2>/dev/null
    [[ $remove -eq 1 ]] && rm -f -- "$image"
    [[ -n "$work" ]] && rm -f -- "$small" "$page" && rmdir -- "$work"
}
trap clean EXIT
trap 'exit 1' HUP INT TERM
fail() { notify-send -a Shell "$(tr_ "Couldn't search for the picture")" "$1"; exit 1; }

[[ -s "$image" ]] || fail "$(tr_ "The picture is empty")"
umask 077
work=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/caelestia4-search.XXXXXX") || fail "$(tr_ "No room for a temporary file")"
small="$work/image.jpg"
page="$work/search.html"

# Lens makes it smaller anyway; -strip leaves out whatever the file says about itself. In the background, as only
# waiting for it lets a signal through
magick "$image" "${crop[@]}" -resize '1600x1600>' -background white -flatten -strip -quality 90 "$small" 2>/dev/null &
converting=$!
wait "$converting" || fail "$(tr_ "The picture couldn't be read")"
converting=""
[[ $remove -eq 1 ]] && rm -f -- "$image"

# In the default browser: xdg-open would give a page on disk to whatever opens .html files, an editor perhaps.
# uwsm-app: a browser started here is not part of the shell, which would close it when it restarts
# Called in the background: for some browsers it only returns when the browser ends
open_url() {
    local browser
    browser=$(xdg-settings get default-web-browser 2>/dev/null)
    if [[ "$browser" == *.desktop ]] && command -v uwsm-app >/dev/null; then uwsm-app -- "$browser" "$1"
    elif [[ "$browser" == *.desktop ]] && command -v gtk-launch >/dev/null; then gtk-launch "$browser" "$1"
    else xdg-open "$1"; fi
}

engine=$(jq -r '.search.imageSearch.imageSearchEngineBaseUrl // empty' "$CONFIG_FILE" 2>/dev/null)
if [[ -n "$engine" && ! "$engine" =~ ^https?://lens\.google\.com(/|$) ]]; then
    link=$(curl -sf --max-time 60 -F "files[]=@$small" "$UPLOAD" | jq -r '.files[0].url // empty')
    [[ "$link" == https://* ]] || fail "$(tr_ "The picture couldn't be uploaded")"
    open_url "$engine$link" </dev/null >/dev/null 2>&1 &
    exit
fi

{
    printf '<!DOCTYPE html><meta charset="utf-8"><meta name="referrer" content="no-referrer"><title>Google Lens</title>'
    printf '<body style="background:#111;color:#eee;font:16px system-ui;display:grid;place-items:center;height:90vh">%s' \
        "$(tr_ "Searching with Google Lens…")"
    printf '<form method="post" enctype="multipart/form-data" action="%s"><input type="file" name="encoded_image" hidden></form>' \
        "$LENS_FORM"
    printf '<script>const b=Uint8Array.from(atob("'
    base64 -w0 "$small"
    printf '"),c=>c.charCodeAt(0)),d=new DataTransfer();d.items.add(new File([b],"image.jpg",{type:"image/jpeg"}));'
    printf 'const f=document.forms[0];f.encoded_image.files=d.files;f.submit()</script>'
} > "$page"

open_url "file://$page" </dev/null >/dev/null 2>&1 &
# Waited for in a way that a signal can interrupt, so the page never outlives this script
sleep "$PAGE_LIFE" &
wait $!
