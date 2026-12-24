#!/usr/bin/env bash
# caelestia4: tests for the scale X11 programs are told (dots/.config/hypr/hyprland):
#  1. x11scale.lua with a stand-in `hl`: published once per change, after a reload too, never while an event is handled
#  2. scripts/x11-scale.sh with a stand-in xrdb: what it writes, that it writes nothing when nothing is new, the last of
#     two at once wins, and that it does nothing and exits 0 without xrdb, a display or good numbers
# Offline: never hyprctl, xrdb or an X server. Without lua part 1 is skipped with a note (CI=true: a failure).
# Usage: tools/tests/x11-scale/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-x11-scale.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

lua=$(command -v lua5.4 || command -v lua || true)
if [[ -n $lua ]]; then
  env -i PATH=/usr/bin:/bin HOME="$T" "$lua" tools/tests/x11-scale/x11scale.lua "$PWD/dots/.config/hypr" || fails=$((fails + 1))
elif [[ "${CI:-}" == true ]]; then bad "lua is not installed"
else echo "skip: lua is not installed"; fi

script="$PWD/dots/.config/hypr/hyprland/scripts/x11-scale.sh"
[[ -x $script ]] && ok "the script is executable" || bad "x11-scale.sh is not executable"
# The stand-in keeps the server's resources in $T/db, as xrdb -query prints them, and counts the writes
mkdir -p "$T/bin" "$T/run"
cat >"$T/bin/xrdb" <<EOF
#!/usr/bin/env bash
[[ -e "$T/slow" ]] && sleep 0.3
case "\$*" in
  -query) cat "$T/db" 2>/dev/null ;;
  "-nocpp -merge -")
    echo w >>"$T/writes"; new=\$(cat); touch "$T/db"
    while IFS= read -r l; do grep -v "^\${l%%:*}:" "$T/db" >"$T/db.new"; mv "$T/db.new" "$T/db"; done <<<"\$new"
    printf '%s\n' "\$new" >>"$T/db" ;;
  *) echo "\$*" >>"$T/unexpected" ;;
esac
EOF
chmod +x "$T/bin/xrdb"
scale() { env -i PATH="$T/bin:/usr/bin:/bin" DISPLAY=:none HOME="$T" XDG_RUNTIME_DIR="$T/run" "$script" "$@"; }
db() { LC_ALL=C sort "$T/db" 2>/dev/null | tr '\t\n' '  '; }
writes() { wc -l <"$T/writes" 2>/dev/null || echo 0; }

printf 'XTerm*font:\tmono\n' >"$T/db"
scale 144 36 Some-Cursor
[[ $(db) == *"Xcursor.size: 36 Xcursor.theme: Some-Cursor Xft.dpi: 144 "* && $(db) == *"XTerm*font: mono "* ]] &&
  ok "the dpi, cursor size and theme are added, other resources stay" || bad "resources: $(db)"
scale 144 36 Some-Cursor
[[ $(writes) == 1 ]] && ok "the same again writes nothing" || bad "the same values were written again"
scale 192 48 Some-Cursor
[[ $(db) == *"Xft.dpi: 192 "* && $(db) != *144* && $(writes) == 2 ]] && ok "a new scale replaces the old one" || bad "new scale: $(db)"
scale 192 48 $'x\nXft.dpi: 1' || true
[[ $(db) == *"Xft.dpi: 192 "* && $(db) != *"Xft.dpi: 1 "* ]] && ok "a theme name can't add a line of its own" || bad "theme: $(db)"
touch "$T/slow"
scale 96 24 Some-Cursor &
# (once the first one's wish is there: the second is the last one asked for)
for _ in {1..200}; do grep -qx 96 "$T/run/caelestia4-x11-scale" && break; sleep 0.05; done
scale 144 36 Some-Cursor; wait
[[ $(db) == *"Xft.dpi: 144 "* ]] && ok "two at once: the last one wins" || bad "two at once: $(db)"
rm "$T/slow"

before=$(db)
mkdir "$T/without"
for tool in bash env timeout; do ln -s "$(command -v $tool)" "$T/without/$tool"; done
quiet() { # quiet WHAT CMD...: exit 0, no output, no change
  local out what=$1; shift
  if out=$("$@" 2>&1) && [[ -z $out && $(db) == "$before" ]]; then ok "$what: nothing done, exit 0"; else bad "$what: $out"; fi
}
quiet "without xrdb" env -i PATH="$T/without" DISPLAY=:none HOME="$T" XDG_RUNTIME_DIR="$T/run" "$script" 120 30 Some-Cursor
quiet "without a display" env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T" XDG_RUNTIME_DIR="$T/run" "$script" 120 30 Some-Cursor
quiet "with a dpi that isn't a number" scale '1; id' 30 Some-Cursor
printf '#!/bin/sh\necho "cannot open display" >&2\nexit 1\n' >"$T/bin/xrdb"
quiet "with no X server there" scale 120 30 Some-Cursor
[[ ! -e "$T/unexpected" ]] || bad "xrdb was run with: $(cat "$T/unexpected")"

if ((fails)); then echo "x11-scale tests: $fails FAILED"; exit 1; fi
echo "x11-scale tests: OK"
