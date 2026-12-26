# shellcheck shell=bash
# caelestia4 VM guest (tools/vm/vm.sh), sourced by what reaches the session over ssh: the running session's display and
# locale, taken from the user's systemd manager, so that qs and hyprctl find it.
eval "$(systemctl --user show-environment | grep -E '^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|XDG_CURRENT_DESKTOP|QML_IMPORT_PATH|LANG)=' | sed 's/^/export /')"
