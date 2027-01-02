#!/usr/bin/env bash
# caelestia4: brings the last good version of the shell back when a new one doesn't start. caelestia4-shell.service runs
# it before each start and after each end, and the shell itself 45 seconds after its start (services/ShellGuard.qml).
# tools/uwsm-setup.sh installs a copy to ~/.local/lib/caelestia4/shell-guard.sh: outside the shell's own folder, so a
# broken update of the shell can't break this too.
#
# A version is three folders: the shell's QML and the two plugins it was built with. Its fingerprint is made from names,
# sizes and times, so a start reads no file's content; cp -a keeps the times, so a copy has the fingerprint of its
# original. Only a version that has never run well is ever replaced, only after three failed starts, and it is kept.
# Settings (config.json, shell.json, ~/.config/hypr), packages and boot entries are never touched.
#
# Usage: shell-guard.sh begin              before a start (ExecStartPre)
#        shell-guard.sh good PID           the shell with this process id has run long enough: keep a copy of it
#        shell-guard.sh ended              after an end (ExecStopPost, which sets SERVICE_RESULT)
#        shell-guard.sh restore [previous] by hand, also from a text console: the last good version, or the one before it
#        shell-guard.sh seen               the shell has told about the last return
#        shell-guard.sh status             one line for scripts/caelestia4/system-check.py
#
# In ~/.local/state/caelestia4/shell-guard: good and previous (the copies), failed-TIME (what was replaced), fails ("the
# fingerprint, how often it failed"), returned.json (the last return), swap (while folders are being replaced).
# Test hook: C4_GUARD_STOP_AT=STEP kills this script at that step (tools/tests/shell-guard).
set -uo pipefail

unit=caelestia4-shell.service
log="journalctl --user -u caelestia4-shell -b"
names=(ii Caelestia Caelestia4)
live=("${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/ii" "$HOME/.local/lib/qt6/qml/Caelestia" "$HOME/.local/lib/qt6/qml/Caelestia4")
state="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4/shell-guard"
run="${XDG_RUNTIME_DIR:-/run/user/$UID}/caelestia4-shell-guard"
max_fails=3
max_fails_back=2 # of a version this script put back: systemd's limit leaves it only two starts then (see the unit)

step() { [[ "${C4_GUARD_STOP_AT:-}" != "$1" ]] || kill -KILL $$; }

fingerprint() { # fingerprint <ii> <Caelestia> <Caelestia4>
  local name
  for name in "${names[@]}"; do
    printf '%s\n' "$name"
    # (.qmlls.ini: Quickshell itself replaces that one when it starts. caelestia4-install.json only names the commit, which
    # changes with every update: one that touched no file of the shell is no new version)
    [[ ! -d "$1" ]] || LC_ALL=C find "$1/" \( -name __pycache__ -o -name .git \) -prune -o \
      -type f ! -name .qmlls.ini ! -name caelestia4-install.json -printf '%P %s %T@\n' | LC_ALL=C sort
    shift
  done | sha256sum | cut -d' ' -f1
}
returned() { # returned <fingerprint>: this version is there because the last return by itself brought it
  jq -e --arg fp "$1" '.by == "guard" and .to == $fp' "$state/returned.json" >/dev/null 2>&1
}
known() { [[ -r "$state/$1/fingerprint" && "$(<"$state/$1/fingerprint")" == "$2" ]]; } # known good|previous <fingerprint>

# A folder that is a link belongs to someone who works on the shell: neither copied nor replaced
linked() {
  local dir
  for dir in "${live[@]}"; do [[ ! -L "$dir" ]] || return 0; done
  return 1
}

# The plugins use Qt's private API, which holds within one minor release only
qt_minor() { sed -nE 's/^([0-9]+\.[0-9]+).*/\1/p'; }
qt_moved() { # qt_moved <plugin folder>...: one of them was built for another Qt than the one installed
  local dir built now
  now=$(pacman -Q qt6-base 2>/dev/null | cut -d' ' -f2 | qt_minor)
  for dir in "$@"; do
    built=$(jq -r '.qt // ""' "$dir/caelestia4-build.json" 2>/dev/null | qt_minor)
    [[ -z "$built" || -z "$now" || "$built" == "$now" ]] || return 0
  done
  return 1
}

# One writer at a time. The wait is shorter than the 10 seconds systemd gives a unit's commands
take_lock() {
  mkdir -p "$state" "$run" && exec {lock_fd}>"$state/lock" && flock -w 8 "$lock_fd" && return
  echo "shell-guard: busy or no access to $state: nothing done" >&2
  exit 0
}

put() { printf '%s\n' "$2" >"$1.tmp" && mv -fT -- "$1.tmp" "$1"; } # put <file> <text>: whole or not at all

# ---- messages without a shell: Hyprland's own line of text. In the shell's language, from the good copy first, as the
# new one may be what is broken
tr_() { printf '%s' "${1//%1/"${2:-}"}"; }
load_texts() {
  local dir
  for dir in "$state/good/ii" "${live[0]}"; do
    if bash -n "$dir/scripts/caelestia4/tr.sh" 2>/dev/null; then
      # shellcheck source=/dev/null
      source "$dir/scripts/caelestia4/tr.sh"
      return
    fi
  done
}
say() { # say <version> <text>: once for each version and text until the next login
  grep -qsxF -- "$1 $2" "$run/said" && return
  printf '%s\n' "$1 $2" >>"$run/said"
  echo "shell-guard: $2"
  timeout 2 hyprctl notify 3 60000 0 "fontsize:16 $2" >/dev/null 2>&1
}

# ---- replacing the folders. First whole copies beside the live ones (NAME.c4-new), then the file `swap`, and from there on
# only renames. Interrupted before that file is there, nothing has happened; after it, the next start finishes the rest.
# So the three folders are always of one version when the shell starts
swap_value() { sed -n "s/^$1=//p" "$state/swap"; }
finish_swap() {
  local i dir kept old=() copy told
  kept="$state/$(swap_value kept)"
  if ! grep -qx swapped "$state/swap"; then
    for i in "${!names[@]}"; do
      dir="${live[i]}"
      if [[ -e "$dir.c4-new" ]]; then
        [[ ! -e "$dir" ]] || mv -T -- "$dir" "$dir.c4-old" || return 1
        step "between-${names[i]}"
        mv -T -- "$dir.c4-new" "$dir" || return 1
      elif [[ -e "$dir" ]] && grep -qx "without=${names[i]}" "$state/swap"; then
        mv -T -- "$dir" "$dir.c4-old" || return 1
      fi
      step "swapped-${names[i]}"
    done
    echo swapped >>"$state/swap"
  fi
  step swapped
  # What was replaced is kept (another file system makes these real copies, so a half one is made again)
  mkdir -p -- "$kept" || return 1
  for i in "${!names[@]}"; do
    [[ -e "${live[i]}.c4-old" ]] || continue
    rm -rf -- "${kept:?}/${names[i]}"
    mv -T -- "${live[i]}.c4-old" "$kept/${names[i]}" || return 1
  done
  step kept
  copy=$(swap_value copy)
  # (a file system that rounds times gives the copy another fingerprint: it must stay a known version)
  fingerprint "${live[@]}" >"$state/$copy/fingerprint"
  told=$(jq -n --arg at "$(swap_value at)" --arg from "$(swap_value from)" \
    --arg to "$(<"$state/$copy/fingerprint")" --arg kept "$kept" --arg by "$(swap_value by)" \
    '{at: $at, from: $from, to: $to, keptAs: $kept, by: $by, seen: ($by == "hand")}')
  [[ -z "$told" ]] || put "$state/returned.json" "$told"
  rm -f -- "$state/fails"
  step told
  rm -f -- "$state/swap"
  # The newest two of what was replaced
  mapfile -t old < <(find "$state" -maxdepth 1 -type d -name 'failed-*' | LC_ALL=C sort -r | tail -n +3)
  [[ ${#old[@]} -eq 0 ]] || rm -rf -- "${old[@]}"
}

# What an interrupted run left: a swap that began is finished, half copies go
tidy() {
  local dir
  if [[ -e "$state/swap" ]]; then
    finish_swap || echo "shell-guard: the last good version isn't completely back" >&2
  else
    for dir in "${live[@]}"; do rm -rf -- "$dir.c4-new"; done
  fi
  [[ -e "$state/good" || ! -e "$state/good.new/fingerprint" ]] || mv -T -- "$state/good.new" "$state/good"
  rm -rf -- "$state/good.new"
}

put_back() { # put_back good|previous guard|hand. 1: no such copy, 2: linked, 3: another Qt, 4: it couldn't be done
  local copy="$state/$1" i dir kept journal
  [[ -r "$copy/fingerprint" && -d "$copy/ii" ]] || return 1
  ! linked || return 2
  [[ ! -e "$state/swap" ]] || finish_swap || return 4
  # Going back can't help then: the copy's plugins don't load either
  ! qt_moved "$copy/Caelestia" "$copy/Caelestia4" || return 3
  kept="failed-$(date +%Y%m%d-%H%M%S-%3N)" # (they are sorted by name)
  journal="kept=$kept"$'\n'"copy=$1"$'\n'"by=$2"$'\n'"at=$(date -Iseconds)"$'\n'"from=$(fingerprint "${live[@]}")"
  for i in "${!names[@]}"; do
    dir="${live[i]}"
    # (an optional folder the good version ran without goes too)
    [[ -d "$copy/${names[i]}" ]] || { journal+=$'\n'"without=${names[i]}"; continue; }
    if ! { mkdir -p -- "${dir%/*}" && cp -a --reflink=auto -T -- "$copy/${names[i]}" "$dir.c4-new"; }; then
      rm -rf -- "${live[0]}.c4-new" "${live[1]}.c4-new" "${live[2]}.c4-new"
      return 4
    fi
    step "copied-${names[i]}"
  done
  put "$state/swap" "$journal" || return 4
  step journal
  finish_swap || return 4
}

begin() {
  rm -f -- "$run/running" # (never the one of an earlier start)
  take_lock
  tidy
  fingerprint "${live[@]}" >"$run/running"
}

good() {
  local fp dir
  [[ "${1:-}" =~ ^[0-9]+$ ]] || { echo "Usage: $0 good PID" >&2; exit 2; }
  # The unit's own shell only: not a test, nor one started in a terminal
  [[ "$(systemctl --user show -p MainPID --value "$unit" 2>/dev/null)" == "$1" ]] || exit 0
  take_lock
  tidy
  ! linked || exit 0
  # Installed over since the start: what runs isn't what is on the disk any more
  fp=$(cat "$run/running" 2>/dev/null)
  [[ -n "$fp" && "$(fingerprint "${live[@]}")" == "$fp" ]] || exit 0
  rm -f -- "$state/fails"
  ! known good "$fp" || exit 0
  mkdir -p "$state/good.new" || exit 1
  local i
  for i in "${!names[@]}"; do
    [[ -d "${live[i]}" ]] || continue
    cp -a --reflink=auto -T -- "${live[i]}" "$state/good.new/${names[i]}" || { rm -rf -- "$state/good.new"; exit 1; }
    step "saved-${names[i]}"
  done
  dir="$state/good.new"
  # Changed while it was copied, or a file system that rounds times: then it would never be recognised
  [[ "$(fingerprint "$dir/ii" "$dir/Caelestia" "$dir/Caelestia4")" == "$fp" ]] || { rm -rf -- "$dir"; exit 0; }
  date -Iseconds >"$dir/time"
  printf '%s\n' "$fp" >"$dir/fingerprint" # last: with it the copy is complete
  step saved
  rm -rf -- "$state/previous"
  [[ ! -e "$state/good" ]] || mv -T -- "$state/good" "$state/previous"
  step aged
  mv -T -- "$dir" "$state/good"
}

ended() {
  local fp last="" n=0 max=$max_fails job
  # Not a restart, a logout, or the system out of memory
  case "${SERVICE_RESULT:-}" in exit-code | signal | core-dump) ;; *) exit 0 ;; esac
  # Without its compositor the shell fails too, as at every logout
  timeout 2 hyprctl version >/dev/null 2>&1 || exit 0
  systemctl --user is-active --quiet graphical-session.target || exit 0
  # Somebody asked for this end (a job is at work on the unit): whatever the shell said when it was stopped
  job=$(systemctl --user show -p Job --value "$unit" 2>/dev/null)
  [[ ! "$job" =~ ^[1-9][0-9]*$ ]] || exit 0
  take_lock
  fp=$(fingerprint "${live[@]}")
  [[ ! -r "$state/fails" ]] || read -r last n <"$state/fails"
  [[ "$last" == "$fp" && "$n" =~ ^[0-9]+$ ]] || n=0
  n=$((n + 1))
  put "$state/fails" "$fp $n"
  ! returned "$fp" || max=$max_fails_back
  ((n >= max)) || exit 0

  load_texts
  # It has run well before, so its files aren't the reason
  if known good "$fp" || known previous "$fp"; then
    if qt_moved "${live[1]}" "${live[2]}"; then say_qt "$fp"
    else say "$fp" "$(tr_ "The shell doesn't start, though this version worked before. Log: %1" "$log")"; fi
    exit 0
  fi
  if jq -e '.updates.returnToLastGood == false' "${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json" >/dev/null 2>&1; then
    say "$fp" "$(tr_ "The shell doesn't start. Log: %1" "$log")"
    exit 0
  fi
  put_back good guard
  case $? in # (after 0 systemd starts the good version, which tells about it itself)
    1) say "$fp" "$(tr_ "The shell doesn't start, and there is no good version to return to. Log: %1" "$log")" ;;
    2) say "$fp" "$(tr_ "The shell doesn't start. Log: %1" "$log")" ;;
    3) say_qt "$fp" ;;
    4) say "$fp" "$(tr_ "The shell doesn't start, and the last good version couldn't be put back. Log: %1" "$log")" ;;
  esac
  exit 0
}
say_qt() {
  # shellcheck disable=SC2088 # for people to type, not a path to open
  say "$1" "$(tr_ "The shell doesn't start since the Qt update. Open a terminal and run: %1" "~/.config/quickshell/ii/scripts/caelestia4/system-update.sh")"
}

# In English: a text console can't show most of the shell's languages
restore() {
  local copy=good what="last good version" rc
  case "${1:-}" in
    "") ;;
    previous) copy=previous what="good version before the last one" ;;
    *) usage ;;
  esac
  take_lock
  tidy
  if known "$copy" "$(fingerprint "${live[@]}")"; then
    echo "The $what is already in place. Start the shell with: systemctl --user restart caelestia4-shell"
    exit 0
  fi
  put_back "$copy" hand
  rc=$?
  case $rc in
    0)
      echo "The $what is back. What was there is in $(jq -r .keptAs "$state/returned.json")"
      echo "Start the shell with: systemctl --user restart caelestia4-shell"
      ;;
    1) echo "There is no $what: a copy is made when the shell has run for 45 seconds." >&2 ;;
    2) echo "One of the shell's folders is a link: nothing was changed." >&2 ;;
    3) echo "The $what was built for another Qt version, so it can't start either. Nothing was changed. Run ./install.sh in the caelestia_4 folder." >&2 ;;
    4) echo "It couldn't be done (is the disk full?). It is finished or undone at the shell's next start." >&2 ;;
  esac
  exit $rc
}

seen() {
  take_lock
  [[ -r "$state/returned.json" ]] || exit 0
  put "$state/returned.json" "$(jq '.seen = true' "$state/returned.json")"
}

# key=value, in one line. version: whether what is installed has run well (good, previous) or not yet (new). back: what is
# installed is still what the last return by itself put there
status() {
  local fp version=new when=none at=never back=no
  fp=$(fingerprint "${live[@]}")
  if known good "$fp"; then version=good; elif known previous "$fp"; then version=previous; fi
  [[ ! -r "$state/good/time" ]] || when=$(<"$state/good/time")
  if [[ -r "$state/returned.json" ]]; then
    at=$(jq -r '.at // "never"' "$state/returned.json" 2>/dev/null) || at=never
    ! returned "$fp" || back=yes
  fi
  echo "good=$when version=$version returned=$at back=$back"
}

usage() { echo "Usage: $0 begin | good PID | ended | restore [previous] | seen | status" >&2; exit 2; }
case "${1:-}" in
  begin | good | ended | restore | seen | status) "$@" ;;
  *) usage ;;
esac
