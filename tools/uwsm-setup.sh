#!/usr/bin/env bash
# caelestia4: set up the uwsm-managed Hyprland session ("Hyprland (uwsm-managed)" at the login screen).
# Idempotent; run again after pulling. Needs: sudo pacman -S --needed uwsm  (provides uwsm + uwsm-app).
#
#  - env:   dots/.config/uwsm/env-hyprland -> ~/.config/uwsm/ (and dots-extra/uwsm/env-hyprland.d/* if missing). One that
#           isn't a version of ours goes to ~/.local/state/caelestia4/backup-<time>/ first
#  - guard: shell-guard.sh -> ~/.local/lib/caelestia4/ (a copy outside the shell's folder; caelestia4-shell runs it to
#           bring the last good version back when a new one doesn't start)
#  - gpu-turn: dots-extra/gpu-turn/gpu-turn -> ~/.local/bin/gpu-turn, the command that lets one game or local AI job at
#           a time use the graphics card (Nexus > Power & idle). Installed whether or not that switch is on, and never
#           removed here: a Steam launch option that names it would otherwise keep the game from starting
#  - units: dots/.config/systemd/user/caelestia4-* -> ~/.config/systemd/user/, WantedBy=graphical-session.target
#           with ConditionEnvironment=CAELESTIA4_UWSM=1 (set only by the uwsm Hyprland env, so Plasma skips them).
#           Not wanted by wayland-session@hyprland.desktop.target: a target is ordered after what it wants, uwsm
#           orders graphical-session.target after that target, and the units are After=graphical-session.target,
#           so systemd found an ordering cycle and dropped every start job (shell, hypridle, …) at login.
#           caelestia4-gpu-turn.service (the graphics card's watcher) is only copied: the shell starts it while its
#           switch is on. One that runs is started again here, so that it runs the new version
#  - app-graphical.slice drop-in: systemd-oomd kills the single app scope under sustained memory pressure
#  - packaged units (hypridle, ydotool) are started by hypr/hyprland/execs.lua under uwsm; they can't take the
#    condition
#  - XDG autostart stays on, as on any desktop, except in this session for the entries of what runs as a unit here (a
#    second copy): NotShowIn=Hyprland, so another desktop on this account still starts them
# The plain "Hyprland" session keeps working as before (the config checks CAELESTIA4_UWSM).
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib-require-dot-config.sh"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET=wayland-session@hyprland.desktop.target
say() { printf '\033[1;34m::\033[0m %s\n' "$*"; }

command -v uwsm >/dev/null && command -v uwsm-app >/dev/null || { echo "uwsm not installed: sudo pacman -S --needed uwsm" >&2; exit 1; }

# env
mkdir -p "$CFG/uwsm/env-hyprland.d"
# uwsm reads this file with any setup of Hyprland, so it can be the person's own. Git knows every version we shipped; in a
# clone without that history a file that differs counts as theirs: a backup too many, never one too few
env_path=dots/.config/uwsm/env-hyprland env_dst="$CFG/uwsm/env-hyprland"
shipped_once() { # shipped_once <file> <path in the clone>
  local id; id=$(git -C "$REPO" hash-object --no-filters -- "$1" 2>/dev/null) || return 1
  [[ -n "$(git -C "$REPO" log -1 --format=%h --find-object="$id" -- "$2" 2>/dev/null)" ]]
}
if [[ -e "$env_dst" && "$(<"$env_dst")" != "$(<"$REPO/$env_path")" ]] && ! shipped_once "$env_dst" "$env_path"; then
  # (install-main.sh names its own backup folder, so that an install has one)
  env_bk="${C4_BACKUP_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4/backup-$(date +%Y%m%d-%H%M%S)}/.config/uwsm"
  mkdir -p "$env_bk"
  cp -L --preserve=mode,timestamps "$env_dst" "$env_bk/env-hyprland"
  say "your own $env_dst is now $env_bk/env-hyprland: put what you still want of it in a .sh file in $CFG/uwsm/env-hyprland.d/, which every install keeps"
fi
install -m644 "$REPO/$env_path" "$env_dst"
say "installed $CFG/uwsm/env-hyprland"
for f in "$REPO"/dots-extra/uwsm/env-hyprland.d/*; do
  dst="$CFG/uwsm/env-hyprland.d/$(basename "$f")"
  [[ -e "$dst" ]] && say "kept $dst (machine-specific, not overwritten)" || { install -m644 "$f" "$dst"; say "installed $dst"; }
done

# default terminal for uwsm -T (xdg-terminal-exec spec); a user choice, so only if missing
[[ -e "$CFG/xdg-terminals.list" ]] && say "kept $CFG/xdg-terminals.list" || { install -m644 "$REPO/dots/.config/xdg-terminals.list" "$CFG/xdg-terminals.list"; say "installed $CFG/xdg-terminals.list"; }

# what the shell's unit runs before a start and after an end: first, so the unit never names a file that isn't there
install -Dm755 "$REPO/dots/.config/quickshell/ii/scripts/caelestia4/shell-guard.sh" "$HOME/.local/lib/caelestia4/shell-guard.sh"
say "installed ~/.local/lib/caelestia4/shell-guard.sh"

# gpu-turn. Another program's file of that name stays as it is (ours names this shell's folder, caelestia4). Put in place
# by rename where mv is there: a game may start through it at this very moment, and must find the old one or the new one
turn_src="$REPO/dots-extra/gpu-turn/gpu-turn" turn_dst="$HOME/.local/bin/gpu-turn"
if [[ ! -f $turn_src ]]; then
  say "no gpu-turn in this clone: skipped"
elif [[ -e $turn_dst || -L $turn_dst ]] && ! grep -qs caelestia4 "$turn_dst"; then
  say "kept $turn_dst (another program's: not overwritten). One heavy app at a time needs this clone's dots-extra/gpu-turn/gpu-turn under that name"
elif command -v mv >/dev/null; then
  install -Dm755 "$turn_src" "$turn_dst.new.$$"
  mv -f "$turn_dst.new.$$" "$turn_dst"
  say "installed $turn_dst"
else
  install -Dm755 "$turn_src" "$turn_dst"
  say "installed $turn_dst"
fi

# units
mkdir -p "$CFG/systemd/user"
units=()
for f in "$REPO"/dots/.config/systemd/user/caelestia4-*; do
  install -m644 "$f" "$CFG/systemd/user/$(basename "$f")"
  units+=("$(basename "$f")")
done
# slice drop-ins (systemd-oomd per-app kill)
for d in "$REPO"/dots/.config/systemd/user/*.slice.d; do
  mkdir -p "$CFG/systemd/user/$(basename "$d")"
  install -m644 "$d"/*.conf "$CFG/systemd/user/$(basename "$d")/"
  say "installed $(basename "$d") drop-in"
done
systemctl --user daemon-reload

enable=(caelestia4-sni-watcher.service caelestia4-shell.service caelestia4-cliphist@text.service caelestia4-cliphist@image.service caelestia4-geoclue-agent.service)
command -v wl-clip-persist >/dev/null && enable+=(caelestia4-clip-persist.service)
command -v fcitx5 >/dev/null && enable+=(caelestia4-fcitx5.service)
command -v easyeffects >/dev/null && enable+=(caelestia4-easyeffects.service)
command -v kdeconnectd >/dev/null && enable+=(caelestia4-kdeconnectd.service caelestia4-kdeconnect-indicator.service)
# reenable: drops links from older setups (they were wanted by $TARGET, which made an ordering cycle)
systemctl --user reenable "${enable[@]}" 2>/dev/null
say "enabled for graphical-session.target (uwsm Hyprland only): ${enable[*]}"

# older setups also added packaged units to $TARGET; remove those links (same cycle)
for u in hypridle.service plasma-kwallet-pam.service ydotool.service; do
  rm -f "$CFG/systemd/user/$TARGET.wants/$u"
done
rmdir "$CFG/systemd/user/$TARGET.wants" 2>/dev/null || true
systemctl --user daemon-reload
# The graphics card's watcher: never enabled (the shell starts it while Nexus > Power & idle > One heavy app at a time is
# on). try-restart only restarts one that runs. Its end gives the turn, the fans and Ollama back; the new one takes the
# turn within two looks and turns the fans up after 20 seconds of work, as at any start
systemctl --user try-restart caelestia4-gpu-turn.service 2>/dev/null || true

# Private copy of hyprland.desktop for uwsm ("uwsm start … hyprland.desktop" looks in ~/.local/share first). The login
# screen (ReGreet, as the greeter user) lists every file in /usr/share/wayland-sessions, so hiding the plain
# "Hyprland" entry means removing the system copy; this one keeps uwsm working.
# In both places when XDG_DATA_HOME is another one: which of them uwsm looks in depends on where that is set
for d in "$HOME/.local/share" "${XDG_DATA_HOME:-$HOME/.local/share}"; do
  mkdir -p "$d/wayland-sessions"
  [[ -e "$d/wayland-sessions/hyprland.desktop" ]] || install -m644 "$REPO/dots-extra/uwsm/hyprland.desktop" "$d/wayland-sessions/hyprland.desktop"
done
say "uwsm compositor entry: ~/.local/share/wayland-sessions/hyprland.desktop"
if [[ -e /usr/share/wayland-sessions/hyprland.desktop ]]; then
  say "to hide the plain \"Hyprland\" login entry, which starts without the shell: tools/plain-session.sh hide"
fi

# what the units above run has an autostart entry too; a copy of the user's, if any, stays as it is
mkdir -p "$CFG/autostart"
hide() { # hide <unit that replaces it> <desktop entry>
  local sys="/etc/xdg/autostart/$2" own="$CFG/autostart/$2"
  [[ " ${enable[*]} " == *" $1 "* && -e "$sys" && ! -e "$own" ]] || return 0
  grep -q '^OnlyShowIn=' "$sys" && return 0 # not shown here anyway, unless it names Hyprland
  if grep -q '^NotShowIn=' "$sys"; then
    sed 's/^NotShowIn=\(.*[^;]\);*$/NotShowIn=\1;Hyprland;/' "$sys" > "$own"
  else
    sed '0,/^\[Desktop Entry\]$/s//[Desktop Entry]\nNotShowIn=Hyprland;/' "$sys" > "$own"
  fi
}
hide caelestia4-fcitx5.service org.fcitx.Fcitx5.desktop
hide caelestia4-kdeconnectd.service org.kde.kdeconnect.daemon.desktop
hide caelestia4-geoclue-agent.service geoclue-demo-agent.desktop
if [[ "$(systemctl --user is-enabled wayland-session-xdg-autostart@hyprland.desktop.target 2>/dev/null)" == masked ]]; then
  say "XDG autostart is masked for Hyprland (an earlier version did that). To have it: systemctl --user unmask wayland-session-xdg-autostart@hyprland.desktop.target"
fi

say "done. Log out and pick \"Hyprland (uwsm-managed)\" at the login screen."
say "check: systemctl --user list-dependencies graphical-session.target | grep caelestia4"
