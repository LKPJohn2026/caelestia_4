#!/usr/bin/env bash
# Tests for tools/update-at-shutdown-service.sh (which installs the shutdown service) and
# tools/update-at-shutdown/update-at-shutdown.sh (its ExecStop, run as root at a power-off), in a temporary directory:
# the tool writes under C4_SHUTDOWN_ROOT, and the script runs with stub systemctl, pacman, pgrep, timeout and plymouth
# first on its PATH (C4_SHUTDOWN_PATH), a fake /sys/class/power_supply and its own folders. Nothing is installed, run
# as root or powered off. Checked:
#   - the tool: the unit (oneshot, kept active, ExecStop the copy, after the network, 80 min under the drop-ins' 90),
#     both drop-ins, the boot partition kept mounted, the tmpfiles line for the account, the option's copy from the
#     account's config; a name that isn't a plain account is refused; status off, on, outdated, other; disable removes
#     everything of its own and leaves the folders the AUR service shares;
#   - the script: only a queued poweroff.target or reboot.target start runs pacman (not halt, kexec, soft-reboot, a
#     plain stop); the option missing, 0, a link or a FIFO, or the shell's marker: nothing, quickly; the battery
#     thresholds; a stale pacman lock is never removed; the order (keyrings downloaded then installed, the repo
#     downloaded under a time limit, then installed with none, then the AUR script with its deadline); a failed download
#     or repo upgrade stops there; a new Qt minor installs nothing; never a rebuild; always exit 0, with a log and a
#     summary line.
# Usage: tools/tests/update-at-shutdown/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
check() { # NAME CONDITION...
  local name=$1
  shift
  if "$@"; then ok "$name"; else bad "$name"; fi
}

tool=$repo/tools/update-at-shutdown-service.sh
src=$repo/tools/update-at-shutdown/update-at-shutdown.sh

# ======== the tool ========
r=$tmp/root
tbin=$tmp/toolbin
mkdir -p "$tbin" "$tmp/home/.config/illogical-impulse"
# findmnt: /boot is a mount point here
printf '#!/usr/bin/env bash\nfor a in "$@"; do [[ $a == /boot ]] && { echo /boot; exit 0; }; done\nexit 1\n' >"$tbin/findmnt"
chmod +x "$tbin/findmnt"
echo '{"updates": {"updateBeforePowerOff": true}}' >"$tmp/home/.config/illogical-impulse/config.json"
T() { env PATH="$tbin:$PATH" C4_SHUTDOWN_ROOT="$r" C4_SHUTDOWN_HOME="$tmp/home" "$@"; }

check "the tool is executable (sudo runs it as it is)" test -x "$tool"
check "status: off before enable" bash -c "[[ \$(C4_SHUTDOWN_ROOT='$r' '$tool' status) == off ]]"
if T SUDO_USER='x y; evil' "$tool" enable >/dev/null 2>&1; then bad "an odd account name was taken"; else ok "an account name that isn't plain is refused"; fi
if T SUDO_USER=root "$tool" enable >/dev/null 2>&1; then bad "root was taken as the account"; else ok "root as the account is refused"; fi
check "and nothing was written" test ! -e "$r/etc/systemd/system/caelestia4-update-at-shutdown.service"

T SUDO_USER=alice "$tool" enable >"$tmp/enable.out"
unit=$r/etc/systemd/system/caelestia4-update-at-shutdown.service
check "unit: oneshot, kept active" bash -c "grep -qx 'Type=oneshot' '$unit' && grep -qx 'RemainAfterExit=yes' '$unit' && grep -qx 'ExecStart=/usr/bin/true' '$unit'"
check "unit: ExecStop runs root's copy" grep -qx 'ExecStop=/usr/local/lib/caelestia4/update-at-shutdown' "$unit"
check "unit: after the network (stopped before it)" bash -c "grep -E '^After=' '$unit' | grep -q 'network-online.target' && grep -E '^After=' '$unit' | grep -q 'NetworkManager.service' && grep -E '^After=' '$unit' | grep -q 'systemd-resolved.service'"
check "unit: boot doesn't wait for the network for it" bash -c "! grep -qE '^(Wants|Requires)=' '$unit'"
check "unit: started at boot" grep -qx 'WantedBy=multi-user.target' "$unit"
check "unit: homes not hidden from pacman's hooks" bash -c "! grep -qE '^ProtectHome=' '$unit'"
check "the script hides them from the AUR builds" grep -q 'mount -t tmpfs -o ro,mode=000 tmpfs' "$src"
check "unit: no DefaultDependencies=no (Conflicts/Before shutdown.target kept)" bash -c "! grep -q '^DefaultDependencies=no' '$unit'"
check "unit: /boot kept mounted, and pacman's folders" bash -c "grep -qx 'WantsMountsFor=/boot' '$unit' && ! grep -E '^RequiresMountsFor=' '$unit' | grep -qw /boot && grep -E '^RequiresMountsFor=' '$unit' | grep -q /var/lib/pacman"
stop=$(sed -nE 's/^TimeoutStopSec=([0-9]+)min$/\1/p' "$unit")
check "a /boot that is always mounted gets no automount drop-in" bash -c "! ls -d '$r'/etc/systemd/system/*.automount.d >/dev/null 2>&1"
for t in poweroff reboot; do
  d=$r/etc/systemd/system/$t.target.d/50-caelestia4-update.conf
  job=$(sed -nE 's/^JobTimeoutSec=([0-9]+)min$/\1/p' "$d" 2>/dev/null)
  check "drop-in for $t.target: its job limit above the unit's stop limit ($stop < ${job:-none})" bash -c "[[ -n '$stop' && -n '$job' ]] && (( $stop < $job )) && (( $job > 30 ))"
done
check "the script is a copy, 0755" bash -c "cmp -s '$r/usr/local/lib/caelestia4/update-at-shutdown' '$src' && [[ \$(stat -c %a '$r/usr/local/lib/caelestia4/update-at-shutdown') == 755 ]]"
check "the keyrings' list is a copy" cmp -s "$r/usr/local/lib/caelestia4/update-sudo-state.sh" "$repo/dots/.config/quickshell/ii/scripts/caelestia4/update-sudo-state.sh"
check "tmpfiles: the marker folder for alice" grep -qx 'd /run/caelestia4-update-at-shutdown 0755 alice alice -' "$r/etc/tmpfiles.d/caelestia4-update-at-shutdown.conf"
check "the option's copy: 1, from alice's config" bash -c "[[ \$(cat '$r/var/lib/caelestia4/update-at-shutdown/enabled') == 1 ]]"
check "enable says which boot partitions it pinned" grep -q '/boot' "$tmp/enable.out"
check "status: other (alice's, not this account's)" bash -c "[[ \$(C4_SHUTDOWN_ROOT='$r' '$tool' status) == other ]]"
echo '{"updates": {}}' >"$tmp/home/.config/illogical-impulse/config.json"
# (A link the account left there is replaced, never followed)
mkdir -p "$tmp/victim"
ln -sfn "$tmp/victim" "$r/var/lib/caelestia4/update-at-shutdown/enabled"
T SUDO_USER="$(id -un)" "$tool" enable >/dev/null
check "a link in place of the option's copy isn't followed" bash -c "[[ ! -L '$r/var/lib/caelestia4/update-at-shutdown/enabled' && -z \$(ls -A '$tmp/victim') ]]"
check "outside tests that file is written as the account, never as root" bash -c "grep -q 'as_account=(sudo -u' '$tool' && ! grep -qE '(chown|install).*state_dir/enabled' '$tool'"
check "the option's copy: 0 when the config has it off" bash -c "[[ \$(cat '$r/var/lib/caelestia4/update-at-shutdown/enabled') == 0 ]]"
check "status: on" bash -c "[[ \$(C4_SHUTDOWN_ROOT='$r' '$tool' status) == on ]]"
echo "# changed" >>"$r/usr/local/lib/caelestia4/update-at-shutdown"
check "status: outdated when the copy differs" bash -c "[[ \$(C4_SHUTDOWN_ROOT='$r' '$tool' status) == outdated ]]"
T SUDO_USER="$(id -un)" "$tool" enable >/dev/null
sed -i '1s/^[0-9a-f]*/0000/' "$r/usr/local/lib/caelestia4/update-at-shutdown.stamp"
check "status: outdated when the tool (unit, drop-ins) changed" bash -c "[[ \$(C4_SHUTDOWN_ROOT='$r' '$tool' status) == outdated ]]"
# The AUR service's files share the folders: they stay
mkdir -p "$r/usr/local/lib/caelestia4" "$r/var/log/caelestia4"
: >"$r/usr/local/lib/caelestia4/aur-update"
: >"$r/var/log/caelestia4/aur-update.log"
: >"$r/var/log/caelestia4/update-at-shutdown.log"
: >"$r/var/log/caelestia4/update-at-shutdown.last"
# A boot partition mounted on demand (findmnt lists the automount, then what is mounted on it): its idle unmount off
printf '#!/usr/bin/env bash\n[[ $* == */boot/efi ]] || exit 1\n[[ $* == *FSTYPE* ]] && printf "autofs\\nvfat\\n" || printf "/boot/efi\\n/boot/efi\\n"\n' >"$tbin/findmnt"
T SUDO_USER="$(id -un)" "$tool" enable >/dev/null
pin=$r/etc/systemd/system/boot-efi.automount.d/50-caelestia4-update.conf
check "an automounted boot partition: no idle unmount" grep -qx 'TimeoutIdleSec=0' "$pin"
check "and the unit wants it mounted" grep -qx 'WantsMountsFor=/boot/efi' "$unit"
T "$tool" disable >/dev/null
left=$(find "$r" -type f | sed "s|^$r||" | sort | paste -sd' ')
check "disable removes its own files, leaves the AUR service's ($left)" bash -c "[[ '$left' == '/usr/local/lib/caelestia4/aur-update /var/log/caelestia4/aur-update.log' ]]"
check "disable removes the drop-in folders" test ! -e "$r/etc/systemd/system/poweroff.target.d"
check "disable removes the automount's too" test ! -e "$(dirname "$pin")"
check "status: off again" bash -c "[[ \$(C4_SHUTDOWN_ROOT='$r' '$tool' status) == off ]]"
# about_unit UNIT: stdin without the lines about any other unit file
about_unit() {
  awk -v unit="$1" -v name="$(basename "$1")" '
    match($0, /^\/[^:]+:[0-9]+: /) { file = $0; sub(/:[0-9]+: .*/, "", file); if (file == unit) print; next }
    match($0, /^[^ :\/]+\.(service|slice|socket|target|mount|automount|timer|path|scope|swap|device): /) {
      if (index($0, name ": ") == 1) print; next }
    { print }'
}
foreign=$(printf '%s\n' '/usr/lib/systemd/system/other.service:26: Support for option CPUAccounting= has been removed' \
  'other.slice: Something' "$unit:3: Unknown key" "$(basename "$unit"): Bad" 'Names no file' | about_unit "$unit")
check "verify: only other units' complaints are left out" test "$foreign" = "$unit:3: Unknown key
$(basename "$unit"): Bad
Names no file"
if command -v systemd-analyze >/dev/null && [[ -d /run/systemd/system ]]; then
  T SUDO_USER="$(id -un)" "$tool" enable >/dev/null
  # (Only the unit's own syntax: its ExecStop isn't installed on this machine. verify also loads the machine's other
  # units and complains about those, as "/path/file:line: ..." or "name.service: ...": only lines about another unit
  # file are left out, so a complaint that names no file still counts)
  out=$(systemd-analyze verify "$unit" 2>&1 | about_unit "$unit" |
    grep -vE 'update-at-shutdown is not executable|No such file|Failed to prepare|Command .* is not executable' || true)
  if [[ -z $out ]]; then ok "systemd-analyze verify: no complaint about the unit"; else bad "systemd-analyze verify: $out"; fi
  T "$tool" disable >/dev/null
fi

# ======== the script ========
bin=$tmp/bin
mkdir -p "$bin"
calls=$tmp/calls
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$bin/$1"; chmod +x "$bin/$1"; }
# systemctl list-jobs: STUB_JOBS
stub systemctl '[[ $1 == list-jobs ]] && { printf "%s\n" "${STUB_JOBS:-}"; exit 0; }; echo "systemctl $*" >>"$STUB_CALLS"'
# pacman: logs what would change; STUB_QT_OLD/NEW, STUB_PENDING (lines of -Qu), STUB_FAIL (a substring that fails)
stub pacman '
echo "pacman $*" >>"$STUB_CALLS"
[[ -n ${STUB_FAIL:-} && " $* " == *" $STUB_FAIL "* ]] && exit 1
case "$1" in
  -Q) case "$2" in qt6-base) echo "qt6-base ${STUB_QT_OLD:-6.9.1-1}" ;; archlinux-keyring) echo "$2 1-1" ;; *) exit 1 ;; esac ;;
  -Si) [[ $2 == archlinux-keyring ]] ;;
  -Sp) echo "${STUB_QT_NEW:-6.9.2-1}" ;;
  -Qu) [[ -n ${STUB_PENDING:-} ]] && printf "%s\n" "$STUB_PENDING"; true ;;
esac
exit 0'
stub pgrep '[[ -n ${STUB_PACMAN_RUNNING:-} ]]'
stub plymouth 'exit 1'
# findmnt: an automount on /boot with STUB_AUTOFS (mounted once touched, unless "stuck")
stub findmnt '[[ -n ${STUB_AUTOFS:-} && $* == */boot && $* != */boot/efi ]] || exit 1
echo autofs; [[ $STUB_AUTOFS != stuck ]] && grep -q "timeout .*ls /boot/" "$STUB_CALLS" && echo vfat; true'
stub ls 'true'
# timeout: logged, then what it runs (no limit here)
stub timeout 'echo "timeout $*" >>"$STUB_CALLS"; while [[ $1 == -* ]]; do case $1 in -s|-k) shift 2 ;; *) shift ;; esac; done; shift; exec "$@"'
stub makepkg 'echo "makepkg $*" >>"$STUB_CALLS"'
lib=$tmp/lib
mkdir -p "$lib"
cp "$repo/dots/.config/quickshell/ii/scripts/caelestia4/update-sudo-state.sh" "$lib/"
# The AUR service's script, as tools/aur-update-service.sh installs it (with its stamp)
printf '#!/usr/bin/env bash\necho "aur-update STOP_AT=$C4_AUR_STOP_AT BUILD_TIMEOUT=$C4_AUR_BUILD_TIMEOUT" >>"$STUB_CALLS"\nexit ${STUB_AUR_RC:-0}\n' >"$lib/aur-update"
chmod +x "$lib/aur-update"
: >"$lib/aur-update.stamp"

sys=$tmp/sys
battery() { # CAPACITY [online|offline] [none]
  rm -rf "$sys"
  mkdir -p "$sys"
  if [[ ${3:-} != none ]]; then
    mkdir -p "$sys/BAT0"
    echo Battery >"$sys/BAT0/type"
    echo System >"$sys/BAT0/scope"
    echo "$1" >"$sys/BAT0/capacity"
  fi
  mkdir -p "$sys/AC"
  echo Mains >"$sys/AC/type"
  [[ ${2:-online} == online ]] && echo 1 >"$sys/AC/online" || echo 0 >"$sys/AC/online"
  # (A mouse's own low battery never counts)
  mkdir -p "$sys/hidpp_battery_0"
  echo Battery >"$sys/hidpp_battery_0/type"
  echo Device >"$sys/hidpp_battery_0/scope"
  echo 1 >"$sys/hidpp_battery_0/capacity"
}

state=$tmp/state
rundir=$tmp/run
logf=$tmp/log/update-at-shutdown.log
# go [VAR=value...]: one ExecStop run; its calls in $calls, its time in $secs, its exit code in $rc
go() {
  : >"$calls"
  local t0
  t0=$(date +%s)
  rc=0
  env STUB_CALLS="$calls" C4_SHUTDOWN_PATH="$bin:/usr/bin:/bin" C4_SHUTDOWN_LOG="$logf" C4_SHUTDOWN_STATE="$state" \
    C4_SHUTDOWN_RUN="$rundir" C4_SYSFS_POWER="$sys" C4_SHUTDOWN_LIB="$lib" C4_AUR_LOG="$tmp/aur.log" C4_PACMAN_LOCK="$tmp/db.lck" \
    C4_PACMAN_GNUPG="$tmp/gnupg" \
    C4_SHUTDOWN_LOCK_WAIT=4 STUB_JOBS="${JOBS-}" "$@" bash "$src" >"$tmp/out" 2>&1 || rc=$?
  secs=$(($(date +%s) - t0))
}
fresh() { # the option on, no marker, mains power, one repo update pending
  rm -rf "$state" "$rundir" "$tmp/log" "$tmp/db.lck"
  # (pacman's keyring folder, with a systemd socket nobody answers behind any more)
  rm -rf "$tmp/gnupg"
  mkdir -p "$tmp/gnupg"
  : >"$tmp/gnupg/pubring.gpg"
  python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$tmp/gnupg/S.gpg-agent"
  mkdir -p "$state" "$rundir"
  echo 1 >"$state/enabled"
  battery 80 online
  JOBS="77 poweroff.target start waiting"
}
ran() { grep -q -- "$1" "$calls"; }
no_pacman_change() { ! grep -qE '^pacman -S|^pacman -U|aur-update' "$calls"; }
line() { grep -n -m1 -- "$1" "$calls" | cut -d: -f1; }
before() { local a b; a=$(line "$1"); b=$(line "$2"); [[ -n $a && -n $b && $a -lt $b ]]; }

# 1. a power-off with an update pending: the whole sequence, in order
fresh
go STUB_PENDING="nano 8.0-1 -> 8.1-1"
check "power-off: exit 0" test "$rc" -eq 0
check "power-off: keyrings downloaded under a limit, then installed" before "timeout .*pacman -Sw --needed --noconfirm archlinux-keyring" "^pacman -S --needed --noconfirm archlinux-keyring"
check "power-off: pacman's dead gpg-agent socket is gone, its keyring isn't" bash -c "[[ ! -e '$tmp/gnupg/S.gpg-agent' && -e '$tmp/gnupg/pubring.gpg' ]]"
check "power-off: the keyrings before the repo download" before "^pacman -S --needed --noconfirm archlinux-keyring" "timeout .*pacman -Suw --noconfirm"
check "power-off: the databases first of all" before "timeout .*pacman -Sy --noconfirm" "timeout .*pacman -Sw --needed"
check "power-off: downloads are cut with SIGINT (pacman unlocks on it)" bash -c "grep '^timeout ' '$calls' | grep -vE ' (head|plymouth|gpgconf) ' | grep -qv -- '-s INT' && exit 1 || exit 0"
check "power-off: the repo download before the install" before "timeout .*pacman -Suw --noconfirm" "^pacman -Su --noconfirm"
check "power-off: the install has no time limit" bash -c "! grep -q '^timeout .*-Su --noconfirm' '$calls'"
check "power-off: then the AUR, with its deadline and build limit" before "^pacman -Su --noconfirm" "aur-update STOP_AT=[0-9][0-9]* BUILD_TIMEOUT=20m"
check "power-off: never a rebuild" bash -c "! grep -q makepkg '$calls'"
check "power-off: a log" grep -q 'Rebuilds of caelestia_4' "$logf"
check "power-off: the summary line" bash -c "grep -qE '^[0-9]+ poweroff updated 1$' '${logf%.log}.last'"

# 2. a restart counts too; the log of the run before is kept
fresh
mkdir -p "$tmp/log"
echo "the run before" >"$logf"
JOBS=$'12 reboot.target start waiting\n13 shutdown.target start waiting'
go STUB_PENDING="nano 8.0-1 -> 8.1-1"
check "reboot: updated" ran "^pacman -Su --noconfirm"
check "reboot: the last log kept as .1" grep -q 'the run before' "$logf.1"
check "reboot: the summary says reboot" grep -qE '^[0-9]+ reboot ' "${logf%.log}.last"

# 3. anything but a power-off or a restart: nothing
for j in "5 halt.target start waiting" "5 kexec.target start waiting" "5 soft-reboot.target start waiting" \
  "5 caelestia4-update-at-shutdown.service stop running" "5 poweroff.target stop waiting" ""; do
  fresh
  JOBS=$j
  go STUB_PENDING="nano 8.0-1 -> 8.1-1"
  check "jobs '${j:-none}': nothing run, exit 0" bash -c "[[ $rc == 0 ]] && ! grep -q '^pacman' '$calls'"
done
check "a plain stop doesn't touch the log" test ! -e "$logf"

# 4. the option: missing, 0, a link, a FIFO: nothing, quickly
for kind in missing zero link fifo; do
  fresh
  rm -f "$state/enabled"
  case $kind in
    zero) echo 0 >"$state/enabled" ;;
    link) echo 1 >"$tmp/elsewhere"; ln -s "$tmp/elsewhere" "$state/enabled" ;;
    fifo) mkfifo "$state/enabled" ;;
  esac
  go STUB_PENDING="nano 8.0-1 -> 8.1-1"
  check "option $kind: nothing, exit 0, under 5 s" bash -c "[[ $rc == 0 && $secs -lt 5 ]] && ! grep -q '^pacman' '$calls'"
done

# 5. the shell's marker: nothing
fresh
echo "updated $(date +%s)" >"$rundir/done"
go STUB_PENDING="nano 8.0-1 -> 8.1-1"
check "marker: nothing run" bash -c "! grep -q '^pacman' '$calls'"
check "marker: said in the log" grep -q 'Already done by the shell: updated' "$logf"

# 5b. a marker left by a power-off that never came, or one that can't be read: it doesn't count
for old in "updated 1700000000" "updated" "updated nonsense"; do
  fresh
  echo "$old" >"$rundir/done"
  go STUB_PENDING="nano 8.0-1 -> 8.1-1"
  check "marker '$old': ignored, updates" ran "^pacman -Su --noconfirm"
done

# 6. the battery
for c in "10 online skip" "20 online run" "29 offline skip" "31 offline run" "5 online skip" "0 offline-none run"; do
  read -r cap ac want <<<"$c"
  fresh
  if [[ $ac == offline-none ]]; then battery 0 offline none; else battery "$cap" "$ac"; fi
  go STUB_PENDING="nano 8.0-1 -> 8.1-1"
  if [[ $want == run ]]; then
    check "battery $cap% ($ac): updates" ran "^pacman -Su --noconfirm"
  else
    check "battery $cap% ($ac): skipped" bash -c "! grep -q '^pacman' '$calls' && grep -qE ' battery 0$' '${logf%.log}.last'"
  fi
done

# 7. pacman's lock: stale (no pacman) is never removed; a pacman that keeps running is waited for, then skipped
fresh
: >"$tmp/db.lck"
go STUB_PENDING="nano 8.0-1 -> 8.1-1"
check "stale lock: nothing run" bash -c "! grep -q '^pacman' '$calls'"
check "stale lock: left in place" test -e "$tmp/db.lck"
fresh
: >"$tmp/db.lck"
go STUB_PENDING="nano 8.0-1 -> 8.1-1" STUB_PACMAN_RUNNING=1
check "busy pacman: waited for, then nothing run" bash -c "! grep -q '^pacman' '$calls' && grep -qE ' busy 0$' '${logf%.log}.last'"

# 8. the download fails (offline): nothing installed, no AUR
fresh
go STUB_PENDING="nano 8.0-1 -> 8.1-1" STUB_FAIL="-Sy"
check "offline: ends at the databases" bash -c "[[ \$(grep -c '^pacman -S' '$calls') == 1 ]] && grep -qE ' offline ' '${logf%.log}.last'"
fresh
go STUB_PENDING="nano 8.0-1 -> 8.1-1" STUB_FAIL="-Suw"
check "offline: no install, no AUR" bash -c "! grep -qE '^pacman -Su |aur-update' '$calls'"
check "offline: exit 0, said" bash -c "[[ $rc == 0 ]] && grep -qE ' offline ' '${logf%.log}.last'"

# 9. the repo upgrade fails: no AUR
fresh
go STUB_PENDING="nano 8.0-1 -> 8.1-1" STUB_FAIL="-Su"
check "repo failed: no AUR, exit 0" bash -c "[[ $rc == 0 ]] && ! grep -q aur-update '$calls' && grep -qE ' failed ' '${logf%.log}.last'"

# 10. a new Qt minor: nothing installed (keyrings aside)
fresh
go STUB_PENDING="qt6-base 6.9.1-1 -> 6.10.0-1" STUB_QT_NEW="6.10.0-1"
check "new Qt: no upgrade, no AUR" bash -c "! grep -qE '^pacman -Su |-Suw|aur-update' '$calls' && grep -qE ' held-qt ' '${logf%.log}.last'"

# 11. no AUR service installed: no AUR step
fresh
mv "$lib/aur-update" "$lib/aur-update.off"
go STUB_PENDING="nano 8.0-1 -> 8.1-1"
mv "$lib/aur-update.off" "$lib/aur-update"
check "no AUR service: repo only" bash -c "grep -q '^pacman -Su ' '$calls' && ! grep -q aur-update '$calls'"

# 12. nothing pending in the repos: no install, the AUR still asked
fresh
go
check "repos up to date: no -Su, the AUR still runs" bash -c "! grep -q '^pacman -Su ' '$calls' && grep -q aur-update '$calls'"

# 13. only packages IgnorePkg holds back: nothing to install
fresh
go STUB_PENDING="nano 8.0-1 -> 8.1-1 [ignored]"
check "ignored packages alone: no install, 'nothing'" bash -c "! grep -qE '^pacman -Su ' '$calls' && grep -qE ' nothing 0$' '${logf%.log}.last'"

# 14. /boot on an automount: touched so it mounts; one that can't be mounted: nothing installed
fresh
go STUB_PENDING="linux 1-1 -> 2-1" STUB_AUTOFS=ok
check "boot automount: mounted, then updated" ran "^pacman -Su --noconfirm"
fresh
go STUB_PENDING="linux 1-1 -> 2-1" STUB_AUTOFS=stuck
check "boot automount that can't mount: no pacman" bash -c "[[ $rc == 0 ]] && ! grep -q '^pacman -S' '$calls'"

# 15. a daemon left by a package's hook holds the output open: the power-off doesn't wait for it
fresh
cp "$bin/pacman" "$tmp/pacman.plain"
sed -i '2i [[ $1 == -Su ]] \&\& { /usr/bin/sleep 30 \& }' "$bin/pacman"
go STUB_PENDING="nano 8.0-1 -> 8.1-1"
mv "$tmp/pacman.plain" "$bin/pacman"
check "a hook's leftover daemon: done in under 15 s ($secs s)" test "$secs" -lt 15
check "and the update was done" grep -qE ' updated 1$' "${logf%.log}.last"

# 16. a download that had to be killed leaves its own lock: removed, as no install ran
fresh
sed -i '2i [[ $1 == -Suw ]] \&\& { : >"$C4_PACMAN_LOCK"; exit 137; }' "$bin/pacman"
go STUB_PENDING="nano 8.0-1 -> 8.1-1"
check "a killed download: its lock removed, nothing installed" bash -c "[[ ! -e '$tmp/db.lck' ]] && ! grep -q '^pacman -Su ' '$calls'"

((fails == 0)) || { echo "update-at-shutdown tests: $fails FAILED"; exit 1; }
echo "update-at-shutdown tests: OK"
