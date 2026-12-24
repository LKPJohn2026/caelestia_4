#!/usr/bin/env bash
# caelestia4: download a random wallpaper and apply it (settings app > Appearance > Wallpaper).
# Usage: random-wallpaper.sh <wallhaven|konachan|yandere> [min-w min-h [ratio-w ratio-h]]
#   min-w/min-h  "Only wallpapers that fill my screen": at least this size (0 0 = any size)
#   ratio-w/h    "Prefer my screen's shape": the screen's size, read at runtime (reduced to its ratio);
#                omitted = any landscape
# Priority: 1) exactly the monitor's resolution (when a size is given), 2) the screen's shape (aspect ratio),
# 3) the closest shape / any landscape. Servers filter where they can (Wallhaven `resolutions=`, `ratios=`,
# `atleast=`; Moebooru `width:>= height:>=`); for Moebooru the shape is ranked in a batch of 100 random posts.
# Saved to <Pictures>/Wallpapers/random_wallpaper[-1].<ext> like end-4's scripts (alternating, so the new file never
# replaces the one in use), then applied with switchwall.sh. One status line per step; exit 2 = nothing matched,
# 1 = failed (site unreachable, download or switchwall.sh). Nexus shows the last line, so they are in its language.
# DRYRUN=1 stops before downloading.
set -uo pipefail
source "$(dirname "$0")/tr.sh"
source=${1:-wallhaven} minw=${2:-0} minh=${3:-0} rw=${4:-0} rh=${5:-0}
ua="caelestia4-wallpaper/1.0"
# Only https, also for the link in the API's reply (curl would fetch a file://, gopher:// or plain http:// one as well)
proto=(--proto "=https" --proto-redir "=https")
dir="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Wallpapers"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
switchwall="$(dirname "$0")/../colors/switchwall.sh"
mkdir -p "$dir"
# One line per request ("try", and "fail" when curl failed): the requests run in subshells, so a file counts them
net=$(mktemp) || exit 1
trap 'rm -f -- "$net"' EXIT

gcd() { local a=$1 b=$2; while (( b )); do local t=$b; b=$((a % b)); a=$t; done; echo "$a"; }
ratio="" target=0
if (( rw > 0 && rh > 0 )); then
  g=$(gcd "$rw" "$rh"); ratio="$((rw / g))x$((rh / g))"
  target=$(echo "scale=6; $rw / $rh" | bc)
fi
sizeq="" sizetags=""
(( minw > 0 )) && sizeq="&atleast=${minw}x${minh}" && sizetags="width:>=$minw height:>=$minh"
tier=""
# The site's name as it writes it
case "$source" in
  wallhaven) site="Wallhaven" ;;
  konachan) site="Konachan" ;;
  yandere) site="yande.re" ;;
  *) tr_ "Unknown source: %1" "$source"; echo; exit 1 ;;
esac
say() { printf '%s\n' "$1"; }

say "$(tr_ "Searching %1…" "$site")"
wallhaven() { # wallhaven <extra query> -> "path WxH"
  echo try >> "$net"
  { curl -fsS "${proto[@]}" -m 20 -A "$ua" "https://wallhaven.cc/api/v1/search?categories=110&purity=100&sorting=random$1" || echo fail >> "$net"; } \
    | jq -r '.data[0] // empty | "\(.path) \(.resolution)"'
}
moebooru() { # moebooru <host> <tags> <limit> <jq filter on the post list> -> "url WxH tier"
  echo try >> "$net"
  { curl -fsS "${proto[@]}" -m 20 -A "$ua" -G "https://$1/post.json" --data-urlencode "tags=rating:safe order:random $2" --data-urlencode "limit=$3" || echo fail >> "$net"; } \
    | jq -r "$4 // empty | \"\\(.file_url) \\(.width)x\\(.height) \\(.t // \"\")\""
}

case "$source" in
  wallhaven)
    (( minw > 0 )) && read -r link size < <(wallhaven "&resolutions=${minw}x${minh}") && tier=$(tr_ "exact size")
    [[ -z "${link:-}" && -n "$ratio" ]] && read -r link size < <(wallhaven "&ratios=$ratio$sizeq") && tier=$(tr_ "same shape: %1" "${ratio/x/:}")
    [[ -z "${link:-}" ]] && read -r link size < <(wallhaven "&ratios=landscape$sizeq") && tier=$(tr_ "landscape")
    ;;
  konachan | yandere)
    host=$([[ $source == konachan ]] && echo konachan.net || echo yande.re)
    (( minw > 0 )) && read -r link size t < <(moebooru "$host" "width:$minw height:$minh" 20 '.[0]') && tier=$(tr_ "exact size")
    if [[ -z "${link:-}" ]]; then
      if [[ -n "$ratio" ]]; then
        # 100 random (large enough) posts: landscape ones ranked by how close their shape is to the screen's;
        # within 2 % counts as the same shape
        read -r link size t < <(moebooru "$host" "$sizetags" 100 \
          "[.[] | select(.width > .height) | . + {d: (((.width / .height) - $target | fabs) / $target)}] | sort_by(.d) | .[0] | if . then . + {t: (if .d < 0.02 then \"same\" else \"closest\" end)} else empty end")
        [[ "${t:-}" == same ]] && tier=$(tr_ "same shape: %1" "${ratio/x/:}") || tier=$(tr_ "closest shape")
      else
        # Moebooru can't filter orientation; portrait looks wrong as a wallpaper
        read -r link size t < <(moebooru "$host" "$sizetags" 50 '[.[] | select(.width > .height)][0]')
        tier=$(tr_ "landscape")
      fi
    fi
    ;;
esac

if [[ -z "${link:-}" ]]; then
  # Every request failed: the network or the site is down, which isn't "nothing matched"
  tries=$(command grep -c try "$net") fails=$(command grep -c fail "$net")
  (( tries > 0 && fails == tries )) && { say "$(tr_ "Can't reach %1" "$site")"; exit 1; }
  if (( minw > 0 )); then say "$(tr_ "No wallpaper of %1 or larger on %2 right now" "${minw}×${minh}" "$site")"
  else say "$(tr_ "%1 returned nothing" "$site")"; fi
  exit 2
fi

# The site picks the link and its extension (part of the file name): https only, a plain extension
ext="${link##*.}"; ext="${ext%%\?*}"
[[ "$link" =~ ^https://[^[:space:][:cntrl:]]+$ ]] || { say "$(tr_ "%1 gave a link that isn't https: not downloaded" "$site")"; exit 1; }
[[ "$ext" =~ ^[A-Za-z0-9]{1,5}$ ]] || { say "$(tr_ "%1 gave a link with no usable file type: not downloaded" "$site")"; exit 1; }

[[ -n "${DRYRUN:-}" ]] && { echo "Would download ${size/x/×} [$tier]: $link"; exit 0; } # testing

path="$dir/random_wallpaper.$ext"
[[ "$path" == "$(jq -r '.background.wallpaperPath' "$cfg" 2>/dev/null)" ]] && path="$dir/random_wallpaper-1.$ext"

say "$(tr_ "Downloading %1 (%2)…" "${size/x/×}" "$tier")"
curl -fsS "${proto[@]}" -m 120 -A "$ua" -o "$path" "$link" || { say "$(tr_ "Download failed")"; exit 1; }
say "$(tr_ "Applying…")"
"$switchwall" --image "$path" >/dev/null 2>&1 || { say "$(tr_ "Couldn't apply the wallpaper (switchwall.sh failed)")"; exit 1; }
say "$(tr_ "Done: %1 from %2 (%3)" "${size/x/×}" "$site" "$tier")"
