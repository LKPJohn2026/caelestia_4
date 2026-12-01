#!/usr/bin/env bash
# caelestia4: AUR updates with no password (Nexus > Updates, scripts/caelestia4/system-update.sh), without giving this
# account root. A sudo rule can't do that: yay installs what it built with sudo pacman -U, and a rule for that lets any
# program under the account install any package it made, and so become root. Instead:
#   - the caelestia4-aur system account (no login, no password, no sudo) builds the AUR updates in /var/lib/caelestia4-aur;
#   - caelestia4-aur-update.service runs /usr/local/lib/caelestia4/aur-update (a root-owned copy of
#     tools/aur-update/aur-update.sh) as root, which works out what to update from pacman and the AUR alone, has it built
#     by that account and installs it;
#   - a polkit rule lets the account that enabled it start and stop that one unit, from its local active session, with
#     no password. It can't change it or give it arguments, or start anything else.
# Repo packages are the business of tools/update-sudo-rule.sh; rebuilding this repo's own packages still asks for the
# password (they are built from a folder this account can write).
#
#   sudo tools/aur-update-service.sh enable    (again after an update of the repo: status says when)
#   sudo tools/aur-update-service.sh disable   (also removes the build account and its folder)
#   tools/aur-update-service.sh status         on; outdated (installed from another version of this repo: enable again,
#                                              which keeps the account and its clones); other (another account turned
#                                              it on: polkit allows only that one); off
set -euo pipefail

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
src=$here/aur-update/aur-update.sh
root=${C4_AUR_ROOT:-} # (tests: everything goes under this folder instead of /)
builder=caelestia4-aur
unit=caelestia4-aur-update.service
lib=$root/usr/local/lib/caelestia4
script=$lib/aur-update
unit_file=$root/etc/systemd/system/$unit
rule_file=$root/etc/polkit-1/rules.d/50-caelestia4-aur-update.rules
sysusers_file=$root/etc/sysusers.d/caelestia4-aur.conf
home=$root/var/lib/caelestia4-aur
logdir=$root/var/log/caelestia4
# What was installed, and for whom (readable by everyone, unlike the polkit folder): this tool's and the script's hash,
# then the account. Status compares it with this clone
stamp_file=$lib/aur-update.stamp

usage() {
  echo "Usage: sudo $0 enable|disable, or $0 status" >&2
  exit 2
}

require_root() {
  [[ $(id -u) -eq 0 || -n $root ]] || { echo "Run this with sudo: sudo $0 $1" >&2; exit 1; }
}

# This clone's version of everything enable installs: the script, and this tool, which writes the unit and the rule
stamp() { cat "$src" "${BASH_SOURCE[0]}" | sha256sum | cut -d' ' -f1; }

# Readable by everyone (no secrets): the unit, the script and the stamp; the polkit folder isn't, so status reads these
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
  else
    echo "on"
  fi
}

case "${1:-}" in
  enable)
    require_root enable
    account=${SUDO_USER:-}
    # Into a polkit rule (JavaScript) as a string: only plain account names
    [[ $account =~ ^[a-z_][a-z0-9_-]{0,31}$ && $account != root ]] ||
      { echo "Run this through sudo from your own account (got '${account}')." >&2; exit 1; }
    bash -n "$src" || { echo "$src doesn't parse: nothing changed." >&2; exit 1; }

    # The build account, the systemd way (sysusers), and its home, where nothing else writes
    install -Dm644 /dev/stdin "$sysusers_file" <<EOF
# Made by caelestia_4's tools/aur-update-service.sh: the account that builds AUR updates (no login, no password)
u $builder - "caelestia_4 AUR builds" /var/lib/caelestia4-aur /usr/bin/nologin
EOF
    [[ -n $root ]] || systemd-sysusers "$sysusers_file"
    install -d -m 0755 "$home"
    [[ -n $root ]] || chown "$builder:$builder" "$home"

    # The script, root's own copy (the repo's folder belongs to the account this is meant to keep from root)
    install -d -m 0755 "$lib"
    install -m 0755 "$src" "$script.new"
    mv -f "$script.new" "$script"
    printf '%s %s\n' "$(stamp)" "$account" >"$stamp_file.new"
    chmod 0644 "$stamp_file.new"
    mv -f "$stamp_file.new" "$stamp_file"
    # The log's folder and file, there before the first run (the update follows the file from its start)
    install -d -m 0755 "$logdir"
    [[ -e $logdir/aur-update.log ]] || install -m 0644 /dev/null "$logdir/aur-update.log"

    install -Dm644 /dev/stdin "$unit_file" <<EOF
# Made by caelestia_4's tools/aur-update-service.sh: AUR updates, started by scripts/caelestia4/system-update.sh
[Unit]
Description=caelestia_4: update AUR packages
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/lib/caelestia4/aur-update
# (The script writes its log, /var/log/caelestia4/aur-update.log, itself.) 2: nothing failed, something left for next
# time (the update reads ExecMainStatus)
SuccessExitStatus=2
UMask=0022
# A build that hangs fails alone after 2 h (the script); all of them together, at most this
TimeoutStartSec=6h
Nice=10
IOSchedulingClass=idle
PrivateTmp=yes
ProtectHome=yes
EOF

    # Polkit's JavaScript: the account as a string literal (checked above), the unit and the verb fixed
    install -d -m 0750 "$(dirname "$rule_file")"
    install -Dm644 /dev/stdin "$rule_file" <<EOF
// Made by caelestia_4's tools/aur-update-service.sh: lets $account start $unit (AUR updates) with no password,
// from its own local, active session, and stop it (the update does when its terminal is closed). Nothing else: not
// restart or edit it, and no other unit (a unit takes no arguments).
polkit.addRule(function (action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        action.lookup("unit") == "$unit" &&
        (action.lookup("verb") == "start" || action.lookup("verb") == "stop") &&
        subject.user == "$account" && subject.local && subject.active) {
        return polkit.Result.YES;
    }
});
EOF
    [[ -n $root ]] || systemctl daemon-reload
    echo "On: AUR updates install with no password for $account. To undo: sudo $0 disable"
    ;;
  disable)
    require_root disable
    # (Stopped first: a run in progress, or what its builds left running as the account, would keep userdel from it)
    [[ -n $root ]] || systemctl stop "$unit" 2>/dev/null || true
    rm -f "$rule_file" "$unit_file" "$script" "$stamp_file" "$sysusers_file"
    rmdir "$lib" 2>/dev/null || true
    left=""
    if [[ -z $root ]]; then
      systemctl daemon-reload || true
      if id -u "$builder" >/dev/null 2>&1; then
        pkill -KILL -u "$builder" 2>/dev/null || true
        sleep 1
        userdel "$builder" || left="the account $builder (userdel failed)"
      fi
      if getent group "$builder" >/dev/null; then
        groupdel "$builder" || left="${left:+$left, }the group $builder"
      fi
    fi
    rm -rf "${home:?}"
    rm -f "$logdir/aur-update.log"
    rmdir "$logdir" 2>/dev/null || true
    if [[ -n $left ]]; then
      echo "Off, but $left is still there: remove it by hand." >&2
      exit 1
    fi
    echo "Off: AUR updates ask for the password again."
    ;;
  status)
    status
    ;;
  *)
    usage
    ;;
esac
