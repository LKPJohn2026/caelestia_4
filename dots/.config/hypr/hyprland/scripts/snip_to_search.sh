#!/usr/bin/env bash
# Super+Shift+A while the shell isn't running: pick a region, search for it with Google Lens
# caelestia4: the shell's own script does the search (straight to Google, not over a public file host)
image="${XDG_RUNTIME_DIR:-/tmp}/caelestia4-search.png"
region=$(slurp) || exit 0
grim -g "$region" "$image" || { rm -f -- "$image"; exit 1; }
exec "$HOME/.config/quickshell/ii/scripts/images/image-search.sh" --remove "$image"
