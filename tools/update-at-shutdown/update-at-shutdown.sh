#!/usr/bin/env bash
# caelestia4: update packages while the computer powers off or restarts, also after a plain `systemctl poweroff` or
# `systemctl reboot` from a terminal (Nexus > Updates > Update before shutting down). tools/update-at-shutdown-service.sh
# installs a root-owned copy of this script as /usr/local/lib/caelestia4/update-at-shutdown, the ExecStop of
# caelestia4-update-at-shutdown.service: a unit started at boot that does nothing until it is stopped. It is ordered
# after the network, the resolver and the filesystems, and stopping runs in reverse order, so this runs while they are
# all still up.
#
# It does something only when all of these hold, else it exits at once:
#   - the stop is part of a power-off or a restart (a poweroff.target or reboot.target job is queued): not a plain
#     `systemctl stop` or restart of the unit, disabling it, halt, kexec, soft-reboot or rescue;
#   - the option is on: /var/lib/caelestia4/update-at-shutdown/enabled says 1 (the shell keeps it in step with
#     updates.updateBeforePowerOff; root reads no file in the home at shutdown);
#   - the shell didn't already update for this power-off (its marker, /run/caelestia4-update-at-shutdown/done);
#   - the battery allows it (at least 30 % with no charger, 15 % in any case; no battery: yes);
#   - pacman isn't running, and its lock isn't stale (that is for a person to look at: it is never removed here);
#   - the boot partition is mounted.
# Then, as root and with no password: the databases (offline: it ends there), the keyrings, the repo upgrade
# (downloaded first, under a time limit, then installed from the cache with none: pacman is never killed by this script), then AUR updates through
# /usr/local/lib/caelestia4/aur-update when tools/aur-update-service.sh installed it (it builds under its own
# unprivileged account). Rebuilds of this repo's packages need the account's password: never done here. A new Qt minor
# version holds everything back for the same reason: the shell must be rebuilt against it, and the next session would
# start without one. No new step starts after 50 minutes; the unit's stop limit is 80 minutes and the drop-ins raise
# poweroff.target's and reboot.target's job limit from 30 to 90 minutes, so systemd doesn't force the power-off first.
#
# Logs: /var/log/caelestia4/update-at-shutdown.log (and .log.1, the run before), the journal
# (journalctl -b -1 -u caelestia4-update-at-shutdown), and a one-line summary in update-at-shutdown.last:
# "EPOCH KIND RESULT COUNT", RESULT being updated, failed, nothing, offline, held-qt, battery, locked or busy. Always
# exits 0: an update must never be why the computer doesn't power off.
# Tests override the paths: C4_SHUTDOWN_LOG, C4_SHUTDOWN_STATE, C4_SHUTDOWN_RUN, C4_SYSFS_POWER, C4_SHUTDOWN_PATH,
# C4_SHUTDOWN_LIB, C4_AUR_SCRIPT, C4_AUR_LOG, C4_PACMAN_LOCK, C4_SHUTDOWN_LOCK_WAIT, C4_PACMAN_GNUPG.
# shellcheck disable=SC2154 # (c4_keyrings comes from the copy of update-sudo-state.sh, sourced below)
set -uo pipefail
umask 022

log=${C4_SHUTDOWN_LOG:-/var/log/caelestia4/update-at-shutdown.log}
last=${log%.log}.last
state=${C4_SHUTDOWN_STATE:-/var/lib/caelestia4/update-at-shutdown}
run_dir=${C4_SHUTDOWN_RUN:-/run/caelestia4-update-at-shutdown}
sysfs=${C4_SYSFS_POWER:-/sys/class/power_supply}
lib=${C4_SHUTDOWN_LIB:-/usr/local/lib/caelestia4}
aur_script=${C4_AUR_SCRIPT:-$lib/aur-update}
aur_stamp=$lib/aur-update.stamp
aur_log=${C4_AUR_LOG:-/var/log/caelestia4/aur-update.log}
pacman_lock=${C4_PACMAN_LOCK:-/var/lib/pacman/db.lck}
pacman_gnupg=${C4_PACMAN_GNUPG:-/etc/pacman.d/gnupg}
# Root's own PATH, never one from the environment (tests: their stubs first)
export PATH=${C4_SHUTDOWN_PATH:-/usr/local/sbin:/usr/local/bin:/usr/bin}
export LC_ALL=C.UTF-8
# How long a running pacman is waited for, and after how long no new step starts (seconds)
lock_wait=${C4_SHUTDOWN_LOCK_WAIT:-1200}
budget=$((50 * 60))
# Counted from here, the wait for pacman included: the last step must have the 30 minutes left until the unit's stop limit
stop_at=$(($(date +%s) + budget))
marker_max_age=$((15 * 60))
battery_min=30
battery_min_charging=15

say() { printf 'caelestia4-update-at-shutdown: %s\n' "$*"; }
# Plymouth hides the console while it shows its splash: the step goes there too
show() {
  say "$*"
  command -v plymouth >/dev/null && timeout 2 plymouth --ping 2>/dev/null && timeout 2 plymouth display-message --text="Updating: $*" 2>/dev/null
  return 0
}
# The log's tee gets the end of the output before the script exits. At most 5 s: a daemon a package's hook started may
# hold the pipe open for good, and waiting for that would hold the power-off (systemd ends what is left of the unit)
end_log() {
  local i
  exec >/dev/null 2>&1
  for ((i = 0; i < 25; i++)); do
    kill -0 "$tee_pid" 2>/dev/null || break
    sleep 0.2
  done
  exit 0
}
summary() { printf '%s %s %s %s\n' "$(date +%s)" "$kind" "$1" "${2:-0}" >"$last.new" && mv -f "$last.new" "$last"; }
finish() {
  summary "$1" "${2:-0}"
  say "Done ($1)."
  end_log
}

# ---- 1. only a power-off or a restart. The queued job tells (systemctl list-jobs: "ID UNIT TYPE STATE"); suspend
# never stops units, so it never comes here
jobs=$(systemctl list-jobs --no-legend --plain 2>/dev/null)
kind=$(awk '$3 == "start" && ($2 == "poweroff.target" || $2 == "reboot.target") { sub(/\.target$/, "", $2); print $2; exit }' <<<"$jobs")
if [[ -z $kind ]]; then
  say "Not a power-off or a restart: nothing to do."
  exit 0
fi

# ---- 2. the option, from the copy the shell keeps. The account owns that folder: only a plain file is read, and only a
# few bytes, with a time limit (a FIFO or a link there mustn't hang or redirect root). Missing: off
f=$state/enabled
v=""
[[ -f $f && ! -L $f ]] && v=$(timeout 2 head -c 8 -- "$f" 2>/dev/null)
if [[ $v != 1* ]]; then
  say "Update before shutting down is off."
  exit 0
fi

# From here on this run's log: the one before kept as .1
install -d -m 0755 "$(dirname "$log")"
[[ -f $log ]] && mv -f "$log" "$log.1"
# (-p: a console or journal that goes away doesn't end the tee, whose closed pipe would kill a pacman half way)
exec > >(tee -p -a "$log") 2>&1
tee_pid=$!
say "$(date '+%F %T'): $kind"

# ---- 3. the shell already updated (or skipped, or found nothing) for this power-off: "RESULT EPOCH", written right
# before it powers off. An old one is from a power-off that was refused or never came: it doesn't count
m=$run_dir/done
if [[ -f $m && ! -L $m ]]; then
  read -r m_result m_time <<<"$(timeout 2 head -c 64 -- "$m" 2>/dev/null | head -n 1)"
  m_age=-1
  [[ $m_time =~ ^[0-9]{1,12}$ ]] && m_age=$(($(date +%s) - 10#$m_time))
  if ((m_age >= 0 && m_age <= marker_max_age)); then
    # (The account's text, on root's console: letters only)
    say "Already done by the shell: ${m_result//[^a-z-]/}"
    end_log
  fi
  say "The shell's marker is not from this power-off: ignored."
fi

# ---- 4. the battery: as scripts/caelestia4/update-before-power-off.sh reads it. The lowest battery counts; a device's
# own (a mouse, scope Device) doesn't; no battery at all is a yes
battery_ok() {
  local d type online=0 cap low=-1
  for d in "$sysfs"/*; do
    [[ -r $d/type ]] || continue
    type=$(<"$d/type")
    case $type in
      Mains | USB*) [[ $(cat -- "$d/online" 2>/dev/null) == 1 ]] && online=1 ;;
      Battery)
        [[ $(cat -- "$d/scope" 2>/dev/null) == Device ]] && continue
        cap=$(cat -- "$d/capacity" 2>/dev/null)
        [[ $cap =~ ^[0-9]+$ ]] || continue
        ((low < 0 || cap < low)) && low=$cap
        ;;
    esac
  done
  ((low < 0)) && return 0
  ((low < battery_min_charging)) && return 1
  ((online == 0 && low < battery_min)) && return 1
  return 0
}
battery_ok || { say "The battery is low: not updating."; finish battery; }

# ---- 5. pacman's lock: a running pacman is waited for (it may be the shell's update, finishing); a lock with no
# pacman is stale, which a person must look at (removing it could break a transaction that was cut)
waited=0
while [[ -e $pacman_lock ]]; do
  if ! pgrep -x pacman >/dev/null 2>&1; then
    say "pacman's lock is there with no pacman running ($pacman_lock): not updating. Remove it once nothing uses pacman."
    finish locked
  fi
  if ((waited >= lock_wait)); then
    say "pacman is still running after $((lock_wait / 60)) min: not updating."
    finish busy
  fi
  ((waited == 0)) && show "waiting for pacman"
  sleep 2
  waited=$((waited + 2))
done

# ---- 6. the boot partition. One mounted on demand (an automount: systemd's own for a systemd-boot layout) can have been
# unmounted since, and can't always be mounted again during a shutdown: a kernel update would then write its image into
# the empty folder below it. Touched once to mount it; still not there, nothing is updated
for m in /boot /efi /boot/efi; do
  boot_fs() { findmnt -rn -o FSTYPE --mountpoint "$m" 2>/dev/null | tail -n 1; }
  [[ $(boot_fs) == autofs ]] || continue
  timeout -k 5 20 ls "$m/" >/dev/null 2>&1
  if [[ $(boot_fs) == autofs ]]; then
    say "$m can't be mounted during this shutdown: not updating."
    finish failed
  fi
done

# A download step, safe to cut: pacman unlocks and exits on SIGINT before it installs anything. One that had to be killed
# leaves its lock, which would block every later update: that lock is this script's own, from a pacman that only
# downloaded, so it goes
download() {
  local limit=$1 rc
  shift
  timeout -s INT -k 1m "$limit" pacman "$@" </dev/null
  rc=$?
  ((rc == 137)) && ! pgrep -x pacman >/dev/null 2>&1 && rm -f -- "$pacman_lock"
  return "$rc"
}

# pacman's keyring has its gpg-agent behind systemd's sockets (gpg-agent@etc-pacman.d-gnupg.socket and the like). They
# still accept during a shutdown, but the service behind them can't start any more, so gpg gets an end of file and the
# keyring's install step imports no key at all, only printing an error: a later upgrade then fails on a new packager's
# signature. With the dead sockets gone gpg starts an agent of its own; systemd makes them again at boot
own_gpg_agent() {
  local s
  for s in "$pacman_gnupg"/S.*; do
    [[ -S $s ]] && rm -f -- "$s"
  done
  return 0
}

# The AUR script, with the homes hidden from it and from the builds it runs, as ProtectHome=yes does in its own service.
# Not for this whole unit: a package's hooks need the real folders (systemd-tmpfiles fails on a hidden /home or /root)
run_aur() {
  if [[ $(id -u) != 0 ]]; then # (tests)
    "$aur_script"
    return
  fi
  # shellcheck disable=SC2016 # (expanded by that bash)
  unshare --mount --propagation private -- bash -c '
    for d in /home /root /run/user; do
      [[ ! -d $d ]] || mount -t tmpfs -o ro,mode=000 tmpfs "$d" || exit 1
    done
    exec "$1"' bash "$aur_script"
}

# ---- 7. the databases. Offline, or with no mirror answering, it ends here after 3 minutes at most: nothing after this
# could work
show "checking for updates"
if ! download 3m -Sy --noconfirm; then
  say "The package databases could not be downloaded (offline?): nothing updated."
  finish offline
fi
# (Less what IgnorePkg holds back, which -Su leaves alone)
count=$(pacman -Qu 2>/dev/null | grep -vc '\[ignored\]')

# ---- 8. a new Qt minor version holds everything back: the shell and its plugins link Qt's private API and must be
# rebuilt against it with the account's password (Update everything), or the next session starts with no shell
qt_minor() { sed -nE 's/^([0-9]+\.[0-9]+).*/\1/p'; }
qt_old=$(pacman -Q qt6-base 2>/dev/null | awk '{ print $2 }' | qt_minor)
qt_new=$(pacman -Sp --print-format '%v' qt6-base 2>/dev/null </dev/null | tail -n 1 | qt_minor)
if [[ -n $qt_old && -n $qt_new && $qt_old != "$qt_new" ]]; then
  say "Qt $qt_old -> $qt_new: the shell must be rebuilt with your password, so nothing is updated here. Run Update everything in Nexus > Updates."
  finish held-qt
fi

result=nothing
repo_ok=1
if ((count > 0)); then
  own_gpg_agent
  # ---- 9. the keyrings first (an old one fails the whole upgrade on a signature), in update-sudo-state.sh's list:
  # root's own copy of it. Their failing only warns: if it matters, the upgrade says so
  keyrings_all=(archlinux-keyring cachyos-keyring)
  if [[ -f $lib/update-sudo-state.sh && ! -L $lib/update-sudo-state.sh ]]; then
    # shellcheck source=/dev/null
    source "$lib/update-sudo-state.sh" && keyrings_all=("${c4_keyrings[@]}")
  fi
  keyrings=()
  for k in "${keyrings_all[@]}"; do
    pacman -Q "$k" >/dev/null 2>&1 && pacman -Si "$k" >/dev/null 2>&1 && keyrings+=("$k")
  done
  if ((${#keyrings[@]})); then
    show "signing keys"
    if download 5m -Sw --needed --noconfirm "${keyrings[@]}"; then
      pacman -S --needed --noconfirm "${keyrings[@]}" </dev/null || say "The signing keys could not be updated."
    else
      say "The signing keys could not be downloaded."
    fi
  fi

  # ---- 10. repo packages: downloaded under a time limit (cut or failed: nothing changes), then installed from the
  # cache with none. An install is never cut by this script
  show "downloading repo packages"
  if ! download 20m -Suw --noconfirm; then
    say "The repo packages could not be downloaded (offline?): nothing updated."
    finish offline
  fi
  if (($(date +%s) >= stop_at)); then
    say "Out of time: the repo packages are left for next time."
    finish nothing
  fi
  show "installing $count repo packages"
  if pacman -Su --noconfirm </dev/null; then
    result=updated
  else
    say "pacman stopped: read why above. Nothing from the AUR is touched."
    result=failed
    repo_ok=""
  fi
else
  say "Repo packages are up to date."
fi

# ---- 11. AUR packages, when tools/aur-update-service.sh installed its script (stamp and script there): run directly, as
# root (a systemctl start of its unit would be refused now, during shutdown). It builds under its own account and
# writes its own log. Not after a failed repo upgrade (a partial upgrade)
if [[ -n $repo_ok && -f $aur_script && ! -L $aur_script && -f $aur_stamp ]]; then
  if (($(date +%s) >= stop_at)); then
    say "Out of time: AUR packages are left for next time."
  else
    show "AUR packages"
    C4_AUR_BUILD_TIMEOUT=20m C4_AUR_STOP_AT=$stop_at run_aur </dev/null
    rc=$?
    case $rc in
      0) say "AUR packages: done (log: $aur_log)." ;;
      2) say "AUR packages: some are left for next time (log: $aur_log)." ;;
      *)
        say "AUR packages: the update failed, exit $rc (log: $aur_log)."
        result=failed
        ;;
    esac
    [[ $rc == 0 || $rc == 2 ]] && [[ $result == nothing ]] && grep -q '^:: Updated: ' "$aur_log" 2>/dev/null && result=updated
  fi
else
  say "AUR packages: not updated here (needs the AUR service of Nexus > Updates, and a repo upgrade that worked)."
fi

# ---- 12. this repo's own packages (the shell, the plugin, our native module) are built with the account's password:
# never here
say "Rebuilds of caelestia_4's own packages are skipped here: they need your password (Update everything)."
# (The agent gpg started for the keyring, if any)
((count > 0)) && timeout 10 gpgconf --homedir "$pacman_gnupg" --kill all >/dev/null 2>&1
finish "$result" "$count"
