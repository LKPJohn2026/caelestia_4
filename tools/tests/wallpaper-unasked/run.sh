#!/usr/bin/env bash
# caelestia4: a wallpaper nobody picked (services/WallpaperShuffle.qml: switchwall.sh --unasked) leaves alone what the
# user chose.
#  1. scripts/colors/switchwall.sh --unasked --image: the wallpaper is the new one, the accent colour stays and the
#     colours are made from it, with caelestia-cli and without; no question about its size. Without an accent colour the
#     colours come from the wallpaper. A wallpaper that is picked (no --unasked) clears the accent and asks, as before.
#  2. scheme.py accent tells caelestia-cli a wallpaper that came this way, without making colours from it, so its
#     colours are the right ones when the accent is cleared; one it knows already is left as it is.
#  3. The shell calls it so (static).
# A fake HOME, a PATH of stubs and a few real tools, and stand-ins for caelestia-cli's Python modules.
# Usage: tools/tests/wallpaper-unasked/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
ii="$repo/dots/.config/quickshell/ii"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
is() { [[ "$2" == "$3" ]] && ok "$1" || bad "$1: got '$2', wanted '$3'"; } # is WHAT GOT WANTED

bin="$tmp/bin" home="$tmp/home" log="$tmp/calls" walls="$tmp/walls" cfg="$tmp/home/.config/illogical-impulse/config.json"
mkdir -p "$bin" "$walls" "$(dirname "$cfg")"
for t in bash sh jq sed cat mv mkdir chmod dirname readlink basename xargs tr date sleep rm grep env echo python3; do
  ln -s "$(type -P "$t")" "$bin/$t" # (echo is also a builtin)
done
stub() { printf '#!/bin/sh\necho "%s $*" >>"%s"\n%s\n' "${2##*/}" "$log" "${3:-}" >"$1/$2"; chmod +x "$1/$2"; }
for t in notify-send matugen pkill gsettings kitty uwsm-app caelestia; do stub "$bin" "$t"; done
stub "$bin" bc 'cat >/dev/null; echo 0'
stub "$bin" identify 'echo 10'
stub "$bin" hyprctl 'case "$1" in monitors) echo "[{\"focused\":true,\"scale\":1,\"x\":0,\"y\":0,\"width\":20,\"height\":20}]";; *) echo "{\"x\":0,\"y\":0}";; esac'
scheme="$home/.config/quickshell/ii/modules/caelestia/utils/scripts"
mkdir -p "$scheme"
stub "$scheme" scheme.py '[ "$1" != smart ]'
printf x >"$walls/old.png"; printf x >"$walls/new.png"

# switch ACCENT ARG...: with that accent colour saved and "Fit wallpapers to the screen" off; the calls in $log
switch() {
  jq -n --arg a "$1" --arg w "$walls/old.png" '{background: {wallpaperPath: $w, wallpaperFit: {enable: false}, widgets: {clock: {cookie: {aiStyling: false}}}},
    appearance: {palette: {type: "scheme-tonal-spot", accentColor: $a}, wallpaperTheming: {enableAppsAndShell: true}}}' >"$cfg"
  shift
  : >"$log"
  # (the pipe ends when the question's process in the background has ended too)
  env -i PATH="$bin" HOME="$home" LANG=C.UTF-8 bash "$ii/scripts/colors/switchwall.sh" --mode dark "$@" 2>&1 | cat >"$tmp/out" || true
}
saved() { jq -r '[.background.wallpaperPath, .appearance.palette.accentColor] | join(" ")' "$cfg"; }
colours() { grep '^scheme.py' "$log" | grep -v ' smart$' || true; }

# 1. switchwall.sh
switch "#ff8800" --unasked --image "$walls/new.png"
is "it comes, the accent colour stays" "$(saved)" "$walls/new.png #ff8800"
is "the colours are made from the accent" "$(colours)" "scheme.py accent #ff8800 --mode dark --variant scheme-tonal-spot"
grep -q '^notify-send' "$log" && bad "it asked: $(cat "$log")" || ok "no question about its size"
switch "" --unasked --image "$walls/new.png"
is "without an accent colour" "$(saved) $(colours | head -n 1)" "$walls/new.png  scheme.py wall $walls/new.png"
switch "#ff8800" --image "$walls/new.png"
is "one that is picked clears it" "$(saved) $(colours | head -n 1)" "$walls/new.png  scheme.py wall $walls/new.png"
grep -q '^notify-send Upscale' "$log" && ok "and is asked about" || bad "no question for one that is picked"
rm "$bin/caelestia"
switch "#ff8800" --unasked --image "$walls/new.png"
is "without caelestia-cli too" "$(saved) $(grep '^matugen' "$log")" \
  "$walls/new.png #ff8800 matugen --source-color-index 0 color hex #ff8800 --mode dark --type scheme-tonal-spot"

# 2. scheme.py, with stand-ins for what it takes from caelestia-cli
mods="$tmp/mods" state="$home/.local/state/caelestia/wallpaper"
mkdir -p "$mods/caelestia/utils/material" "$mods/materialyoucolor" "$mods/caelestia/data/schemes" "$state"
touch "$mods/caelestia/__init__.py" "$mods/caelestia/utils/__init__.py" "$mods/caelestia/utils/material/__init__.py" "$mods/materialyoucolor/__init__.py"
cat >"$mods/caelestia/utils/paths.py" <<'PY'
import os
from pathlib import Path
state = Path(os.environ["HOME"]) / ".local/state/caelestia/wallpaper"
wallpaper_path_path, wallpaper_link_path, wallpaper_thumbnail_path = state / "path.txt", state / "current", state / "thumbnail.jpg"
wallpapers_cache_dir = Path(os.environ["HOME"]) / ".cache/caelestia/wallpapers"
def compute_hash(path): return "hash-of-" + Path(path).name
PY
cat >"$mods/caelestia/utils/wallpaper.py" <<'PY'
def get_thumb(wall, cache):
    if wall.suffix == ".svg":
        raise OSError("cannot identify image file")
    return cache / "thumbnail.jpg"
PY
cat >"$mods/caelestia/utils/scheme.py" <<'PY'
class Scheme:
    flavour, variant = "default", "tonalspot"
    mode, colours = property(lambda self: self._mode), property(lambda self: self._colours)
    def save(self): pass
def get_scheme(): return Scheme()
PY
echo 'def gen_scheme(scheme, colour): return {"primary": colour}' >"$mods/caelestia/utils/material/generator.py"
echo 'def apply_colours(colours, mode): print("colours", colours["primary"], mode)' >"$mods/caelestia/utils/theme.py"
printf 'class Hct:\n    @staticmethod\n    def from_int(n): return hex(n)\n' >"$mods/materialyoucolor/hct.py"
accent() { # accent WALLPAPER: scheme.py accent with that wallpaper saved
  jq --arg w "$1" '.background.wallpaperPath = $w' "$cfg" >"$cfg.new" && mv "$cfg.new" "$cfg"
  env -i PATH="$bin" HOME="$home" LANG=C.UTF-8 PYTHONPATH="$mods" PYTHONDONTWRITEBYTECODE=1 \
    python3 "$ii/modules/caelestia/utils/scripts/scheme.py" accent "#ff8800" --mode light 2>&1
}
known() { echo "$(cat "$state/path.txt") $(readlink "$state/current") $(readlink "$state/thumbnail.jpg")"; }
thumbs="$home/.cache/caelestia/wallpapers"
printf '%s' "$walls/old.png" >"$state/path.txt"; ln -s "$walls/old.png" "$state/current"; ln -s "$thumbs/hash-of-old.png/thumbnail.jpg" "$state/thumbnail.jpg"
is "scheme.py: the colours are the accent's, once" "$(accent "$walls/new.png")" "colours 0xffff8800 light"
is "and caelestia-cli knows the new wallpaper" "$(known)" "$walls/new.png $walls/new.png $thumbs/hash-of-new.png/thumbnail.jpg"
before=$(stat -c %i:%y "$state/path.txt" "$state/current"); accent "$walls/new.png" >/dev/null
is "one it knows is left as it is" "$(stat -c %i:%y "$state/path.txt" "$state/current")" "$before"
printf x >"$walls/drawing.svg"
is "one it can't read is no failure" "$(accent "$walls/drawing.svg") $(cat "$state/path.txt")" "colours 0xffff8800 light $walls/new.png"

# 3. The shell
shared=$(sed -n '/function setShared(/,/^    }/p' "$ii/modules/caelestia/adapters/Wallpapers.qml")
grep -q 'unasked ? \["--unasked"\] : \[\]' "$ii/services/Wallpapers.qml" && grep -q 'E4.Wallpapers.apply(path, .*, true);' <<<"$shared" &&
  [[ $(grep -rl --include=*.qml -- '--unasked' "$ii") == "$ii/services/Wallpapers.qml" ]] &&
  ok "the wallpaper that changes by itself comes as one nobody picked" || bad "setShared() doesn't use --unasked"

if ((fails)); then echo "wallpaper-unasked tests: $fails FAILED"; exit 1; fi
echo "wallpaper-unasked tests: OK"
