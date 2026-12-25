#!/usr/bin/env bash
# caelestia4: the notifications Hyprland's Lua sends (keybinds.lua, specialws.lua, layouts.lua), in the shell's language: the
# compositor only starts this script, and the texts are looked up here.
# Usage: hypr-notice.sh close-key | vm-on | vm-off | specialws-unreadable [REASON] | specialws-malformed APP |
#        specialws-missing NAMES | layout-scrolling | layout-tiled | no-uwsm
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/tr.sh"
notify() { notify-send -a Hyprland "$@"; }
# shellcheck disable=SC2088 # as people write it, not a path to open
apps_file="~/.config/caelestia/cli.json"

case "${1:-}" in
    close-key)
        notify -- "$(tr_ "Alt+F4 doesn't close windows here")" \
            "$(tr_ "Press Super+Q to close a window. Alt+F4 is for Windows virtual machines.")"
        ;;
    vm-on)
        notify -- "$(tr_ "Virtual machine mode is on")" \
            "$(tr_ "Shortcuts are off. Press Super+Alt+F1 to turn them back on.")"
        ;;
    vm-off) notify -- "$(tr_ "Virtual machine mode is off")" "$(tr_ "The shortcuts work again.")" ;;
    specialws-unreadable) # REASON is the JSON reader's own message (English: where the mistake is)
        notify -u critical -- "$(tr_ "Special workspaces: can't read %1" "$apps_file")" \
            "${2:-$(tr_ "It must hold a JSON object.")}"
        ;;
    specialws-malformed)
        notify -- "$(tr_ "Special workspaces: %1 in %2" "${2:-}" "$apps_file")" \
            "$(tr_ "Its command must be a list: %1" '["program", "arg", ...]')"
        ;;
    specialws-missing) # one app, or every alternative that was looked for
        notify -- "$(tr_ "Special workspaces: not installed: %1" "${2:-}")" \
            "$(tr_ "Install it, or set another app under \"toggles\" in %1" "$apps_file")"
        ;;
    # -e: shown for a moment, not kept in the list
    layout-scrolling)
        notify -e -- "$(tr_ "Scrolling layout is on for this workspace")" \
            "$(tr_ "Super+Y switches it. Super+Shift+Y changes a column's width.")"
        ;;
    layout-tiled) notify -e -- "$(tr_ "Scrolling layout is off for this workspace")" ;;
    no-uwsm)
        # In a window of Hyprland's own (hyprland-guiutils, which it depends on): the shell is what shows notifications,
        # and without uwsm there is no shell, so one would leave the screen empty
        title=$(tr_ "Started without uwsm")
        text=$(tr_ "This setup needs the \"Hyprland (uwsm-managed)\" session: log out and pick it at the login screen, or run: %1" "uwsm start hyprland.desktop")
        if command -v hyprland-dialog >/dev/null; then
            logout=$(tr_ "Log out")
            # Without a usable GPU (a virtual machine) it runs but gets no window: then Hyprland's own line of text says it
            (
                sleep 3
                pgrep -u "$UID" -x hyprland-dialog >/dev/null || exit 0 # answered already
                hyprctl clients | grep -F -- "$title" >/dev/null || hyprctl notify 0 60000 0 "fontsize:16 $title"$'\n'"$text"
            ) &
            answer=$(hyprland-dialog --title "$title" --apptitle "$title" --text "$text" --buttons "$logout;$(tr_ "Close")") || answer=""
            [[ "$answer" != "$logout" ]] || hyprctl dispatch 'hl.dsp.exit()'
        else
            notify -u critical -- "$title" "$text"
        fi
        ;;
    *)
        echo "Usage: $0 close-key | vm-on | vm-off | specialws-unreadable [REASON] | specialws-malformed APP | specialws-missing NAMES | layout-scrolling | layout-tiled | no-uwsm" >&2
        exit 2
        ;;
esac
