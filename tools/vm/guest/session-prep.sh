#!/usr/bin/env bash
# caelestia4 VM guest (tools/vm/vm.sh), as the user, after the install: what a VM needs that a real machine doesn't.
#   - tty1 logs in by itself and starts the session (uwsm start hyprland.desktop, what install.sh names for a TTY);
#     after 3 starts that fell back to the console it stops trying
#   - no idle lock, screen-off or suspend (the installer's defaults: 5, 10 and 15 min)
#   - a few generated wallpapers (the installer ships none); vm.sh sets the first one once the shell runs
set -euo pipefail

sudo install -Dm644 /dev/stdin /etc/systemd/system/getty@tty1.service.d/10-c4vm-autologin.conf <<UNIT
[Service]
ExecStart=
ExecStart=-/usr/bin/agetty --noclear --autologin $USER - \${TERM}
UNIT
sudo install -Dm644 /dev/stdin /etc/profile.d/zz-c4vm-session.sh <<'PROFILE'
# caelestia4 VM: the session on tty1
if [ "${XDG_VTNR:-0}" = 1 ] && [ -z "${WAYLAND_DISPLAY:-}" ] && command -v uwsm >/dev/null; then
  # (uwsm refuses before the system has reached graphical.target, which tty1's login can precede)
  c4vm_n=0
  until systemctl is-active -q graphical.target || [ "$c4vm_n" -ge 120 ]; do sleep 1; c4vm_n=$((c4vm_n + 1)); done
fi
if [ "${XDG_VTNR:-0}" = 1 ] && [ -z "${WAYLAND_DISPLAY:-}" ] && command -v uwsm >/dev/null && uwsm check may-start; then
  c4vm_n=$(cat "$XDG_RUNTIME_DIR/c4vm-starts" 2>/dev/null || echo 0)
  if [ "$c4vm_n" -lt 3 ]; then
    echo $((c4vm_n + 1)) >"$XDG_RUNTIME_DIR/c4vm-starts"
    exec uwsm start hyprland.desktop
  fi
  echo "c4vm: the session ended 3 times; see journalctl --user -b"
fi
PROFILE

# The boot doesn't wait for a clock from the network (over a minute here): the VM's clock is the host's
sudo systemctl disable --now systemd-time-wait-sync.service >/dev/null 2>&1 || true

# Idle: 0 = never. The shell's own setting (Nexus > Power) and the file hypridle reads, which the script writes
config=~/.config/illogical-impulse/config.json
tmp=$(mktemp)
jq '.caelestia.idle = {lockMinutes: 0, screenOffMinutes: 0, suspendMinutes: 0, lockBeforeSleep: false}' "$config" >"$tmp"
cat "$tmp" >"$config"
rm -f "$tmp"
~/.config/quickshell/ii/scripts/caelestia4/hypridle-timeouts.sh 0 0 0 false >/dev/null 2>&1 || true

# Wallpapers: ImageMagick's plasma fractals, the same ones every time (seeded), in several sizes and both formats.
# All landscape and larger than the VM's screen is by default: for an image smaller than the screen in either
# direction the shell asks "Upscale the image?" and its script waits for the answer. (The screen's size can't be
# read here: no session runs yet)
walls=~/Pictures/Wallpapers/c4vm
mkdir -p "$walls"
sizes=(2560x1440 3840x2160 2560x1600 3440x1440)
for i in {1..12}; do
  ext=jpg
  ((i % 3 == 0)) && ext=png
  [[ -f $walls/wall-$i.$ext ]] || magick -seed "$i" -size "${sizes[i % 4]}" plasma:fractal -blur 0x6 "$walls/wall-$i.$ext"
done

echo "session set up"
