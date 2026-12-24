#!/usr/bin/env bash
# caelestia4: the session's XDG_DATA_DIRS (dots/.config/uwsm/env-hyprland) lists each data dir once. A dir written
# with a trailing slash (/etc/profile.d/flatpak.sh adds "/usr/share/") counts as the same dir: listed twice, every app
# in it was read twice and the shell's app objects were swapped out at each rescan, which crashed the launcher.
# The env file is sourced by sh with a fake HOME and a given XDG_DATA_DIRS; nothing else runs.
# Usage: tools/tests/uwsm-env/run.sh
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
env_file="$repo/dots/.config/uwsm/env-hyprland"
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

dirs_for() { env -i HOME=/h PATH="$PATH" XDG_DATA_DIRS="$1" sh -c '. "$1" >/dev/null 2>&1; printf %s "$XDG_DATA_DIRS"' sh "$env_file"; }
base=/h/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share

check() { # name input expected
  local got; got=$(dirs_for "$2")
  if [[ "$got" == "$3" ]]; then ok "$1"; else bad "$1: got '$got', want '$3'"; fi
}

check "unset gives the flatpak and system dirs" "" "$base"
check "flatpak profile's trailing-slash dirs are not listed again" \
  "/h/.local/share/flatpak/exports/share/:/var/lib/flatpak/exports/share/:/usr/local/share/:/usr/share/" "$base"
check "several trailing slashes, empty entries and repeats dropped, order kept" \
  "/opt/a//::/opt/b:/opt/a:/usr/share///" "$base:/opt/a:/opt/b"
check "the root dir stays /" "/" "$base:/"

# The pointer's theme: the one the Hyprland config sets, and no size (X11 programs would take it as device pixels)
cursor=$(env -i HOME=/h PATH="$PATH" sh -c '. "$1" >/dev/null 2>&1; printf "%s|%s" "$XCURSOR_THEME" "${XCURSOR_SIZE-none}"' sh "$env_file")
theme=$(sed -n 's/^cursorTheme = "\(.*\)"$/\1/p' "$repo/dots/.config/hypr/hyprland/variables.lua")
if [[ -n "$theme" && "$cursor" == "$theme|none" ]]; then ok "XCURSOR_THEME is variables.lua's cursorTheme, no XCURSOR_SIZE"
else bad "the cursor: got '$cursor', want '$theme|none'"; fi

if (( fails )); then echo "$fails failed"; exit 1; fi
echo "uwsm-env: OK"
