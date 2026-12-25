#!/usr/bin/env bash
# caelestia4: "Set as wallpaper" in Atlas' right-click menu on pictures and videos (set-wallpaper.sh). Atlas reads its
# own menu entries from ~/.local/share/atlas/actions each time the menu opens, and only a plain Name=, so the label is
# written in the shell's language: by tools/install-main.sh, and by the shell when the language changes.
# An entry without the X-Caelestia4 key is the user's own and stays as it is; so emptying the file removes the entry
# for good.
# Usage: atlas-actions.sh [LANG]   (such as ja_JP; without it the language is the one in the settings, see tr.sh)
set -euo pipefail
command -v atlas >/dev/null || exit 0
source "$(dirname "$(readlink -f "$0")")/tr.sh"
# The shell gives the language: config.json gets it only a moment later
[[ -z "${1:-}" ]] || _tr_match "$1"
dir="$HOME/.local/share/atlas/actions" # Atlas doesn't ask XDG_DATA_HOME
file="$dir/caelestia4-wallpaper.desktop"
[[ ! -e "$file" ]] || grep -q '^X-Caelestia4=' "$file" || exit 0

# Atlas reads it with QSettings, where a value without quotes ends at a ; and one with a comma is a list. It runs Exec
# with /bin/sh, which expands $HOME. No code such as %f is needed: Atlas hands over the
# selected files in ATLAS_SELECTED_PATHS too
name=$(tr_ "Set as wallpaper" | tr -d '\000-\037\177"\\')
# shellcheck disable=SC2016 # (expanded when it runs)
text=$(printf '%s\n' '[Desktop Entry]' 'Type="Service"' 'X-Caelestia4="1"' 'MimeType="image/*;video/*"' "Name=\"$name\"" \
    'Icon="preferences-desktop-wallpaper"' \
    'Exec="exec \"${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/ii/scripts/caelestia4/set-wallpaper.sh\""')
[[ ! -f "$file" || "$(cat "$file")" != "$text" ]] || exit 0
mkdir -p "$dir"
printf '%s\n' "$text" >"$file.$$" && mv -f "$file.$$" "$file"
