#!/usr/bin/env bash
# caelestia4: the volume keys (hypr/hyprland/keybinds.lua). One press changes the volume by Nexus > Audio > Volume step
# and stops at Highest volume. It reads them from Caelestia's shell.json at each press, so a change counts at once, and
# the keys work without the shell and on the lock screen too.
# Usage: volume.sh up | down
case "${1:-}" in
    up) sign=+ ;;
    down) sign=- ;;
    *) echo "Usage: $0 up | down" >&2; exit 2 ;;
esac

# Fractions in the file (0.1 is 10 %), Caelestia's defaults for what isn't set (Config/serviceconfig.hpp), the bounds
# of the two Nexus rows (nexus/registry/RegAudio.qml) for what was written by hand
step=10 highest=1
read -r step highest < <(jq -r '
    def within($default; $low; $high): if type == "number" then [[., $low] | max, $high] | min else $default end;
    (.services | objects) // {} |
    "\(.audioIncrement | within(0.1; 0.01; 0.5) * 100 | round) \(.maxVolume | within(1; 0.5; 2))"
' "${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/shell.json" 2>/dev/null) || { step=10; highest=1; }

# (C: a language that writes 1,5 must not make 1 of 1.5)
LC_ALL=C exec wpctl set-volume -l "$highest" @DEFAULT_AUDIO_SINK@ "$step%$sign"
