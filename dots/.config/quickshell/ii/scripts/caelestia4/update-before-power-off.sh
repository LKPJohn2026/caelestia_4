#!/usr/bin/env bash
# caelestia4: update before a Shutdown or Restart from the shell (Nexus > Updates > Update before shutting down). The
# shell (modules/caelestia/adapters/SessionCommands.qml) runs it twice:
#
#   update-before-power-off.sh run KIND [--nothing-pending] [--no-countdown] -- CMD...
#       The worker, as a user unit of its own (systemd-run --user), so neither closing the terminal nor restarting the
#       shell can stop it. KIND is poweroff or reboot; CMD what the button runs, run as it is at the end when it isn't
#       the plain power action (a custom session command, or systemctl reboot --firmware-setup). It installs only what
#       needs no password on this computer (system-update.sh --passwordless: the repo upgrade through the rule of
#       tools/update-sudo-rule.sh, AUR updates through tools/aur-update-service.sh), and powers off or restarts
#       afterwards in every case but one: the person cancelled during the countdown. Nothing to update: at once.
#       --nothing-pending: the shell's own check is fresh and found nothing; --no-countdown: nobody can answer it (the
#       lock screen), only a notification says what happens.
#   update-before-power-off.sh view
#       In the terminal: the countdown's keys (Enter: skip the update and shut down now; Esc, or closing the window:
#       don't shut down), then the update's log as it is written (the log of Update everything,
#       ~/.local/state/caelestia4/update.log). Closing it after the countdown changes nothing.
#   update-before-power-off.sh mirror 0|1
#       The option, copied for the shutdown service (tools/update-at-shutdown-service.sh), which reads it as root at
#       shutdown and so mustn't read the home: written only where that service made a folder this account can write.
#
# Not on low battery (below 30 % with no charger, or 15 % in any case: a kernel update cut by an empty battery can leave
# the computer unable to start). After an update (or a skip, or nothing to do) it leaves a marker in
# /run/caelestia4-update-at-shutdown, the folder the shutdown service makes for this account, so that service doesn't
# update a second time while the computer powers off. When the repo upgrade would need a password here, it leaves none:
# the service, which runs as root, updates instead, if it is installed.
# shellcheck disable=SC2154 # (c4_state is set by update-sudo-state.sh, sourced below)
set -uo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
here=$(dirname -- "$self")
source "$here/tr.sh"

ctl=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/caelestia4-power-off
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4"
log_file="$state_dir/update.log"
update_lock="${XDG_RUNTIME_DIR:-/tmp}/caelestia4-update.lock"
marker_dir=${C4_SHUTDOWN_RUN:-/run/caelestia4-update-at-shutdown}
mirror_dir=${C4_SHUTDOWN_STATE:-/var/lib/caelestia4/update-at-shutdown}
sysfs=${C4_SYSFS_POWER:-/sys/class/power_supply}
system_update=${C4_SYSTEM_UPDATE:-$here/system-update.sh}
aur_service=caelestia4-aur-update.service
aur_script=${C4_AUR_SCRIPT:-/usr/local/lib/caelestia4/aur-update}
countdown=${C4_POWER_OFF_COUNTDOWN:-10} # seconds
pacman_wait=${C4_POWER_OFF_PACMAN_WAIT:-1200} # seconds, for a pacman still installing when this ends
busy="" # set once an update may be installing
lock_wait=${C4_POWER_OFF_LOCK_WAIT:-3600} # seconds, for an Update everything that is running
# The battery levels below which nothing is installed: with no charger, and in any case (a weak charger can still lose)
battery_min=30
battery_min_charging=15

say() { printf '\e[1;32m:: %s\e[0m\n' "$*"; }
warn() { printf '\e[1;33m:: %s\e[0m\n' "$*"; }
notify() { command -v notify-send >/dev/null && notify-send -a "caelestia-shell" -u "$1" "$2" "${3:-}"; return 0; }
phase() { printf '%s\n' "$1" >"$ctl/phase.new" && mv -f "$ctl/phase.new" "$ctl/phase"; }

# Whether the battery allows an update: yes with no battery (a desktop), with a charger and at least
# battery_min_charging %, or without one and at least battery_min %. The lowest battery counts (some laptops have two);
# a device's own battery (a mouse: scope Device) doesn't. The same in tools/update-at-shutdown/update-at-shutdown.sh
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

# For the shutdown service: this boot's update is done (updated, failed, skipped, nothing), so it doesn't run its own.
# Only into the folder it made (a tmpfs, so a marker is always this boot's)
mark() {
  [[ -d $marker_dir && -w $marker_dir ]] || return 0
  printf '%s %s\n' "$1" "$(date +%s)" >"$marker_dir/done.new" && mv -f "$marker_dir/done.new" "$marker_dir/done"
}

# The command as the button gave it, when it is more than the plain power action
is_plain() {
  local n=${#cmd[@]} w
  ((n == 0)) && return 0
  w=${cmd[0]}
  if [[ ($w == systemctl || $w == loginctl) && $n == 2 ]]; then
    w=${cmd[1]}
  elif ((n != 1)); then
    return 1
  fi
  w=${w//-/}
  w=${w//_/}
  [[ ${w,,} == "$kind" ]]
}

# The end of every run but a cancel: the power action, the update having worked or not (the owner's choice: an update
# must never keep the computer from shutting down). Through logind with no password prompt, or the button's own
# command when it is more than that. Refused (another account is logged in, or something else holds an inhibitor): exit 1, and the shell asks
# logind itself, which lets the person confirm with their password, as before this option
power_off() {
  local i
  trap - EXIT
  # This run was cut (its unit stopped), or the other update waited for is still at it: a pacman still installing is in
  # a scope of its own, which the power-off would stop half way. Waited for, 20 minutes at most
  if [[ -n $busy ]]; then
    for ((i = 0; i < pacman_wait; i++)); do
      pgrep -x pacman >/dev/null 2>&1 || break
      sleep 1
    done
  fi
  phase finished
  say "$(tr_ "Shutting down now.")"
  if ! is_plain; then
    "${cmd[@]}" && exit 0
  else
    systemctl "$kind" --no-ask-password 2>/dev/null && exit 0
    loginctl "$kind" --no-ask-password 2>/dev/null && exit 0
  fi
  warn "$(tr_ "The shutdown was refused: the shell asks for it again.")"
  exit 1
}

# Whether there is something to install that needs no password: a fresh check of the repos (checkupdates, which
# doesn't touch pacman's own databases) and of the AUR when AUR updates can run with no password. A failed check
# (offline: the update would fail too) installs nothing, and sets check_failed
pending() {
  local rc out
  out=$(timeout 30 checkupdates 2>/dev/null)
  rc=$?
  [[ $rc == 0 && -n $out ]] && return 0
  # (checkupdates: 2 is nothing to update, anything else a failure)
  [[ $rc == 0 || $rc == 2 ]] || check_failed=1
  # (No AUR step can run here without a password: nothing of the AUR to wait for)
  [[ -n $aur_ok ]] || return 1
  [[ -n $(pacman -Qqm 2>/dev/null) ]] || return 1
  local h
  for h in yay paru; do
    if command -v "$h" >/dev/null; then
      out=$(env -u GOROOT -u GOBIN timeout 30 "$h" -Qua 2>/dev/null)
      # (NF: no output at all is still one empty line here)
      awk 'NF && $1 !~ /^(caelestia4-|illogical-impulse-)/ && !/[[(]ignored/ { n++ } END { exit !n }' <<<"$out"
      return
    fi
  done
  # (No helper to ask, but the service would look: assumed something to do)
  return 0
}

run() {
  kind=${1:-}
  shift || true
  [[ $kind == poweroff || $kind == reboot ]] || { echo "Usage: $0 run poweroff|reboot [--nothing-pending] [--no-countdown] -- CMD..." >&2; exit 2; }
  local nothing="" quiet=""
  while (($#)); do
    case $1 in
      --nothing-pending) nothing=1 ;;
      --no-countdown) quiet=1 ;;
      --) shift; break ;;
    esac
    shift
  done
  cmd=("$@")

  mkdir -p "$state_dir" "$ctl" || exit 1
  rm -f "$ctl/skip" "$ctl/cancel"
  printf '%s\n' "$$" >"$ctl/pid"
  phase checking
  # (Not emptied under an Update everything that is writing it)
  if flock -n "$update_lock" true 2>/dev/null; then : >"$log_file"; fi
  exec >>"$log_file" 2>&1 </dev/null
  # From here every way out powers off, but a cancel
  trap power_off EXIT
  trap 'exit 143' TERM HUP INT
  if [[ $kind == reboot ]]; then say "$(tr_ "Update before restarting: %1" "$(date '+%F %T')")"
  else say "$(tr_ "Update before shutting down: %1" "$(date '+%F %T')")"; fi

  if ! battery_ok; then
    warn "$(tr_ "The battery is low: shutting down without updating.")"
    notify normal "$(tr_ "The battery is low: shutting down without updating.")"
    mark "skipped-battery"
    exit 0
  fi

  # Databases of its own for checkupdates (system-update.sh's too): the shell's check may be using the default ones now,
  # and their lock would make this one fail
  export CHECKUPDATES_DB="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia4/checkup-db"
  mkdir -p "$CHECKUPDATES_DB"
  rm -f "$CHECKUPDATES_DB/db.lck" # (of a check that was killed: one worker runs at a time)

  # What runs with no password here: the repo upgrade through the sudo rule, AUR updates through the service (or the
  # older pacman-wide rule). With no rule, nothing does: the shutdown service, as root, updates instead if installed.
  # Passwordless sudo that is on now (wide temporary) counts as the wide rule; system-update.sh asks again before each
  # step, and says 3 below when it ended meanwhile
  source "$here/update-sudo-state.sh"
  c4_sudo_state
  if [[ $c4_state != split && $c4_state != wide ]]; then
    warn "$(tr_ "Repo upgrades need a password here: nothing is installed before shutting down. Turn on Repo upgrades without a password in Nexus > Updates.")"
    exit 0
  fi
  aur_ok=""
  [[ $c4_state == wide ]] && aur_ok=1
  [[ -f $aur_script && $(systemctl show -p LoadState --value "$aur_service" 2>/dev/null) == loaded ]] && aur_ok=1

  check_failed=""
  if [[ -n $nothing ]] || ! pending; then
    if [[ -n $check_failed ]]; then
      # (No marker: the shutdown service tries for itself)
      warn "$(tr_ "Couldn't check for updates: shutting down without updating.")"
      exit 0
    fi
    say "$(tr_ "Nothing to update.")"
    mark "nothing"
    exit 0
  fi

  # The countdown: the terminal (view) asks; a skip shuts down at once, a cancel does nothing at all
  if [[ -z $quiet ]] && ((countdown > 0)); then
    phase countdown
    notify normal "$(tr_ "Updating before shutting down")" "$(tr_ "In %1 s. The terminal can skip it or cancel the shutdown." "$countdown")"
    local i
    for ((i = 0; i <= countdown * 5; i++)); do
      # (Once more after the last wait, so a key pressed in it counts)
      ((i == 0)) || sleep 0.2
      if [[ -e $ctl/cancel ]]; then
        trap - EXIT
        rm -f "$ctl/pid"
        phase cancelled
        say "$(tr_ "Cancelled: not shutting down.")"
        exit 0
      fi
      if [[ -e $ctl/skip ]]; then
        say "$(tr_ "Update skipped.")"
        mark "skipped"
        exit 0
      fi
    done
  else
    notify normal "$(tr_ "Updating before shutting down")" "$(tr_ "The computer shuts down by itself afterwards.")"
  fi

  # An Update everything still running: waited for (shutting down would cut its pacman), then this one finds the rest
  if ! flock -n "$update_lock" true 2>/dev/null; then
    phase waiting
    busy=1
    say "$(tr_ "Waiting for the update that is already running…")"
    if ! flock -w "$lock_wait" "$update_lock" true 2>/dev/null; then
      # (No marker: the shutdown service waits for a pacman still running)
      warn "$(tr_ "The other update is still running: shutting down without waiting any longer.")"
      exit 0
    fi
  fi

  phase updating
  busy=1
  # No shutdown, sleep or power key while pacman works: a second power-off would stop its scope half way (blocked for
  # requests without root; tried first, as its own failure can't be told from the update's)
  local rc what=shutdown:sleep:idle:handle-power-key:handle-suspend-key:handle-hibernate-key:handle-lid-switch
  if command -v systemd-inhibit >/dev/null && systemd-inhibit --no-ask-password --what="$what" --mode=block true 2>/dev/null; then
    C4_UPDATE_LOGGED=1 C4_UPDATE_AWAKE=1 systemd-inhibit --no-ask-password --what="$what" --mode=block --who=caelestia4 \
      --why="Updating before shutting down" "$system_update" --passwordless
    rc=$?
  else
    C4_UPDATE_LOGGED=1 C4_UPDATE_AWAKE=1 "$system_update" --passwordless
    rc=$?
  fi
  # 0 done, 1 failed, 3 nothing could run without a password (or a new Qt held it back): then no marker, the shutdown
  # service may still do what it can as root
  case $rc in
    0) mark "updated" ;;
    3) ;;
    *)
      mark "failed"
      notify critical "$(tr_ "The update before shutting down failed")" "$(tr_ "Shutting down anyway. Log: %1" "$log_file")"
      ;;
  esac
  exit 0
}

view() {
  local i phase="" shown="" key pid
  # The worker writes its pid first: waited for a little, as it may start just after this (a pid left by an earlier
  # run is a process that is gone)
  for ((i = 0; i < 50; i++)); do
    pid=$(cat -- "$ctl/pid" 2>/dev/null)
    [[ $pid =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null && break
    pid=""
    sleep 0.1
  done
  if [[ -z $pid ]]; then
    tr_ "Nothing is updating."
    echo
    sleep 2
    exit 0
  fi
  # Closing the window during the countdown is a cancel; afterwards it changes nothing
  trap '[[ $(cat -- "$ctl/phase" 2>/dev/null) == countdown ]] && : >"$ctl/cancel"; exit 0' HUP
  tail -n +1 -F --pid="$pid" -- "$log_file" 2>/dev/null &
  while kill -0 "$pid" 2>/dev/null; do
    phase=$(cat -- "$ctl/phase" 2>/dev/null)
    if [[ $phase == countdown ]]; then
      if [[ -z $shown ]]; then
        printf '\n\e[1;36m%s\e[0m\n' "$(tr_ "Updating before shutting down. Enter: skip the update and shut down now · Esc, or close this window: don't shut down")"
        shown=1
      fi
      if read -rsn1 -t 0.2 key; then
        if [[ -z $key ]]; then
          : >"$ctl/skip"
        elif [[ $key == $'\e' ]]; then
          : >"$ctl/cancel"
        fi
      elif (($? <= 128)); then
        # (Not a time-out: nothing left to read, no terminal. Only the countdown's own end then)
        sleep 0.2
      fi
    else
      sleep 0.2
    fi
  done
  wait 2>/dev/null
  if [[ $(cat -- "$ctl/phase" 2>/dev/null) == cancelled ]]; then
    sleep 2
  fi
  exit 0
}

mirror() {
  local v=${1:-} tmp
  [[ $v == 0 || $v == 1 ]] || { echo "Usage: $0 mirror 0|1" >&2; exit 2; }
  [[ -d $mirror_dir && -w $mirror_dir && ! -L $mirror_dir ]] || exit 0
  tmp=$(mktemp "$mirror_dir/.enabled.XXXXXX") || exit 1
  printf '%s\n' "$v" >"$tmp" && chmod 0644 "$tmp" && mv -f "$tmp" "$mirror_dir/enabled" || { rm -f "$tmp"; exit 1; }
}

case ${1:-} in
  run) shift; run "$@" ;;
  view) view ;;
  mirror) shift; mirror "$@" ;;
  *) echo "Usage: $0 run|view|mirror ..." >&2; exit 2 ;;
esac
