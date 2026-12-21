#!/usr/bin/env bash
# caelestia4: update packages when the computer powers off or restarts from anywhere, a plain `systemctl poweroff` or
# `systemctl reboot` in a terminal included (Nexus > Updates > Update before shutting down; the shell's own Shutdown and
# Restart buttons update first by themselves, scripts/caelestia4/update-before-power-off.sh). Installs:
#   - caelestia4-update-at-shutdown.service, started at boot doing nothing; its ExecStop runs
#     /usr/local/lib/caelestia4/update-at-shutdown (a root-owned copy of tools/update-at-shutdown/update-at-shutdown.sh,
#     which says what it does and when) while the network and the filesystems are still up;
#   - drop-ins for poweroff.target and reboot.target raising their job limit from 30 to 90 minutes: the default would
#     force the power-off in the middle of a pacman transaction. Its own stop limit is 80 minutes;
#   - for a boot partition mounted on demand (systemd's own automount, when fstab has none), a drop-in that turns off its
#     idle unmount: it can't be mounted again during a shutdown, and the update would then refuse every time;
#   - /var/lib/caelestia4/update-at-shutdown, the account's folder for its copy of the option (the shell writes it;
#     root reads no file in the home at shutdown), and /run/caelestia4-update-at-shutdown (tmpfiles.d), where the
#     shell leaves its marker when it already updated, so this doesn't update a second time;
#   - a root-owned copy of scripts/caelestia4/update-sudo-state.sh (the keyrings' list) and a stamp of this version.
# The repo upgrade and AUR updates run as root (AUR builds under the account of tools/aur-update-service.sh, when that is
# on); rebuilds of this repo's packages never do (they need the account's password).
#
#   sudo tools/update-at-shutdown-service.sh enable    (again after an update of the repo: status says when)
#   sudo tools/update-at-shutdown-service.sh disable
#   tools/update-at-shutdown-service.sh status         on; outdated (installed from another version of this repo, or not
#                                                      running: enable again); other (another account's); off
set -euo pipefail

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
src=$here/update-at-shutdown/update-at-shutdown.sh
state_src=$here/../dots/.config/quickshell/ii/scripts/caelestia4/update-sudo-state.sh
root=${C4_SHUTDOWN_ROOT:-} # (tests: everything goes under this folder instead of /)
unit=caelestia4-update-at-shutdown.service
lib=$root/usr/local/lib/caelestia4
script=$lib/update-at-shutdown
state_copy=$lib/update-sudo-state.sh
# What was installed, and for whom (readable by everyone): the hash of this tool, the script and the keyrings' list,
# then the account. Status compares it with this clone
stamp_file=$lib/update-at-shutdown.stamp
unit_file=$root/etc/systemd/system/$unit
dropins=("$root/etc/systemd/system/poweroff.target.d/50-caelestia4-update.conf" "$root/etc/systemd/system/reboot.target.d/50-caelestia4-update.conf")
# (Every name enable may have used, for disable: /boot, /efi and /boot/efi as systemd escapes them)
automounts=(boot.automount efi.automount boot-efi.automount)
tmpfiles_file=$root/etc/tmpfiles.d/caelestia4-update-at-shutdown.conf
state_dir=$root/var/lib/caelestia4/update-at-shutdown
run_dir=$root/run/caelestia4-update-at-shutdown
logdir=$root/var/log/caelestia4

usage() {
  echo "Usage: sudo $0 enable|disable, or $0 status" >&2
  exit 2
}

require_root() {
  [[ $(id -u) -eq 0 || -n $root ]] || { echo "Run this with sudo: sudo $0 $1" >&2; exit 1; }
}

stamp() { cat "$src" "$state_src" "${BASH_SOURCE[0]}" | sha256sum | cut -d' ' -f1; }

# Readable by everyone (no secrets): the unit, the script and the stamp
status() {
  local hash account
  if [[ ! -f $unit_file || ! -f $script ]]; then
    echo "off"
    return
  fi
  read -r hash account <"$stamp_file" 2>/dev/null || true
  if [[ -n ${account:-} && $account != "$(id -un)" && -z ${SUDO_USER:-} ]]; then
    echo "other"
  elif [[ ${hash:-} != "$(stamp)" ]] || ! cmp -s "$src" "$script"; then
    echo "outdated"
  elif [[ -z $root ]] && ! { systemctl -q is-enabled "$unit" 2>/dev/null && systemctl -q is-active "$unit" 2>/dev/null; }; then
    # (Installed but not running: its ExecStop wouldn't run at the next power-off. Enable starts it)
    echo "outdated"
  else
    echo "on"
  fi
}

# The boot partitions mounted now or in fstab: kept mounted until the update is done (a kernel update writes there)
boot_mounts() {
  local m
  for m in /boot /efi /boot/efi; do
    if [[ $(findmnt -rn -o TARGET --mountpoint "$m" 2>/dev/null | head -n 1) == "$m" ]] ||
      grep -qxF -- "$m" <<<"$(findmnt -rn --fstab -o TARGET 2>/dev/null)"; then
      printf ' %s' "$m"
    fi
  done
}

# Those of them behind an automount, as systemd unit names. Its idle timeout (2 min for systemd's own) unmounts the
# partition again, and nothing can be mounted once a shutdown has begun
boot_automounts() {
  local m name
  for m in "$@"; do
    grep -qx autofs <<<"$(findmnt -rn -o FSTYPE --mountpoint "$m" 2>/dev/null)" || continue
    name=${m#/}
    printf '%s\n' "${name//\//-}.automount"
  done
}

case "${1:-}" in
  enable)
    require_root enable
    account=${SUDO_USER:-}
    # (Into a tmpfiles.d line and an owner: only plain account names)
    [[ $account =~ ^[a-z_][a-z0-9_-]{0,31}$ && $account != root ]] ||
      { echo "Run this through sudo from your own account (got '${account}')." >&2; exit 1; }
    bash -n "$src" || { echo "$src doesn't parse: nothing changed." >&2; exit 1; }
    bash -n "$state_src" || { echo "$state_src doesn't parse: nothing changed." >&2; exit 1; }
    home=${C4_SHUTDOWN_HOME:-$(getent passwd "$account" | cut -d: -f6)}
    mounts=$(boot_mounts)
    # Wants, not Requires: a boot partition mounted on demand is unmounted again when idle, which with Requires would
    # stop this unit too, long before the shutdown it waits for
    boot_line=${mounts:+$'\n'WantsMountsFor=${mounts# }}

    # The script and the keyrings' list, root's own copies (the repo's folder belongs to the account)
    install -d -m 0755 "$lib"
    install -m 0755 "$src" "$script.new"
    mv -f "$script.new" "$script"
    install -m 0644 "$state_src" "$state_copy.new"
    mv -f "$state_copy.new" "$state_copy"
    printf '%s %s\n' "$(stamp)" "$account" >"$stamp_file.new"
    chmod 0644 "$stamp_file.new"
    mv -f "$stamp_file.new" "$stamp_file"
    install -d -m 0755 "$logdir"

    # The option's copy: the account's folder, which the shell writes (SessionCommands.qml). Its value now, read as the
    # account (a file in its home)
    # and written as the account too: root writing or chowning a file in a folder the account owns could be led
    # elsewhere by a link left there
    install -d -m 0755 "$state_dir"
    [[ -n $root ]] || chown "$account:$account" "$state_dir"
    as_account=()
    [[ -n $root ]] || as_account=(sudo -u "$account" --)
    cfg=$home/.config/illogical-impulse/config.json
    value=$("${as_account[@]}" jq -r '.updates.updateBeforePowerOff // false' "$cfg" 2>/dev/null || true)
    if [[ $value == true ]]; then value=1; else value=0; fi
    # shellcheck disable=SC2016 # (expanded by that bash)
    "${as_account[@]}" bash -c 'umask 022; rm -rf -- "$1/enabled" && printf "%s\n" "$2" >"$1/enabled"' bash "$state_dir" "$value"

    # The marker's folder, made anew at every boot (a tmpfs) for the account
    install -Dm644 /dev/stdin "$tmpfiles_file" <<EOF
# Made by caelestia_4's tools/update-at-shutdown-service.sh: where the shell's update before a power-off leaves its
# marker, so caelestia4-update-at-shutdown.service doesn't update a second time
d /run/caelestia4-update-at-shutdown 0755 $account $account -
EOF
    if [[ -n $root ]]; then
      install -d -m 0755 "$run_dir"
    else
      systemd-tmpfiles --create "$tmpfiles_file"
    fi

    for d in "${dropins[@]}"; do
      install -Dm644 /dev/stdin "$d" <<'EOF'
# Made by caelestia_4's tools/update-at-shutdown-service.sh: the default 30 min would force the power-off in the middle
# of a pacman transaction started by caelestia4-update-at-shutdown.service (its own stop limit is 80 min)
[Unit]
JobTimeoutSec=90min
EOF
    done

    install -Dm644 /dev/stdin "$unit_file" <<EOF
# Made by caelestia_4's tools/update-at-shutdown-service.sh (disable it with that tool). Started at boot doing nothing;
# its ExecStop updates packages when the computer powers off or restarts, before the network and the filesystems go.
[Unit]
Description=caelestia_4: update packages before powering off or restarting
# Units stop in the reverse order they started in: the ExecStop runs while all of these are still up. (One that
# isn't installed changes nothing.) DefaultDependencies stays on: Conflicts= and Before=shutdown.target
# After= alone, no Wants=network-online.target: starting this needs no network, and boot mustn't wait for one
After=network.target network-online.target NetworkManager.service systemd-networkd.service iwd.service wpa_supplicant.service systemd-resolved.service nss-lookup.target time-sync.target local-fs.target remote-fs.target
RequiresMountsFor=/var/lib/pacman /var/cache/pacman/pkg /var/log /var/lib/caelestia4-aur$boot_line

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/bin/true
ExecStop=/usr/local/lib/caelestia4/update-at-shutdown
# The script starts no new step after 50 min and never kills pacman itself; this only catches a hook that hangs. Below
# the 90 min JobTimeoutSec of the drop-ins in poweroff.target.d and reboot.target.d, or they would force the power-off
# first. Not infinity: a computer that never powers off is worse
TimeoutStopSec=80min
TimeoutStartSec=1min
StandardOutput=journal+console
StandardError=journal+console
# (No ProtectHome: a package's hooks need the real /home and /root. The script hides them from the AUR builds itself)
PrivateTmp=yes
UMask=0022

[Install]
WantedBy=multi-user.target
EOF

    # A boot partition mounted on demand: no idle unmount any more, so what WantsMountsFor mounted at boot is still there
    # at the shutdown
    # shellcheck disable=SC2086 # (one argument for each mount point)
    mapfile -t pinned < <(boot_automounts $mounts)
    for a in "${pinned[@]}"; do
      install -Dm644 /dev/stdin "$root/etc/systemd/system/$a.d/50-caelestia4-update.conf" <<'EOF'
# Made by caelestia_4's tools/update-at-shutdown-service.sh: stays mounted once mounted. A kernel update at shutdown writes
# there, and an idle unmount can't be undone during a shutdown
[Automount]
TimeoutIdleSec=0
EOF
    done

    if [[ -z $root ]]; then
      systemctl daemon-reload
      # (The timeout is read when the automount starts. In use now, or refused: it holds from the next boot, and until
      # then the script finds the partition missing and installs nothing)
      for a in "${pinned[@]}"; do
        systemctl restart "$a" && systemctl start "${a%.automount}.mount" ||
          echo "${a%.automount} stays mounted from the next boot on." >&2
      done
      systemctl enable --now "$unit"
    fi
    echo "On: packages update when $account's computer powers off or restarts (when Update before shutting down is on)."
    echo "Boot partitions kept mounted for it:${mounts:- none found}"
    echo "To undo: sudo $0 disable"
    ;;
  disable)
    require_root disable
    # (Stopping runs the ExecStop, which finds no power-off queued and returns at once)
    [[ -n $root ]] || systemctl disable --now "$unit" 2>/dev/null || true
    rm -f "$unit_file" "$tmpfiles_file" "$script" "$state_copy" "$stamp_file"
    for a in "${automounts[@]}"; do
      dropins+=("$root/etc/systemd/system/$a.d/50-caelestia4-update.conf")
    done
    rm -f "${dropins[@]}"
    for d in "${dropins[@]}"; do
      rmdir "$(dirname "$d")" 2>/dev/null || true
    done
    rm -rf "${state_dir:?}" "${run_dir:?}"
    rm -f "$logdir/update-at-shutdown.log" "$logdir/update-at-shutdown.log.1" "$logdir/update-at-shutdown.last"
    # (Shared with tools/aur-update-service.sh: removed only when empty)
    rmdir "$lib" "$logdir" "$(dirname "$state_dir")" 2>/dev/null || true
    [[ -n $root ]] || systemctl daemon-reload || true
    echo "Off: nothing updates at a power-off from outside the shell."
    ;;
  status)
    status
    ;;
  *)
    usage
    ;;
esac
