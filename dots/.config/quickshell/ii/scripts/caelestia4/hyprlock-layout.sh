#!/usr/bin/env bash
# caelestia4: write hypr/hyprlock/layout.conf, which hyprlock.conf sources: the three-column layout on a screen with room
# for it, the centre column alone on any other. hyprlock's sizes are device pixels (its surface is the output's full
# resolution, whatever the scale) and it never scales them, so the layouts' sizes are for scale 1 and are multiplied
# here by the screen's scale; `width`/`height`, swapped on a rotated output, decide which layout has room then.
# One factor for all screens, the smallest scale in use, as they share the password field: a dense screen beside a
# scale 1 one stays small, but nothing is cut off or overlaps. A screen too small for the centre column at its scale
# (460x660 with its offset) lowers the factor to what fits. FALLBACK, Hyprland's stand-in while every screen is off, says
# nothing about the one that comes back; a name goes into sed and the layout only when it is a plain one.
# A widget names one monitor or all of them, so screens that differ mean one copy of the layout per screen. The password
# field then stays unnamed (it is the same in both layouts): a screen that appears during the lock, or comes back under
# another connector, always has it. Runs before each lock: whatever goes wrong here keeps the file there is, and hyprlock
# still starts.
dir="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprlock"
out="$dir/layout.conf"
[[ -f "$dir/layout-full.conf" && -f "$dir/layout-compact.conf" ]] || exit 0 # an install from before these files
monitors=$(timeout 2 hyprctl monitors -j 2>/dev/null) &&
    list=$(jq -r 'map(select(.name != "FALLBACK" and .width > 0 and .height > 0)
            | (if .transform % 2 == 1 then [.height, .width] else [.width, .height] end) as [$w, $h]
            | {name: (if .name | test("^[A-Za-z0-9._:-]+$") then .name else "?" end), $w, $h,
               s: ([if (.scale | type) == "number" and .scale > 0 then .scale else 1 end, $w / 460, $h / 660] | min)})
        | (map(.s) | min) as $s
        | .[] | "\(.name) \(if .w >= 1820 * $s and .h >= 900 * $s then "full" else "compact" end) \($s)"' <<<"$monitors" 2>/dev/null) &&
    [[ -n "$list" ]] || list=""
factor=$(head -1 <<<"$list" | cut -d' ' -f3)
[[ "$factor" =~ ^[0-9]+(\.[0-9]+)?$ ]] || factor=1

# The layouts' text with every size in it times the factor, in whole pixels (hyprlock reads font_size as an integer).
# rounding = -1 (round ends) isn't a size, and dots_size / dots_spacing are parts of the field's height
scaled() {
    LC_ALL=C awk -v k="$factor" '
        function px(n) { n *= k; return sprintf("%d", n < 0 ? n - 0.5 : n + 0.5) }
        k != 1 && /^[[:space:]]*(size|position|font_size|rounding|border_size|outline_thickness|\$col)[[:space:]]*=/ {
            line = substr($0, 1, index($0, "=")); rest = substr($0, index($0, "=") + 1)
            if (rest ~ /^[[:space:]]*-1[[:space:]]*$/) { print; next }
            while (match(rest, /-?[0-9]+(\.[0-9]+)?/)) {
                line = line substr(rest, 1, RSTART - 1) px(substr(rest, RSTART, RLENGTH))
                rest = substr(rest, RSTART + RLENGTH)
            }
            print line rest; next
        }
        { print }' "$@"
}

tmp="$out.$$"
trap 'rm -f -- "$tmp" "$tmp.face"' EXIT
if [[ -z "$list" ]]; then
    [[ -f "$out" ]] && exit 0 # keep the last one; with none yet, the layout that shows everything
    scaled "$dir/layout-full.conf" >"$tmp" || exit 0
elif [[ $(cut -d' ' -f2 <<<"$list" | sort -u | wc -l) == 1 ]]; then
    scaled "$dir/layout-$(head -1 <<<"$list" | cut -d' ' -f2).conf" >"$tmp" || exit 0
else
    while read -r name layout _; do
        awk '/^input-field \{/ { skip = 1 } !skip { print } skip && /^\}/ { skip = 0 }' "$dir/layout-$layout.conf" |
            scaled | sed -E "s/^([[:space:]]*monitor[[:space:]]*=).*/\1 $name/" >>"$tmp" || exit 0
    done <<<"$list"
    sed -n '/^input-field {/,/^}/p' "$dir/layout-full.conf" | scaled >>"$tmp" || exit 0
fi
# The avatar when there is one, for all screens: it sits at the same place in both layouts. hyprlock doesn't crop, and
# ~/.face can be any picture, so it gets a square copy; with none (no magick, not an image) the person symbol stays.
face="$HOME/.face"
square="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia4/lock-face.png"
if [[ -s "$face" ]]; then
    if [[ ! -s "$square" || "$face" -nt "$square" ]]; then
        mkdir -p "$(dirname "$square")"
        timeout 3 magick "${face}[0]" -auto-orient -gravity center -extent '%[fx:min(w,h)]x%[fx:min(w,h)]' "PNG:$square.$$" 2>/dev/null &&
            mv -f -- "$square.$$" "$square" || { rm -f -- "$square.$$" "$square"; }
    fi
    if [[ -s "$square" ]]; then
        awk 'BEGIN { RS = ""; ORS = "\n\n" } !/text = person/' "$tmp" >"$tmp.face" && mv -f -- "$tmp.face" "$tmp" || exit 0
        scaled >>"$tmp" <<CONF || exit 0
image {
    monitor =
    path = $square
    size = 112
    rounding = -1
    border_size = 0
    position = 0, -110
    halign = center
    valign = center
    zindex = 3
}
CONF
    fi
fi
mv -f -- "$tmp" "$out"
