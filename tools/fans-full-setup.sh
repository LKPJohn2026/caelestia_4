#!/usr/bin/bash
# caelestia4: sets up the root part of "Fans at full speed meanwhile" (Nexus > Power & idle). Only the fans need root:
# taking turns on the graphics card runs as your account. This turns no fan up. It installs what the watcher needs to do
# it while a game or a local AI job works, once, all of it root's own:
#   - /usr/local/lib/caelestia4/fans-full, a copy of tools/fans-full/fans-full.py, which says what it may write (a fan's
#     full speed and "back to normal", nothing lower) and when it leaves the board's fans alone;
#   - /etc/systemd/system/caelestia4-fans.socket, enabled: it makes /run/caelestia4-fans.sock, which only the account that
#     ran sudo may open. An open connection means full speed, a closed one normal; no number, path or word passes;
#   - /etc/systemd/system/caelestia4-fans.service: runs only while the fans are up, without the network, the home
#     folders or any right but the one the graphics card's fan calls need, and puts the fans back however it ends;
#   - a stamp next to the helper, readable by everyone: Nexus shows the setup command until it is there.
#
#   sudo tools/fans-full-setup.sh enable    prints what it will do, then does it (again after an update of the repo:
#                                           status says when). Refused while CoolerControl steers a fan: two programs
#                                           would set the same fan
#   sudo tools/fans-full-setup.sh try       full speed for 15 seconds through the installed part, each fan printed
#                                           before, meanwhile and afterwards
#   sudo tools/fans-full-setup.sh disable   the fans back to normal first, then everything above removed. When a fan
#                                           can't be put back it says so, keeps the helper and what it wrote down, and
#                                           can be run again (exit 1)
#   tools/fans-full-setup.sh status         on; outdated (installed from another version of this repo, a part is
#                                           missing or the socket isn't on: enable again); off

# sudo may keep the account's own PATH, and nothing of it may run as root: so this is the first command, before any
# program is looked up, and the line at the top names the shell itself by its place (not "env bash", which looks it up).
# EUID is the shell's own word for who runs it: "id" would be looked up too
if ((EUID == 0)); then export PATH=/usr/bin:/bin; fi
set -euo pipefail

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
src=$here/fans-full/fans-full.py
root="" fake=""
if ((EUID == 0)); then
  # (tests only: as root it would be the real units and fans with another folder's files)
  [[ -z ${C4_FANS_ROOT:-} ]] || { echo "C4_FANS_ROOT is for the tests, never as root." >&2; exit 1; }
else
  root=${C4_FANS_ROOT:-} # (tests: everything goes under this folder instead of /)
  # (tests, in such a folder only: a folder whose "systemctl" and "normal" stand in for systemd and for the helper's
  # "normal", which is root's. Without it neither is asked)
  [[ -z $root ]] || fake=${C4_FANS_TEST_BIN:-}
fi
lib=$root/usr/local/lib/caelestia4
helper=$lib/fans-full
stamp_file=$lib/fans-full.stamp
unit_dir=$root/etc/systemd/system
unit=caelestia4-fans
socket_file=$unit_dir/$unit.socket
service_file=$unit_dir/$unit.service
wants_link=$unit_dir/sockets.target.wants/$unit.socket # (what "systemctl enable" makes)
sock=$root/run/caelestia4-fans.sock
run_dir=$root/run/caelestia4-fans
cooler=$root/etc/coolercontrol/config.toml
# (Where the units find them: the real places, also when a test writes the units somewhere else)
installed=/usr/local/lib/caelestia4/fans-full
listen=/run/caelestia4-fans.sock
py=(/usr/bin/python3 -I)

usage() {
  echo "Usage: sudo $0 enable|try|disable, or $0 status" >&2
  exit 2
}

require_root() {
  ((EUID == 0)) || [[ -n $root ]] || { echo "Run this with sudo: sudo $0 $1" >&2; exit 1; }
}

# This clone's version of everything enable installs: the helper, and this tool, which writes the units
stamp() { cat "$src" "${BASH_SOURCE[0]}" | sha256sum | cut -d' ' -f1; }

# systemd, for the real units only (a test root has none: there the tests' stand-in, or nothing)
sysctl() {
  if [[ -z $root ]]; then
    systemctl "$@"
  elif [[ -n $fake && -x $fake/systemctl ]]; then
    "$fake/systemctl" "$@"
  fi
}

# The helper's "normal": what it has written down goes back. Not 0 when a fan couldn't be put back
fans_normal() {
  if [[ -z $root ]]; then
    [[ ! -x $helper ]] || "$helper" normal
  elif [[ -n $fake && -x $fake/normal ]]; then
    "$fake/normal"
  fi
}

status() {
  local hash=""
  if [[ ! -f $stamp_file ]]; then
    echo "off"
    return
  fi
  read -r hash <"$stamp_file" 2>/dev/null || true
  # "on" only when the socket is: the files alone are all there too after an enable that systemd refused half way, and
  # after the socket gave up (a helper that couldn't start). The link is what "enabled" is. "is-active" says 3 for a
  # socket that isn't listening and 4 for one systemd doesn't know; anything else means it couldn't be asked (an
  # account without a way to systemd, a chroot), and then the files decide
  local active=0
  sysctl is-active --quiet "$unit.socket" 2>/dev/null || active=$?
  if [[ $hash != "$(stamp)" || ! -f $socket_file || ! -f $service_file || ! -L $wants_link || $active == [34] ]] ||
    ! cmp -s "$src" "$helper"; then
    echo "outdated"
  else
    echo "on"
  fi
}

# install_file MODE DEST: stdin, put there whole. systemd reads no unit whose name starts with a dot
install_file() {
  local new
  [[ -d $(dirname "$2") ]] || install -d -m 0755 "$(dirname "$2")"
  new=$(dirname "$2")/.$(basename "$2").new
  install -m "$1" /dev/stdin "$new"
  mv -fT -- "$new" "$2"
}

# The account the socket is for: the one that ran sudo, by its number (a name in the environment could be anyone's)
account() {
  local uid name
  if [[ -n $root ]]; then
    id -un
    return
  fi
  uid=${SUDO_UID:-}
  [[ $uid =~ ^[1-9][0-9]*$ ]] || { echo "Run this with sudo from your own account (not as root itself): the socket is made for that account." >&2; return 1; }
  name=$(getent passwd "$uid" | cut -d: -f1)
  [[ $name =~ ^[a-z_][a-z0-9_-]*\$?$ ]] || { echo "No account with the number $uid." >&2; return 1; }
  echo "$name"
}

# A fan CoolerControl steers, one line each; nothing when it steers none or isn't installed. Its config is readable by
# everyone. Exit 3: the config is there and can't be understood, so nobody knows
cooler_fans() {
  [[ -e $cooler ]] || return 0
  "${py[@]}" - "$cooler" <<'EOT'
import sys
import tomllib

try:
    with open(sys.argv[1], "rb") as f:
        config = tomllib.load(f)
    names = config.get("devices", {})
    for device, settings in config.get("device-settings", {}).items():
        for channel, setting in settings.items():
            if not isinstance(setting, dict):
                continue
            # "0" is its own word for "not managed". Anything else is a curve or a fixed speed of its own
            how = [k for k in ("speed_fixed", "speed_profile", "temp_source") if k in setting]
            if str(setting.get("profile_uid", "0")) != "0":
                how.insert(0, "a profile")
            if how:
                name = "".join(c for c in str(names.get(device, device)) if c.isprintable())[:60]
                channel = "".join(c for c in str(channel) if c.isprintable())[:40]
                print(f"{name}: {channel}")
except (OSError, ValueError, AttributeError) as e:
    print(f"{type(e).__name__}: {e}", file=sys.stderr)
    sys.exit(3)
EOT
}

write_units() { # write_units ACCOUNT
  install_file 0644 "$socket_file" <<EOT
# Made by caelestia_4's tools/fans-full-setup.sh (disable with it). A connection that is open means "fans at full speed",
# and nothing can be said over it. Only $1 may open it: another account must not make this computer loud
[Unit]
Description=caelestia4: fans at full speed while a heavy app works (socket)

[Socket]
ListenStream=$listen
SocketUser=$1
SocketGroup=root
SocketMode=0600

[Install]
WantedBy=sockets.target
EOT
  install_file 0644 "$service_file" <<EOT
# Made by caelestia_4's tools/fans-full-setup.sh (disable with it). Started by its socket at the first connection, ends
# 5 s after the last. ExecStopPost runs after every end, a kill or a hang (WatchdogSec) too, and puts back what is
# written down in the run folder; that folder stays until the restart, as it also says that the board refused a write.
# Rights: it writes to the fan driver's files in /sys (root's own, no capability needed) and asks the graphics card's
# driver, which wants CAP_SYS_ADMIN for a fan. It sees no network and no home folder, and can't get more. (Nothing here
# may bring a device list with it, as PrivateDevices and ProtectClock do: the card's own device files would be shut)
[Unit]
Description=caelestia4: fans at full speed while a heavy app works

[Service]
Type=notify
NotifyAccess=main
ExecStart=$installed serve
ExecStopPost=$installed normal
WatchdogSec=30
TimeoutStopSec=20
RuntimeDirectory=caelestia4-fans
RuntimeDirectoryMode=0700
RuntimeDirectoryPreserve=yes
UMask=0077
NoNewPrivileges=yes
CapabilityBoundingSet=CAP_SYS_ADMIN
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateNetwork=yes
RestrictAddressFamilies=AF_UNIX
RestrictNamespaces=yes
RestrictRealtime=yes
RestrictSUIDSGID=yes
LockPersonality=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
ProtectHostname=yes
SystemCallArchitectures=native
EOT
}

# What the fan driver of the board lets us do, in a sentence (the helper decides by the same files)
board_says() {
  local config="" lease
  lease=$(compgen -G "$root/sys/class/hwmon/hwmon*/fan_control_watchdog" | head -n 1) || true
  [[ ! -r $root/sys/module/nct6687/parameters/fan_config ]] || read -r config <"$root/sys/module/nct6687/parameters/fan_config" || true
  if [[ -z $lease ]]; then
    echo "The board's fans stay as they are: no fan driver with a safety timer of its own is loaded."
  elif [[ -z $config || $config == default ]]; then
    echo "The board's fans stay as they are: the fan driver doesn't know this board (fan_config reads '${config:-nothing}'). Update the driver and restart; nothing here needs to be set up again."
  else
    echo "The board's fans that run on their own curve go to full speed too (fan driver map: $config)."
  fi
}

# Everything this made, running or not. (systemd asks the helper for "normal" when the service stops)
stop_units() {
  sysctl disable --now "$unit.socket" 2>/dev/null || true
  sysctl stop "$unit.service" 2>/dev/null || true
}

# try_fans: holds a connection for 15 s and prints the fans. No root needed for the account the socket is for
try_fans() {
  local seconds=15
  [[ -z $root ]] || seconds=${C4_FANS_TRY_SECONDS:-15} # (tests)
  "${py[@]}" - "$sock" "$root/sys" "$seconds" <<'EOT'
import glob
import json
import os
import socket
import subprocess
import sys
import time

path, sys_dir, seconds = sys.argv[1], sys.argv[2], float(sys.argv[3])


def read(name):
    try:
        with open(name) as f:
            return f.read(64).strip()
    except OSError:
        return "?"


def fans(title):
    print(f"{title}:")
    try:
        # (one line for each card: its number and its fans' speed)
        out = subprocess.run(["nvidia-smi", "--query-gpu=index,name,fan.speed", "--format=csv,noheader"],
                             capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        out = ""
    for line in out.splitlines():
        print(f"  graphics card {line.strip()}")
    for lease in sorted(glob.glob(os.path.join(sys_dir, "class/hwmon/hwmon*/fan_control_watchdog"))):
        folder = os.path.dirname(lease)
        for pwm in sorted(glob.glob(os.path.join(folder, "pwm[0-9]")) + glob.glob(os.path.join(folder, "pwm[0-9][0-9]"))):
            n = os.path.basename(pwm)[3:]
            mode = {"1": "set by hand", "2": "automatic"}.get(read(pwm + "_enable"), "?")
            print(f"  board fan {n}: {read(os.path.join(folder, f'fan{n}_input'))} rpm, {read(pwm)} of 255, {mode}")


fans("Before")
try:
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.connect(path)
except OSError as e:
    print(f"The fan part can't be reached ({e}). Set it up first (enable), or run this with sudo.", file=sys.stderr)
    sys.exit(1)
sock.settimeout(1)
said, buffer, end = None, b"", time.monotonic() + seconds
try:
    while time.monotonic() < end:
        try:
            sock.send(b".")
            data = sock.recv(4096)
            if not data:
                print("The fan part closed the connection.", file=sys.stderr)
                break
            buffer += data
        except socket.timeout:
            pass
        except OSError as e:  # (turned away, as the fifth client is: the same end, said the other way)
            print(f"The fan part closed the connection ({e}).", file=sys.stderr)
            break
        while b"\n" in buffer:
            line, buffer = buffer.split(b"\n", 1)
            said = json.loads(line)
            print(f"It says: {said['state']}; graphics card {said['gpu'][0]} of {said['gpu'][1]} fans at full speed, "
                  f"board {said['board'][0]} of {said['board'][1]}" + (f" ({said['why']})" if said["why"] else ""))
            fans("Meanwhile")
    if said is not None:
        fans(f"After {seconds:g} s at full speed")
finally:
    sock.close()
time.sleep(min(3.0, seconds))
fans("Afterwards (back to normal)")
sys.exit(0 if said is not None and said["state"] != "failed" else 1)
EOT
}

case "${1:-}" in
  enable)
    [[ $# -eq 1 ]] || usage
    require_root enable
    # Everything that can be checked first, before anything changes
    "${py[@]}" -c 'import ast, sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' "$src" ||
      { echo "$src doesn't parse: nothing changed." >&2; exit 1; }
    name=$(account) || { echo "Nothing changed." >&2; exit 1; }
    steered=$(cooler_fans) || { echo "CoolerControl's settings ($cooler) can't be read, so it isn't known whether it steers a fan: nothing changed." >&2; exit 1; }
    if [[ -n $steered ]]; then
      echo "CoolerControl steers these fans itself:" >&2
      # shellcheck disable=SC2001 # (every line)
      sed 's/^/  /' <<<"$steered" >&2
      echo "Two programs would set the same fan. Give them back in CoolerControl first (profile Default), then enable again. Nothing changed." >&2
      exit 1
    fi

    echo "This will:"
    echo "  - put root's own copy of the helper in $helper"
    echo "  - write $socket_file (enabled) and $service_file"
    echo "  - make $listen, which only $name may open. While a connection to it is open, the graphics card's"
    echo "    fans run at full speed; when it closes or the helper ends in any way, they go back to normal"
    echo "  - $(board_says)"
    echo "It can set no speed below normal, and takes no number, path or command from anyone."

    # The stamp goes first: should this end half way from here on (a key, or systemd says no), status must not say
    # "on" with the socket off, and Nexus shows the setup command again
    rm -f "$stamp_file"
    # The helper that is running is the old one: stopped first (its fans go back to normal), started again when needed
    stop_units
    install_file 0755 "$helper" <"$src"
    write_units "$name"
    sysctl daemon-reload
    # (After a helper that couldn't start, systemd holds the socket as failed for a while, and it would fail again at
    # the first connection. Units it doesn't know yet are an error here, and nothing to forget)
    sysctl reset-failed "$unit.socket" "$unit.service" 2>/dev/null || true
    sysctl enable --now "$unit.socket"
    # Last, as Nexus stops showing the setup command once it is there
    stamp | install_file 0644 "$stamp_file"
    echo "Set up. No fan changes until a heavy app works with \"Fans at full speed meanwhile\" on."
    echo "To see it work: sudo $0 try"
    echo "To undo: sudo $0 disable"
    ;;
  try)
    [[ $# -eq 1 ]] || usage
    [[ -f $stamp_file ]] || { echo "Not set up: sudo $0 enable" >&2; exit 1; }
    try_fans
    ;;
  disable)
    [[ $# -eq 1 ]] || usage
    require_root disable
    # (The stamp first, as in enable: stopped half way, this is not "on")
    rm -f "$stamp_file"
    # The fans first (stopping the service puts them back; the helper once more for what that left), then the parts
    stop_units
    if ! fans_normal; then
      # The helper and its run folder are the only record of what is still to put back: they stay, so that this can be
      # run again. (Nothing is set up any more meanwhile: the socket is off, and status says off)
      echo "Not finished: a fan couldn't be put back (see above), so the helper and what it wrote down are kept." >&2
      echo "Run this again: sudo $0 disable. A restart of the computer puts every fan back too; then run it once more." >&2
      exit 1
    fi
    rm -f "$stamp_file" "$helper" "$socket_file" "$service_file" "$wants_link" "$sock"
    rm -f "$lib/.fans-full.new" "$lib/.fans-full.stamp.new" "$unit_dir/.$unit.socket.new" "$unit_dir/.$unit.service.new"
    sysctl daemon-reload
    rm -rf "${run_dir:?}"
    # (Shared with the passwordless-sudo and shutdown tools: removed only when empty)
    rmdir "$lib" 2>/dev/null || true
    echo "Off: the fans are back to normal and the fan part is gone."
    ;;
  status)
    [[ $# -eq 1 ]] || usage
    status
    ;;
  *)
    usage
    ;;
esac
