#!/usr/bin/env bash
# caelestia4: runs a command where it can't reach this computer. The tests put stand-ins for systemctl, pacman, pkill and
# the like first on PATH, in a temporary folder. That is only safe while the folder is there: a run that was stopped half
# way deleted it while the script under test was still at work, which then found the real systemctl and powered the
# computer off. So whatever a test does, at whatever moment it ends, it must find nothing real to act on:
#   - /run is empty: no systemd, no D-Bus (the system's or the session's), no Wayland, Hyprland or PipeWire socket;
#   - no network but its own 127.0.0.1, which also hides the sockets that have no file (X11, some D-Bus ones);
#   - it sees its own processes only, so no pkill or kill can hit another, and all of them end with it, however it ends;
#   - it can write in /tmp, /var/tmp and /dev/shm only, which are its own and empty, not in the home folder or this clone;
#   - no capabilities, and sudo or pkexec can't give any.
# It needs no root (user namespaces). In a container and on GitHub's machines, which hold nothing to protect, the command
# runs as it is. Where the sandbox can't be made it doesn't run at all (exit 2).
#
# tools/ci-lint.sh and tools/ci-qml.sh start themselves again in here. A test that names a tool that acts on the system
# does too, for when it is started by hand; ci-lint checks that it has this line:
#   [[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
# Usage: tools/ci/sandbox.sh COMMAND [ARG...]
set -euo pipefail
[[ $# -gt 0 ]] || { echo "Usage: $0 COMMAND [ARG...]" >&2; exit 2; }

marker=/run/caelestia4-sandbox
# (C4_SANDBOX_FORCE: its own test, tools/tests/sandbox)
if [[ -z ${C4_SANDBOX_FORCE:-} ]] && [[ -e $marker || -e /run/.containerenv || -e /.dockerenv ||
  (${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted) ]]; then
  export C4_SANDBOX=1
  exec "$@"
fi
[[ $(id -u) -ne 0 ]] || { echo "sandbox: run it as a normal user, not root" >&2; exit 2; }
for t in unshare setpriv ip mount; do
  command -v "$t" >/dev/null || { echo "sandbox: $t is not installed (util-linux, iproute2): not run" >&2; exit 2; }
done

ns=(setpriv --pdeathsig KILL -- unshare --user --map-current-user --keep-caps --mount --net --ipc --pid --fork --kill-child=KILL --mount-proc)
# Inside: with the rights of a new, empty namespace, given up again before the command starts
# shellcheck disable=SC2016 # (expanded in there)
inside='set -euo pipefail
marker=$1; shift
ip link set lo up
mount -t tmpfs -o mode=755,nosuid,nodev none /run
# Folders of their own in place of /tmp, /var/tmp and /dev/shm (sockets of real programs are in there too), but the clone
# and the home folder stay in sight when they are under one of them, as a scratch copy is
top=$(git rev-parse --show-toplevel 2>/dev/null) || top=$PWD
n=0 keep=()
for d in "$top" "$HOME"; do
  d=$(realpath -- "$d")
  [[ $d == /tmp/* || $d == /var/tmp/* ]] || continue
  n=$((n + 1)); mkdir "/run/keep$n"; mount --rbind "$d" "/run/keep$n"; keep+=("$d")
done
for d in /tmp /var/tmp /dev/shm; do mount -t tmpfs -o mode=1777,nosuid,nodev none "$d"; done
for ((i = 1; i <= n; i++)); do mkdir -p "${keep[i - 1]}"; mount --rbind "/run/keep$i" "${keep[i - 1]}"; umount -l "/run/keep$i"; rmdir "/run/keep$i"; done
cd "$PWD"
export TMPDIR=/tmp
flags() { findmnt -nro VFS-OPTIONS -M "$1" | tr , "\n" | grep -xE "nosuid|nodev|noexec|noatime|nodiratime|relatime" | paste -sd,; }
findmnt -nro TARGET | while IFS= read -r m; do
  m=$(printf "%b" "$m")
  case $m in /tmp | /var/tmp | /dev | /dev/* | /proc | /proc/* | /sys | /sys/* | /run | /run/*) continue ;; esac
  f=$(flags "$m") || f=""
  mount -o "remount,bind,ro${f:+,$f}" "$m" || { echo "sandbox: $m stays writable" >&2; exit 1; }
done
: >"$marker"
mount -o remount,bind,ro,nosuid,nodev /run
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE SWAYSOCK DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR SSH_AUTH_SOCK
export C4_SANDBOX=1
unset C4_SANDBOX_FORCE
exec setpriv --no-new-privs --inh-caps=-all --ambient-caps=-all --bounding-set=-all -- "$@"'
"${ns[@]}" true 2>/dev/null || { echo "sandbox: this system doesn't allow user namespaces: not run" >&2; exit 2; }
# unshare waits for the command and takes no signal but KILL meanwhile (which ends all in there): a request to stop comes
# here. Its end, or this script's own by KILL, is theirs too
"${ns[@]}" bash -c "$inside" sandbox "$marker" "$@" <&0 &
box=$!
stop() { trap '' HUP INT TERM; kill -KILL "$box" 2>/dev/null; wait "$box" 2>/dev/null; exit "$1"; }
trap 'stop 129' HUP
trap 'stop 130' INT
trap 'stop 143' TERM
rc=0
wait "$box" || rc=$?
exit "$rc"
