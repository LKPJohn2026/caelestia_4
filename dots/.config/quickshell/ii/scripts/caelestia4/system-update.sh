#!/usr/bin/env bash
# caelestia4: update everything with no questions besides the password: repo packages, AUR packages, then the packages
# built from this repo, the Caelestia plugin and our native module if Qt moved to a new minor release. Nexus > Updates
# and the bar's popout run this in a terminal, which closes by itself on success and stays open on a failure.
#
# Shaped after Omarchy's update (one run at a time, free space, no sleeping, pacman in a PID 1 scope). With the rule of
# tools/update-sudo-rule.sh the keyrings and the repo upgrade need no password, and sudo asks only right before the AUR
# step (none with tools/aur-update-service.sh on) or a rebuild, when that step has something to do; with that tool's older rule (pacman with any arguments) nothing
# asks; without a rule sudo asks at the start. While passwordless sudo is on (tools/passwordless-sudo-setup.sh) nothing
# asks either; when it ends half way, the steps left ask as they would without it. What can't be answered safely still stops the update: --noconfirm says
# no to removing a conflicting package, and that is for a person to look at.
#
# --passwordless (update-before-power-off.sh, before a Shutdown or Restart): nothing is asked, ever, and nothing reads
# the terminal. Only what runs with no password here runs: the keyrings and the repo upgrade through the rule (sudo -n,
# which fails at once rather than ask), AUR updates through the service, or the helper with the older pacman-wide rule.
# The rest is left for Update everything: AUR updates that would need the password, and every rebuild of this repo's
# packages. A new Qt minor version holds the whole repo upgrade back (the shell must be rebuilt against it, which needs
# the password), and the shell is never restarted. Exit codes: 0 done (something may be left for next time), 1 failed,
# 3 nothing ran (the repo upgrade needs a password here, the check for updates failed, or the new Qt held it back).
# shellcheck disable=SC2154 # (the c4_ variables are set by update-sudo-state.sh, sourced below)
set -uo pipefail

passwordless=""
[[ ${1:-} == --passwordless || -n ${C4_UPDATE_PASSWORDLESS:-} ]] && passwordless=1

self=$(readlink -f -- "${BASH_SOURCE[0]}")
source "$(dirname -- "$self")/tr.sh"
# c4_sudo_state, c4_nopasswd, c4_pacman_cmd and the keyrings, shared with tools/update-sudo-rule.sh
source "$(dirname -- "$self")/update-sudo-state.sh"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4"
log_file="$state_dir/update.log"
lock_file="${XDG_RUNTIME_DIR:-/tmp}/caelestia4-update.lock"
system_py="$(dirname -- "$self")/../../modules/caelestia/utils/scripts/system.py"
min_free_gib=10

heading() { printf '\n\e[1;32m:: %s\e[0m\n' "$*"; }
warn() { printf '\e[1;33m:: %s\e[0m\n' "$*" >&2; }
notify() { command -v notify-send >/dev/null && notify-send -a "caelestia-shell" -u "$1" "$2" "${3:-}"; return 0; }

# ---- already running: said before the log below is opened, which would empty that run's
if ! flock -n "$lock_file" true; then
  warn "$(tr_ "An update is already running.")"
  notify normal "$(tr_ "An update is already running.")"
  exit 0
fi

# ---- wrappers: a log of everything, and no sleeping while it runs (each exits with its command's code)
if [[ -z ${C4_UPDATE_LOGGED:-} ]]; then
  mkdir -p "$state_dir"
  export C4_UPDATE_LOGGED=1
  # (script runs this through the login shell, whose own config and quoting are nothing to depend on here: fish, for one)
  SHELL=/usr/bin/bash exec script -qefc "$(printf '%q ' "$self" "$@")" "$log_file"
fi
if [[ -z ${C4_UPDATE_AWAKE:-} ]]; then
  export C4_UPDATE_AWAKE=1
  # (Tried first: its own failure can't be told from the command's. Outside a local session it would ask for a password)
  if command -v systemd-inhibit >/dev/null && systemd-inhibit --no-ask-password --what=sleep:idle true 2>/dev/null; then
    exec systemd-inhibit --no-ask-password --what=sleep:idle --who=caelestia4 --why="Updating packages" "$self" "$@"
  fi
fi

# Nobody is here to answer: a git source that went private fails rather than waiting at "Username:" for good
export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -oBatchMode=yes"
# Before a power-off nothing may wait for an answer: no terminal to read, and an askpass that always says no
if [[ -n $passwordless ]]; then
  export SUDO_ASKPASS=/bin/false
  exec </dev/null
fi

# Below, what may start a daemon (gpg-agent, for one) doesn't inherit the lock: it would outlive this and hold it for good
exec {lock_fd}>"$lock_file"
flock -n "$lock_fd" || { warn "$(tr_ "An update is already running.")"; exit 0; }

# Ending on a failure: leave the terminal open, the reason is on it
finish_failed() {
  printf '\e[1;31m:: %s\e[0m\n' "$1" >&2
  notify critical "$(tr_ "The update did not finish")" "$1"
  exec {lock_fd}>&-
  if [[ -t 0 && -z $passwordless ]]; then
    printf '\n%s\n' "$(tr_ "Log: %1" "$log_file")"
    read -rp "$(tr_ "Press Enter to close.") "
  fi
  exit 1
}

avail=$(df --output=avail --block-size=1 / 2>/dev/null | tail -n 1 | tr -d ' ')
if [[ $avail =~ ^[0-9]+$ ]] && ((avail < min_free_gib * 1024 * 1024 * 1024)); then
  finish_failed "$(tr_ "Only %1 GiB free on /: an update needs at least %2 GiB." "$((avail / 1024 / 1024 / 1024))" "$min_free_gib")"
fi

# ---- sudo: what the rules let run with no password (asked of sudo, which runs nothing for it and ignores a password given
# earlier): split (the keyrings and the repo upgrade), wide (any pacman command), off, or unknown (sudo doesn't say,
# which is taken as off)
c4_sudo_state
# Wide because passwordless sudo is on for a while: it may be over by now, so it is asked again before each step that
# counts on it. Once it is over, c4_state is what the rules alone give
still_wide() { [[ $c4_source != temporary ]] || c4_sudo_state; }
password_given=""
password_refused=""
# The password, once, kept fresh for long builds. Says why first; fails if sudo refused it, and from then on without
# asking again: the steps after it are skipped as they would be
ask_password() {
  still_wide
  [[ $c4_state == wide || -n $password_given ]] && return 0
  [[ -z $password_refused ]] || return 1
  # (Before a power-off: never asked, the step is left for Update everything)
  if [[ -n $passwordless ]]; then
    password_refused=1
    return 1
  fi
  warn "$1"
  sudo -v {lock_fd}>&- || { password_refused=1; return 1; }
  password_given=1
  (
    exec {lock_fd}>&-
    while kill -0 "$$" 2>/dev/null; do
      sudo -n true 2>/dev/null || exit 0
      sleep 60
    done
  ) &
  keepalive=$!
  trap 'kill "$keepalive" 2>/dev/null' EXIT
}
if [[ -n $passwordless && $c4_state != split && $c4_state != wide ]]; then
  warn "$(tr_ "No password rule: nothing is installed before shutting down.")"
  exit 3
fi
if [[ $c4_state != split && $c4_state != wide ]]; then
  ask_password "$(tr_ "No password rule (tools/update-sudo-rule.sh): sudo asks now.")" || finish_failed "$(tr_ "sudo was refused.")"
fi

# Before the repo steps: when passwordless sudo ended meanwhile and no rule covers them, what the start does without one
check_grant() {
  [[ $c4_source == temporary ]] || return 0
  still_wide
  [[ $c4_state != split && $c4_state != wide ]] || return 0
  if [[ -n $passwordless ]]; then
    warn "$(tr_ "No password rule: nothing is installed before shutting down.")"
    exit 3
  fi
  ask_password "$(tr_ "No password rule (tools/update-sudo-rule.sh): sudo asks now.")" || finish_failed "$(tr_ "sudo was refused.")"
}

# A pacman in this session's scope dies when upgrading systemd re-executes the user manager, half way through its
# transaction. A PID 1 scope survives that (c4_pacman_cmd: the command, in the form the sudo rule names)
root_pacman() {
  c4_pacman_cmd "$@"
  if [[ -n $passwordless ]]; then
    # (-n: a command the rule doesn't cover fails at once instead of asking; the form still matches the rule exactly)
    sudo -n "${c4_cmd[@]}" {lock_fd}>&-
  else
    sudo "${c4_cmd[@]}" {lock_fd}>&-
  fi
}

qt_minor() { pacman -Q qt6-base 2>/dev/null | sed -E 's/^\S+ ([0-9]+\.[0-9]+).*/\1/'; }
qt_before=$(qt_minor)

# Before a power-off, a new Qt minor version holds everything back: the shell and our plugins link Qt's private API and
# must be rebuilt against it, which needs the password, or the next session may start without a shell. A partial
# upgrade isn't allowed, so the whole repo upgrade waits for Update everything
if [[ -n $passwordless ]]; then
  # (Not known, offline for one: nothing either, rather than an upgrade that may bring the new Qt)
  pending=$(timeout 60 checkupdates 2>/dev/null)
  case $? in
    0 | 2) ;;
    *)
      warn "$(tr_ "Couldn't check for updates: shutting down without updating.")"
      exit 3
      ;;
  esac
  qt_new=$(awk '$1 == "qt6-base" { print $4 }' <<<"$pending" | sed -E 's/^([0-9]+\.[0-9]+).*/\1/')
  if [[ -n $qt_new && -n $qt_before && $qt_new != "$qt_before" ]]; then
    warn "$(tr_ "Qt %1 to %2 needs the shell rebuilt with your password: nothing is updated before shutting down. Use Update everything." "$qt_before" "$qt_new")"
    exit 3
  fi
fi

# ---- repo packages. The keyrings first: an old one fails the whole upgrade on a signature. Their failing doesn't stop
# anything: if it matters, the upgrade says so
# (In c4_keyrings' order, which the rule's commands follow)
keyrings=()
for k in "${c4_keyrings[@]}"; do
  pacman -Q "$k" >/dev/null 2>&1 && pacman -Si "$k" >/dev/null 2>&1 && keyrings+=("$k")
done
if ((${#keyrings[@]})); then
  heading "$(tr_ "Signing keys")"
  check_grant
  # (The rule covers them unless this script's list of keyrings changed after it was made)
  c4_pacman_cmd -Sy --needed --noconfirm "${keyrings[@]}"
  if [[ $c4_state == split ]] && ! c4_nopasswd "${c4_cmd[@]}" \
    && ! ask_password "$(tr_ "The sudo rule doesn't cover these signing keys: sudo asks now. Run sudo tools/update-sudo-rule.sh enable again to add them.")"; then
    warn "$(tr_ "The signing keys could not be updated.")"
  else
    root_pacman -Sy --needed --noconfirm "${keyrings[@]}" || warn "$(tr_ "The signing keys could not be updated.")"
  fi
fi

heading "$(tr_ "Repo packages")"
check_grant
root_pacman -Syu --noconfirm || finish_failed "$(tr_ "pacman stopped: read why above. Nothing from the AUR was touched.")"

# ---- AUR packages. With tools/aur-update-service.sh on, caelestia4-aur-update.service builds and installs them (started
# with no password through its polkit rule, without giving this account root); else the helper here does. Reviewing them is what gets skipped here. This fork's own packages are built from its repo: one with
# the same name on the AUR would otherwise be built and installed by nobody's choice
aur_failed=""
aur_skipped=""
aur_partial="" # (the service updated what it could, some left for next time)
helper=""
for h in yay paru; do
  command -v "$h" >/dev/null && { helper=$h; break; }
done
aur_service=caelestia4-aur-update.service
aur_log=/var/log/caelestia4/aur-update.log
aur_limit=${C4_AUR_WAIT_LIMIT:-3600} # seconds, before a power-off only
aur_script=${C4_AUR_SCRIPT:-/usr/local/lib/caelestia4/aur-update} # (tests: their own)
# The service's run, its log shown as it goes (made anew at its start: tail -F follows the new file from its start).
# Closing the terminal stops it (its polkit rule allows that too). 0 done; 2 something left for next time (its exit
# code, which the unit counts as a success); 3 the service can't do it (polkit said no: the rule is gone or another
# account's; or it can't run here, 78, or its script is gone, 203), so the helper does; 1 failed
run_aur_service() {
  local tpid out rc wpid=""
  tail -s 0.2 -n0 -F "$aur_log" 2>/dev/null {lock_fd}>&- &
  tpid=$!
  trap 'systemctl stop --no-ask-password "$aur_service" 2>/dev/null; kill "$tpid" $wpid 2>/dev/null; exit 1' INT TERM HUP
  # Before a power-off the builds get an hour, not the service's six: then it is stopped while a build runs (makepkg,
  # as the build account), never while pacman installs
  if [[ -n $passwordless ]]; then
    (
      exec {lock_fd}>&- >/dev/null 2>&1
      end=$(($(date +%s) + aur_limit))
      while (($(date +%s) < end)) || pgrep -x pacman || ! pgrep -u caelestia4-aur -x makepkg; do sleep 2; done
      systemctl stop --no-ask-password "$aur_service"
    ) &
    wpid=$!
  fi
  out=$(systemctl start --wait --no-ask-password "$aur_service" 2>&1 {lock_fd}>&-)
  rc=$?
  trap - INT TERM HUP
  [[ -z $wpid ]] || kill "$wpid" 2>/dev/null
  sleep 0.5
  kill "$tpid" 2>/dev/null
  wait "$tpid" 2>/dev/null
  if ((rc != 0)) && grep -qiE 'access denied|authenticat|not authorized|interactive' <<<"$out"; then
    return 3
  fi
  local status
  status=$(systemctl show -p ExecMainStatus --value "$aur_service" 2>/dev/null)
  if ((rc == 0)); then
    [[ $status == 2 ]] && return 2
    return 0
  fi
  [[ $status == 78 || $status == 203 ]] && return 3
  printf '%s\n' "$out" >&2
  return 1
}
aur_with_helper() {
  still_wide
  # Before a power-off the helper runs only when its sudo pacman needs no password (the older pacman-wide rule, or
  # passwordless sudo on now: should that end while a package builds, sudo -n fails and the package is left)
  if [[ -n $passwordless && $c4_state != wide ]]; then
    if [[ -n $(pacman -Qqm 2>/dev/null) ]]; then
      aur_skipped=1
      warn "$(tr_ "AUR updates need a password: left for next time.")"
    fi
    return 0
  fi
  if [[ -n $(pacman -Qqm 2>/dev/null) ]]; then
    if [[ -z $helper ]]; then
      aur_skipped=1
    elif curl -sf --connect-timeout 30 --retry 2 -A "caelestia4-update" -o /dev/null "https://aur.archlinux.org/rpc/?v=5&type=info&arg=base"; then
      heading "$(tr_ "AUR packages (%1)" "$helper")"
      own=$(pacman -Qqm | grep -E '^(caelestia4-|illogical-impulse-)' | paste -sd, -)
      aur_args=(-Sua --noconfirm --cleanafter)
      [[ -n $own ]] && aur_args+=(--ignore "$own")
      # (A sudo loop in the helper's config runs sudo -v, which the rule doesn't cover)
      if [[ $helper == yay ]]; then
        aur_args+=(--answerclean None --answerdiff None --answeredit None --removemake --sudoloop=false)
      else
        aur_args+=(--skipreview --removemake --nosudoloop)
      fi
      # (Before a power-off: sudo never asks, it fails)
      [[ -z $passwordless ]] || aur_args+=(--sudoflags -n)
      # (A language's own toolchain settings would build with the wrong Go)
      run_helper() { env -u GOROOT -u GOBIN "$helper" "$@" {lock_fd}>&-; }
      # Whether the helper has an update to install, ours left out as above (a failed check counts as none: sudo then
      # asks by itself if it has to)
      aur_pending() { { run_helper -Qua 2>/dev/null || true; } | awk '$1 !~ /^(caelestia4-|illogical-impulse-)/ { n++ } END { exit !n }'; }
      # With the split rule (or none, passwordless sudo having ended since the start) the helper's pacman asks for the
      # password: asked here, only when there is an update to install
      if [[ $c4_state != wide && -z $password_given ]] && aur_pending \
        && ! ask_password "$(tr_ "AUR updates install with the password: sudo asks now.")"; then
        aur_skipped=1
        warn "$(tr_ "No password: AUR packages are left for next time.")"
      else
        run_helper "${aur_args[@]}" || aur_failed=$(tr_ "%1 stopped: read why above." "$helper")
      fi
    else
      aur_skipped=1
      warn "$(tr_ "The AUR can't be reached: its packages are left for next time.")"
    fi
  fi
}
# (On: the unit loaded and its script there, as tools/aur-update-service.sh status reads it)
if [[ -n $(pacman -Qqm 2>/dev/null) && -f $aur_script &&
  $(systemctl show -p LoadState --value "$aur_service" 2>/dev/null) == loaded ]]; then
  heading "$(tr_ "AUR packages (no password)")"
  run_aur_service
  case $? in
    0) ;;
    2)
      aur_partial=1
      warn "$(tr_ "Some AUR packages are left for next time: see %1." "$aur_log")"
      ;;
    3)
      warn "$(tr_ "The AUR service can't do it for this account: the AUR helper does it.")"
      aur_with_helper
      ;;
    *) aur_failed=$(tr_ "The AUR update stopped: read why above (%1)." "$aur_log") ;;
  esac
else
  aur_with_helper
fi

# ---- everything of ours linking Qt's private API needs a rebuild on any new Qt minor. Also asked of the check Nexus shows,
# so a rebuild left over from an earlier failure is done too. Built, then installed through root_pacman: makepkg -i runs
# sudo -k, which would ask again without the rule, after a long build
components=$(python3 "$system_py" components 2>/dev/null) || components=""
needs() {
  COMPONENTS="$components" python3 -c '
import json, os, sys
try:
    data = json.loads(os.environ["COMPONENTS"])
except ValueError:
    sys.exit(2)
sys.exit(0 if any(c["name"] == sys.argv[1] and c.get("needsRebuild") for c in data["components"]) else 1)' "$1"
}
build_local() {
  local dir="$repo/packaging/$1" pkgs=() p why
  # (Passwordless sudo may end during any of the builds: asked for with a reason, not by a bare prompt of makepkg or
  # pacman, and before the next build is started. Once refused, the packages left aren't built for nothing)
  why=$(tr_ "The rebuild installs packages built here: sudo asks now.")
  ask_password "$why" || return 1
  (cd "$dir" && makepkg -Cfs --noconfirm {lock_fd}>&-) || return 1
  while read -r p; do
    [[ -f $p && $p != *-debug-* ]] && pkgs+=("$p")
  done < <(cd "$dir" && makepkg --packagelist)
  ((${#pkgs[@]})) || return 1
  ask_password "$why" || return 1
  root_pacman -U --noconfirm "${pkgs[@]}"
}
repo=$(COMPONENTS="$components" python3 -c 'import json, os; print(json.loads(os.environ["COMPONENTS"]).get("repo", ""))' 2>/dev/null)
qt_after=$(qt_minor)
rebuilt=""
rebuild_failed=""
rebuild_left=""
if [[ -n $passwordless ]]; then
  # (Before a power-off: building and installing our packages needs the password; Qt can't have moved, see above)
  if needs "Quickshell" || needs "Caelestia plugin" || needs "Caelestia4 native"; then
    rebuild_left=1
    warn "$(tr_ "The shell needs a rebuild: run Update everything.")"
  fi
elif [[ $qt_before != "$qt_after" ]] || needs "Quickshell" || needs "Caelestia plugin" || needs "Caelestia4 native"; then
  heading "$(tr_ "Qt %1 to %2: rebuilding the shell" "${qt_before:-?}" "${qt_after:-?}")"
  if [[ -z $repo || ! -d $repo/packaging/caelestia4-quickshell ]]; then
    rebuild_failed=$(tr_ "The caelestia_4 clone wasn't found: rebuild Quickshell and the plugin by hand (docs/install.md).")
  else
    builds=()
    for p in caelestia4-quickshell caelestia4-qtengine caelestia4-atlas caelestia4-wormhole; do
      pacman -Q "$p" >/dev/null 2>&1 && [[ -d $repo/packaging/$p ]] && builds+=("$p")
    done
    # Installing them (and makepkg's build dependencies) asks for the password with the split rule. Refused, they stay
    # as they are, and the plugin, which needs none, is still built
    if ((${#builds[@]})) && ! ask_password "$(tr_ "The rebuild installs packages built here: sudo asks now.")"; then
      warn "$(tr_ "No password: %1 not rebuilt." "${builds[*]}")"
      rebuild_failed=$(printf '%s, ' "${builds[@]}")
      rebuild_failed=${rebuild_failed%, }
      builds=()
    fi
    for p in "${builds[@]}"; do
      build_local "$p" || rebuild_failed="${rebuild_failed:+$rebuild_failed, }$p"
    done
    "$repo/tools/build-caelestia-plugin.sh" {lock_fd}>&- || rebuild_failed="${rebuild_failed:+$rebuild_failed, }Caelestia plugin"
    # Our native module (Caelestia4.Native), in a clone that has it
    if [[ -x $repo/tools/build-caelestia4-native.sh ]]; then
      "$repo/tools/build-caelestia4-native.sh" {lock_fd}>&- || rebuild_failed="${rebuild_failed:+$rebuild_failed, }Caelestia4 native"
    fi
    if [[ -n $rebuild_failed ]]; then
      rebuild_failed=$(tr_ "%1 didn't build: don't restart the shell until it does (docs/install.md)." "$rebuild_failed")
    else
      rebuilt=1
    fi
  fi
fi

[[ -z $rebuild_failed ]] || finish_failed "$rebuild_failed${aur_failed:+ $aur_failed}"
[[ -z $aur_failed ]] || finish_failed "$aur_failed"

# ---- done: what's left to do goes into the notification, as the terminal closes
message=""
note() { message="${message:+$message }$1"; }
if command -v pacdiff >/dev/null; then
  pacnew=$(pacdiff -o 2>/dev/null | wc -l)
  ((pacnew > 0)) && note "$(tr_ "%1 config files have a .pacnew to merge (pacdiff)." "$pacnew")"
fi
[[ -z $rebuild_left ]] || note "$(tr_ "The shell needs a rebuild: run Update everything.")"
[[ -d /usr/lib/modules/$(uname -r) ]] || note "$(tr_ "A new kernel is installed: restart when you can.")"
title=$(tr_ "Everything is up to date")
[[ -z $aur_skipped ]] || title=$(tr_ "Repo packages updated; AUR packages left for next time")
if [[ -n $aur_partial ]]; then
  title=$(tr_ "Updated; some AUR packages left for next time")
  note "$(tr_ "Why: %1" "$aur_log")"
fi

heading "$(tr_ "Done")"

if [[ -z $rebuilt ]]; then
  notify normal "$title" "$message"
  exit 0
fi

# The running shell still has the old Qt loaded. Not under a game or a lock screen: restarting the shell's own lock
# (lock.useHyprlock off) would kill it, so that one waits for the person whether locked or not. The notification goes
# first, as the shell is what shows it, and the check too, as the new shell reads the last one
fullscreen=$(hyprctl clients -j 2>/dev/null | jq '[.[] | select(.fullscreen != 0 and .fullscreen != false)] | length' 2>/dev/null)
hyprlock_used=$(jq -r '.lock.useHyprlock // false' "${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json" 2>/dev/null)
# (Tracked files only: an unfinished change or rebase went into that build, and the person should choose when it loads)
local_changes=$(git -C "$repo" status --porcelain --untracked-files=no 2>/dev/null)
[[ -z $local_changes ]] || note "$(tr_ "The caelestia_4 clone has local changes, and the rebuild includes them.")"
if [[ $fullscreen == 0 && $hyprlock_used == true && -z $local_changes ]] && ! pgrep -x hyprlock >/dev/null; then
  python3 "$system_py" updates >/dev/null 2>&1
  notify normal "$title" "$message"
  systemctl --user restart caelestia4-shell.service {lock_fd}>&- || finish_failed "$(tr_ "The shell didn't restart: systemctl --user status caelestia4-shell")"
else
  note "$(tr_ "The shell was rebuilt: run systemctl --user restart caelestia4-shell when you can.")"
  notify normal "$title" "$message"
fi
exit 0
