#!/usr/bin/env bash
# caelestia4: tests for scripts/caelestia4/hyprlock-layout.sh, which writes hyprlock's layout.conf for the screens in use.
# hyprlock draws in device pixels, so the layouts' sizes must come out multiplied by the scale, and exactly as they are
# at scale 1. A stand-in hyprctl and magick, a fake HOME; never runs hyprlock or asks the real Hyprland.
# Usage: tools/tests/hyprlock-layout/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
script="$repo/dots/.config/quickshell/ii/scripts/caelestia4/hyprlock-layout.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-hyprlock-layout.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

conf="$T/home/.config/hypr/hyprlock"
mkdir -p "$T/bin" "$conf"
cp "$repo/dots/.config/hypr/hyprlock/"layout-{full,compact}.conf "$conf/"
printf '#!/bin/sh\ncat "%s/monitors"\n' "$T" >"$T/bin/hyprctl"
cat >"$T/bin/magick" <<'EOF'
#!/usr/bin/env bash
dst=${*: -1}
cp -- "${1%"[0]"}" "${dst#PNG:}"
EOF
chmod +x "$T/bin/"*

screens() { # screens "NAME W H SCALE TRANSFORM"...: the layout for these
  local s; local -a f; : >"$T/lines"
  for s in "$@"; do
    read -ra f <<<"$s"
    printf '{"name":"%s","width":%s,"height":%s,"scale":%s,"transform":%s}\n' "${f[@]}" >>"$T/lines"
  done
  jq -s . "$T/lines" >"$T/monitors"
  env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home" bash "$script"
}
# value WIDGET-TEXT KEY: the key's value in the block that has that text
value() { awk -v t="$1" -v k="$2" 'BEGIN { RS = ""; FS = "\n" } index($0, t) { for (i = 1; i <= NF; i++) if ($i ~ "^ *" k " *=") { sub(/^[^=]*= */, "", $i); print $i; exit } }' "$conf/layout.conf"; }
expect() { # expect WHAT GOT WANT
  if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1: got '$2', want '$3'"; fi
}

screens "a 1920 1080 1 0"
cmp -s "$conf/layout.conf" "$conf/layout-full.conf" && ok "scale 1: the full layout as it is" || bad "scale 1 changed the full layout"
screens "a 1080 1920 1.0 0"
cmp -s "$conf/layout.conf" "$conf/layout-compact.conf" && ok "scale 1, a portrait screen: the compact one as it is" || bad "scale 1 changed the compact layout"

screens "a 3840 2160 2 0"
expect "scale 2: the panel" "$(value '$surface_panel' size)" "3560, 1660"
expect "scale 2: round ends stay" "$(value 'input-field {' rounding)" "-1"
expect "scale 2: the password field" "$(value 'input-field {' size)" "840, 120"
expect "scale 2: its dots are parts of its height" "$(value 'input-field {' dots_size)" "0.22"
expect "scale 2: the clock" "$(value 'date +%H' font_size)" "300"
expect "scale 2: a position with the column" "$(value 'cards/weather.sh' position)" '-$col, 640'
expect "scale 2: the column" "$(sed -n 's/^\$col = //p' "$conf/layout.conf")" "1200"
expect "scale 2: a refresh time isn't a size" "$(value 'cards/weather.sh' text)" 'cmd[update:600000] $cards/weather.sh'
expect "scale 2: layers stay" "$(value '$surface_panel' zindex)" "0"

screens "a 2560 1440 1.25 0"
expect "a fractional scale: whole pixels, away from zero" "$(value 'text = person' position) $(value 'text = person' font_size)" "0, -138 68"
[[ -n "$(value 'cards/weather.sh' text)" ]] && ok "with room for the full layout at that scale" || bad "not the full layout"
screens "a 2880 1800 2 0"
expect "a dense laptop: many pixels, but no room for three columns" "$(value '$surface_panel' size)" "920, 1220"
screens "a 1440 2560 2 1"
expect "a rotated screen's sides are swapped" "$(value '$surface_panel' size)" "920, 1220"
screens "a 1280 720 2 0"
expect "a scale the centre column has no room for: what fits" "$(value '$surface_panel' size)" "502, 665"

screens "a 3840 2160 2 0" "b 1280 1024 1 0"
expect "mixed screens: a layout each, at the smallest scale" "$(value 'monitor = a' size) $(value 'monitor = b' size)" "1780, 830 460, 610"
field() { sed -n '/^input-field {/,/^}/p' "$conf/layout.conf"; }
[[ $(field | grep -c '^input-field') == 1 && $(field) == "$(sed -n '/^input-field {/,/^}/p' "$conf/layout-full.conf")" ]] &&
  ok "one password field, on every screen, at that scale" || bad "the password field: $(field)"
screens "a 3840 2160 2 0" "b 2560 2048 2 0"
expect "mixed layouts at one scale: that scale, the field too" "$(value 'monitor = a' size) $(field | sed -n 's/^ *size = //p')" "3560, 1660 840, 120"

printf 'x' >"$T/home/.face"
screens "a 3840 2160 2 0"
expect "the avatar's picture" "$(value 'image {' size) at $(value 'image {' position)" "224 at 0, -220"
grep -q 'text = person' "$conf/layout.conf" && bad "the person symbol is under the picture" || ok "in place of the person symbol"

screens "a/e 3840 2160 1 0" "b 1280 1024 1 0"
expect "a name that isn't a plain one isn't used" "$(grep -q 'monitor = ?' "$conf/layout.conf" && echo '?') $(grep -c 'a/e' "$conf/layout.conf")" "? 0"
screens "a 3840 2160 2 0"
for odd in '[{"name":"FALLBACK","width":1920,"height":1080,"scale":1,"transform":0}]' '[]' '{}' 'nonsense' \
  '[{"name":"a","width":0,"height":0,"scale":1,"transform":0}]' '[{"name":"a","width":null}]'; do
  printf '%s' "$odd" >"$T/monitors"
  env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home" bash "$script"
  expect "no real screen ($odd): the last layout stays" "$(value '$surface_panel' size)" "3560, 1660"
done

before=$(cat "$conf/layout.conf")
printf '#!/bin/sh\nexit 1\n' >"$T/bin/hyprctl"
env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home" bash "$script"
[[ "$(cat "$conf/layout.conf")" == "$before" ]] && ok "no answer from Hyprland: the last layout stays" || bad "the last layout was lost"

if ((fails)); then echo "hyprlock-layout tests: $fails FAILED"; exit 1; fi
echo "hyprlock-layout tests: OK"
