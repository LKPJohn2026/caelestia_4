#!/usr/bin/env bash
# caelestia4: does this tree install and work on a machine that isn't its author's? (tools/vm/vm.sh smoke, docs/vm.md)
# In a virtual machine of its own (named "smoke"): a clean, up-to-date Arch Linux; ./install.sh typed on its console and
# its questions answered there, sudo asking for the password as it does everywhere; a reboot; the login screen, the
# session, the shell's panels and the lock screen, with the passwords typed as key presses from outside the VM.
#
#   smoke.sh [--name N] [--from DIR] [--quick] [--keep]
#     --from DIR   the tree to test: a checkout or a git worktree, uncommitted files included (default: this one)
#     --quick      no install: the last installed smoke VM, with only this tree's configs and login screen put in
#     --keep       keep the disk the checks ran on (removed at the next run)
#
# One line per check: "ok:", "FAIL:" or "skipped:" with the reason. Exit code 0: nothing found; 1: findings; 2: the
# test couldn't start; 3: cut short (Ctrl+C too), what was seen until then isn't a verdict. However it ends, this run's
# VM is stopped.
#
# Everything that is typed, locked, rebooted or powered off here is inside the VM: guest() is the only way in besides
# QEMU's own sockets, and it refuses to run a command anywhere that isn't this VM.
# shellcheck disable=SC2154  # vm.sh's variables: it is sourced below
set -euo pipefail

smoke_here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
smoke_args=(--name smoke)
[[ ${1:-} == --name ]] && { smoke_args=(--name "${2:?--name needs a name}"); shift 2; }
smoke_rest=("$@")
set -- "${smoke_args[@]}"
# shellcheck source=tools/vm/vm.sh
. "$smoke_here/vm.sh"
set -- "${smoke_rest[@]}"
# (a check that fails is a result, not the end of the script)
set +e

# (git status refreshes the index of the tree it looks at: the one under test isn't written to)
export GIT_OPTIONAL_LOCKS=0
ssh_login=root
user_data=$here/smoke-user-data.in
image=${vm:?}/arch.qcow2 # its own, as old as its base at most: the other VMs' is never replaced
qemu_extra=(-qmp "unix:$vm/qmp.sock,server=on,wait=off")
password=arch
base_days=7
tree=/home/$guest_user/caelestia_4
keep=no quick=no

# --- results ----------------------------------------------------------------------------------------------------------

fails=0 passes=0 skips=0 dir="" section="" started=$SECONDS what=""
sections_left=()
say() { if [[ -n $dir ]]; then printf '%s\n' "$*" | clean | tee -a "$dir/result.txt"; else printf '%s\n' "$*" | clean; fi; }
ok() { passes=$((passes + 1)); say "ok: $1"; }
# bad NAME [DETAIL]
bad() { fails=$((fails + 1)); say "FAIL: $1${2:+ ($2)}"; }
skipped() { skips=$((skips + 1)); say "skipped: $1 ($2)"; }
info() { say "   $*"; }
# check NAME DETAIL-IF-NOT COMMAND...
check() { if "${@:3}" >/dev/null 2>&1; then ok "$1"; else bad "$1" "$2"; return 1; fi; }
clock() { echo "$(((SECONDS - started) / 60)) min $(((SECONDS - started) % 60)) s"; }
# section TITLE: what follows; the ones never reached are named at the end
section() {
  section=$1
  sections_left=("${sections_left[@]:1}")
  say ""
  say ":: $1 [$(clock)]"
}

# --- the way in -------------------------------------------------------------------------------------------------------

# Every ssh of gssh's has an end: a command that leaves something running with its output open would hold it forever.
# (--foreground: Ctrl+C reaches it)
ssh_limit=180
ssh() { timeout --foreground -k 5 "$ssh_limit" ssh "$@"; }

# guest COMMAND: as root in this run's VM. Not running, or a machine that isn't the VM: nothing is run
guest() {
  running || { echo "the VM isn't running" >&2; return 97; }
  gssh "[ \"\$(uname -n)\" = c4vm ] && [ -e /etc/c4vm-smoke ] || exit 98; $1"
}
# as_user COMMAND: as the account, without logging in: no login session and no systemd manager is made for it that a
# person's machine wouldn't have
as_user() {
  local c
  printf -v c '%q' "cd; $1"
  guest "exec runuser -u $guest_user -- env -i HOME=/home/$guest_user USER=$guest_user LOGNAME=$guest_user SHELL=/bin/bash LANG=C.UTF-8 \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/bin XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus bash -c $c"
}
# in_session COMMAND: the same, with the running desktop session's display (for qs and hyprctl)
in_session() { as_user ". /opt/c4vm/guest/session-env.sh; $1"; }

screen() { python3 -I "$here/screen.py" "$@"; }
type_keys() { screen "$vm/qmp.sock" type "$1"; }
press() { screen "$vm/qmp.sock" key "$@"; }
# shot NAME [SECONDS]: the VM's screen as its graphics card has it, in the run's folder. The raw picture stays in the
# VM's folder until the end (tmp/NAME.ppm), for the comparisons
shot() { screen "$vm/qmp.sock" shot "$vm/tmp/$1.ppm" "${2:-4}" && screen png "$vm/tmp/$1.ppm" "$dir/$1.png"; }
shot_quietly() { screen "$vm/qmp.sock" shot "$vm/tmp/$1.ppm" "${2:-4}"; } # only for the comparisons
# (numbers with a decimal point: bash has none)
over() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }

# until_ok SECONDS COMMAND...
until_ok() {
  local end=$((SECONDS + $1))
  shift
  until "$@" >/dev/null 2>&1; do
    [[ $SECONDS -lt $end ]] || return 1
    sleep 1
  done
}

# --- starting and stopping --------------------------------------------------------------------------------------------

# boot DISK CPUS MEM_G: (its disk writes aren't synced: a disk is kept only after the guest powered off by itself)
boot() {
  start_vm "$1" headless "$2" "$3" unsafe
  wait_ssh 240
}
power_off() {
  stop_vm
  [[ $stop_forced == no ]]
}

finished=no
finish() {
  local rc=$?
  trap '' INT TERM HUP
  # (its disk is thrown away: nothing to be gained from a clean power-off, and who pressed Ctrl+C is waiting)
  if running; then
    monitor quit
    wait_off 10 || { kill -KILL "$(qemu_pid)" 2>/dev/null; wait_off 5; }
  fi
  if running; then echo "vm.sh smoke: QEMU doesn't end (pid $(qemu_pid))." >&2; fi
  rm -rf "${vm:?}"/snap.* "${vm:?}/tmp"
  rm -f "${vm:?}/new.qcow2" "${vm:?}/base.new.qcow2" "${vm:?}/monitor.sock" "${vm:?}/qmp.sock"
  [[ $keep == yes ]] || rm -f "${vm:?}/run.qcow2"
  if [[ -n $dir ]]; then
    say ""
    if [[ $finished == no ]]; then
      rc=3
      say "CUT SHORT during \"${section:-the start}\": no verdict. Not run: $(printf '%s; ' "${sections_left[@]}")"
    else
      rc=$((fails > 0))
    fi
    say "$passes ok, $fails FAILED, $skips skipped, in $(clock). $what"
    { grep '^FAIL:' "$dir/result.txt"; grep '^skipped:' "$dir/result.txt"; } | sed 's/^/  /'
    echo "logs and screenshots: $dir"
    [[ $keep == no || ! -f $vm/run.qcow2 ]] || echo "kept: $vm/run.qcow2"
  fi
  trap - EXIT
  exit "$rc"
}

# --- the clean machine ------------------------------------------------------------------------------------------------

# age_of FILE: how long ago the time in it was
age_of() {
  local h=$((($(date +%s) - $(<"$1")) / 3600))
  if [[ $h -ge 48 ]]; then echo "$((h / 24)) days"; else echo "$h h"; fi
}
base_fresh() { [[ -f $vm/base.qcow2 && -f $vm/base.made ]] && (($(date +%s) - $(<"$vm/base.made") < base_days * 86400)); }

# The image, booted once and updated: nothing of caelestia_4, and nothing it might need put in for it. Git is there
# because the person has cloned the repo with it. Kept for a week at most
make_base() {
  local f
  note "making the clean machine: the Arch Linux image, updated"
  for f in base.qcow2 installed.qcow2 base.made installed.made tree id_ed25519 id_ed25519.pub arch.qcow2; do rm -f "${vm:?}/$f"; done
  fetch_image
  make_vm_files "$vm/base.new.qcow2" || die "the VM's files couldn't be made."
  start_vm "$vm/base.new.qcow2" headless 4 4 unsafe
  wait_ssh 240
  gssh '[ "$(uname -n)" = c4vm ] || exit 98; cloud-init status --wait >/dev/null 2>&1; touch /etc/c4vm-smoke' || die "the machine that answers isn't this VM."
  ssh_limit=3600
  # - makepkg with every CPU (Arch's default is one job for plain make): speed only
  # - the cloud image waits at each boot for a clock from the network (over a minute here); an installed Arch doesn't
  guest 'pacman -Syu --noconfirm --needed git && printf "MAKEFLAGS=\"-j\$(nproc)\"\n" >/etc/makepkg.conf.d/c4vm.conf &&
    { systemctl disable systemd-time-wait-sync.service 2>/dev/null; true; }' >"$vm/base.log" 2>&1 ||
    { tail -n 15 "$vm/base.log" | clean >&2; die "the clean machine couldn't be updated (network?)."; }
  ssh_limit=180
  power_off || die "the clean machine didn't power off."
  mv "$vm/base.new.qcow2" "$vm/base.qcow2"
  chmod 0444 "$vm/base.qcow2"
  date +%s >"$vm/base.made"
}

# The account's sudo has to ask for the password: a rule that lets it through would hide every step that can't ask
sudo_asks() {
  local when=$1 out rules
  out=$(as_user 'sudo -k; sudo -n true && echo LET-THROUGH' 2>&1)
  if [[ $out == *"password is required"* && $out != *LET-THROUGH* ]]; then ok "sudo asks for the password ($when)"
  else bad "sudo asks for the password ($when)" "sudo -n true: ${out:-no answer}"; fi
  rules=$(guest "sudo -l -U $guest_user" 2>&1)
  if [[ $rules == *"(ALL"* && $rules != *NOPASSWD* ]]; then ok "no sudo rule without a password ($when)"
  else bad "no sudo rule without a password ($when)" "$(grep -m 1 -e NOPASSWD <<<"$rules" || tail -n 1 <<<"$rules")"; fi
}

push_files() {
  tar -C "$here" -cf - guest | guest 'rm -rf /opt/c4vm && mkdir -p /opt/c4vm && tar --no-same-owner -xf - -C /opt/c4vm' ||
    die "the test's files couldn't be copied to the VM."
}
copy_tree() {
  ship_tree "$tree"
  guest "chown -R $guest_user: $tree" || die "the tree couldn't be given to the account."
}

# --- a person at the console ------------------------------------------------------------------------------------------

# console VT: see guest/smoke/console.sh
console() { guest "bash /opt/c4vm/guest/smoke/console.sh $1"; }
console_ends() { [[ $(console "$1" 2>/dev/null | tail -n +4 | tail -n 1) =~ $2 ]]; }

console_login() { # console_login VT
  until_ok 90 console_ends "$1" 'login:$' || return 1
  type_keys "$guest_user"$'\n'
  until_ok 20 console_ends "$1" 'Password:$' || return 1
  type_keys "$password"$'\n'
  until_ok 60 console_ends "$1" '\$$'
}

# at_console VT MINUTES LOG_GLOB COMMAND: COMMAND typed at that console's prompt and watched to its end, by someone who
# reads the screen and answers when a program waits for it: the password when sudo asks, Enter (the default answer) to
# the installer's own questions ("?? ... [Y/n]"), "y" to anything else. That last one is a finding, kept in $surprises:
# who started the install and left finds it standing there. Its exit code in $console_rc (empty: it had to be given
# up); how often sudo asked in $asked
console_rc="" asked=0 surprises=()
at_console() {
  local vt=$1 minutes=$2 glob=$3 command=$4 begin=$SECONDS view rc waits hidden last text same="" seen=0 steps="" silent=0
  asked=0 console_rc="" surprises=()
  guest 'rm -f /tmp/c4vm.rc'
  type_keys "$command; echo \$? >/tmp/c4vm.rc"$'\n'
  while :; do
    sleep 2
    view=$(console "$vt")
    if [[ -z $view ]]; then
      silent=$((silent + 1))
      running || die "the VM stopped while it ran: $command"
      [[ $silent -lt 30 ]] || die "the VM doesn't answer any more."
      continue
    fi
    silent=0
    { read -r rc; read -r waits; read -r hidden; } <<<"$view"
    text=$(tail -n +4 <<<"$view")
    last=$(tail -n 1 <<<"$text")
    # The steps the installer names, from its log, as they come
    if [[ -n $glob ]]; then
      steps=$(guest "cat $glob 2>/dev/null" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep '^==> [0-9]')
      while [[ $(grep -c . <<<"$steps") -gt $seen ]]; do
        seen=$((seen + 1))
        info "[$(((SECONDS - begin) / 60)) min] $(sed -n "${seen}s/^==> //p" <<<"$steps")"
      done
    fi
    [[ $rc == running ]] || { console_rc=$rc; return 0; }
    if [[ $waits != waits ]]; then
      same=""
    elif [[ $hidden == hidden ]] && grep -q "^\[sudo\] password for $guest_user:\$" <<<"$(tail -n 4 <<<"$text")"; then
      asked=$((asked + 1))
      info "sudo asks for the password ($asked)$([[ $seen -eq 0 ]] || echo ", in step $(tail -n 1 <<<"$steps" | sed 's/^==> //')")"
      [[ $asked -le 12 ]] || { bad "$command runs to its end" "sudo asked for the password more than 12 times"; return 1; }
      type_keys "$password"$'\n'
    elif [[ $last =~ ^\?\?\ .*\[(Y/n|y/N)\]$ ]]; then
      info "answered with Enter: ${last#\?\? }"
      press ret
    elif [[ $same != "$text" ]]; then
      same=$text # (looked at again: a question stays)
    else
      surprises+=("$last")
      info "it waits for an answer, given \"y\": $last"
      [[ ${#surprises[@]} -le 20 ]] || { bad "$command runs to its end" "more than 20 questions: $last"; return 1; }
      type_keys $'y\n'
      same=""
    fi
    ((SECONDS - begin < minutes * 60)) || { bad "$command runs to its end" "not ended after $minutes min"; return 1; }
  done
}

# --- the shell's journal ----------------------------------------------------------------------------------------------

# shell_log: what the shell and what it started wrote since the last call, added to shell.log in the run's folder
cursor="" log_new=""
shell_log() {
  local out next
  out=$(guest "journalctl -b -q --no-pager -o cat --show-cursor _SYSTEMD_USER_UNIT=caelestia4-shell.service ${cursor:+--after-cursor=$(printf %q "$cursor")}" 2>/dev/null)
  next=$(sed -n 's/^-- cursor: //p' <<<"$out" | tail -n 1)
  [[ -z $next ]] || cursor=$next
  log_new=$(grep -v '^-- cursor: ' <<<"$out" | sed 's/\x1b\[[0-9;]*m//g')
  [[ -z $log_new ]] || printf '%s\n' "$log_new" >>"$dir/shell.log"
}
# strange LINES...: of a log, the warnings, errors and failed scripts that smoke-allow.txt doesn't explain
strange() {
  grep -E '^ *(WARN|ERR|ERROR|CRITICAL|FATAL)\b|\b(Type|Reference|Syntax|Range)Error\b|^Traceback|: (line [0-9]+: .*|command not found|No such file or directory)$' <<<"$1" |
    grep -vEf <(grep -v -e '^#' -e '^$' "$here/smoke-allow.txt")
}

# --- the shell's parts ------------------------------------------------------------------------------------------------

problems=()
# verdict NAME: one line for a part that was opened, looked at and closed, with everything that was wrong about it
verdict() {
  local found first
  shell_log
  found=$(strange "$log_new")
  if [[ -n $found ]]; then
    first=$(head -n 1 <<<"$found" | sed 's/^ *//')
    problems+=("$(wc -l <<<"$found") line(s) in the shell's log: ${first:0:220}")
  fi
  if [[ ${#problems[@]} -eq 0 ]]; then ok "$1"
  else bad "$1" "$(printf '%s; ' "${problems[@]}" | sed 's/; $//')"; fi
  problems=()
}

# look FILE REGION DETAIL: waits for REGION to look different from the last picture of the closed state, keeps the
# picture and judges it: changed for the most part, with text and icons on at least DETAIL percent of it, and no white
# box on the dark theme (a control that nothing gave its colours: the text on it can't be read)
look() {
  local file=$1 region=$2 least=$3 drawn detail white
  screen "$vm/qmp.sock" await "$vm/tmp/$file.ppm" "$vm/tmp/closed.ppm" "$region" 40 10
  screen png "$vm/tmp/$file.ppm" "$dir/$file.png"
  drawn=$(screen changed "$vm/tmp/closed.ppm" "$vm/tmp/$file.ppm" "$region")
  detail=$(screen detail "$vm/tmp/$file.ppm" "$region")
  white=$(screen white "$vm/tmp/$file.ppm" "$region")
  over 40 "${drawn:-0}" && problems+=("it isn't on the screen: only ${drawn:-?}% of its place changed")
  over "$least" "${detail:-0}" && problems+=("it comes up empty: something is drawn on ${detail:-?}% of it, expected $least% or more")
  over "${white:-100}" 5 && problems+=("a plain white box on the dark theme, ${white:-?}% of it: what is written there can't be read")
}
# gone REGION: the screen is as it was before the part was opened, and that is the closed state from now on
gone() {
  local rest
  shot_quietly after 5
  rest=$(screen changed "$vm/tmp/closed.ppm" "$vm/tmp/after.ppm" "$1")
  over "${rest:-100}" 15 && problems+=("something of it stays on the screen: $rest% differs after it closed")
  mv "$vm/tmp/after.ppm" "$vm/tmp/closed.ppm"
}

# part LABEL REGION DETAIL OPEN IS-OPEN CLOSE: one part of the shell, opened and closed as its keybind does, by IPC.
# IS-OPEN is the shell's own word for it ("": it has none), which says nothing about what it draws: hence the picture.
# The three commands run in the session
part() {
  # (not "name": that is the VM's, which guest() goes by)
  local label=$1 region=$2 least=$3 open=$4 is_open=$5 close=$6
  in_session "$open" >/dev/null 2>&1 || problems+=("its command fails: $open")
  [[ -z $is_open ]] || until_ok 8 in_session "$is_open" || problems+=("the shell says it isn't open")
  look "${label//[ \/]/-}" "$region" "$least"
  in_session "$close" >/dev/null 2>&1 || problems+=("its command fails: $close")
  [[ -z $is_open ]] || until_ok 8 in_session "! { $is_open; }" || problems+=("the shell says it is still open")
  gone "$region"
  verdict "$label"
}
drawer() { part "$1" "$2" "$3" "$ipc drawers toggle $1" "[ \"\$($ipc drawers isOpen $1)\" = 1 ]" "$ipc drawers toggle $1"; }
layer() { part "$1" "$2" "$3" "$ipc $4" "hyprctl layers | grep -q 'namespace: $5,'" "$ipc $6"; }

# --- the parts of the test --------------------------------------------------------------------------------------------

ipc="qs -c ii ipc call"
session_id() { guest "loginctl list-sessions --no-legend | awk '\$3 == \"$guest_user\" && \$4 == \"seat0\" { print \$1 }'"; }
shell_answers() { in_session 'systemctl --user is-active -q caelestia4-shell.service && qs -c ii ipc show | grep -c "target nexus" | grep -qx 1'; }
shell_unit() { as_user "systemctl --user show caelestia4-shell.service -p MainPID -p NRestarts --value | tr '\n' ' '"; }
refusals() { guest "journalctl -b -q --no-pager -o cat | grep -c 'authentication failure.*user=$guest_user'"; }
more_refusals() { [[ $(refusals) -gt $1 ]]; }

part_install() {
  local log="/home/$guest_user/.local/state/caelestia4/install-*.log" line
  section "install"
  qemu-img create -q -f qcow2 -F qcow2 -b "$vm/base.qcow2" "$vm/new.qcow2" || die "the VM's disk couldn't be made."
  boot "$vm/new.qcow2" "$cpus" 12
  push_files
  sudo_asks "before the install"
  copy_tree
  if ! console_login 1; then
    shot install-console 0
    bad "the account logs in on the console" "see install-console.png"
    return 1
  fi
  type_keys $'cd caelestia_4\n'
  at_console 1 120 "$log" ./install.sh
  shot install-console 0
  guest "cat $log" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' >"$dir/install.log"
  [[ -n $console_rc ]] || return 1
  check "./install.sh ends well" "exit code $console_rc; it ends with: $(tail -n 3 "$dir/install.log" | tr '\n' ' ')" test "$console_rc" = 0 || return 1
  # ("some steps need sudo; asking for it once": who believed that has left by the second time, and sudo gives up
  # after 5 minutes)
  if [[ $asked -eq 1 ]]; then ok "the installer asks for the password once, as it says"
  else bad "the installer asks for the password once, as it says" "$asked times"; fi
  if [[ ${#surprises[@]} -eq 0 ]]; then ok "the installer asks nothing but its own questions"
  else bad "the installer asks nothing but its own questions" "${#surprises[@]} more it stood waiting at; the first: ${surprises[0]}"; fi
  while IFS= read -r line; do
    case $line in
      # The cloud image's own network service; a virtual machine has no Bluetooth
      "systemd-networkd manages the network here"* | "couldn't start Bluetooth (no adapter?)"*) info "a warning of the installer's, expected in this VM: ${line:0:100}" ;;
      *) bad "the installer ends without a warning" "$line" ;;
    esac
  done < <(sed -n '/^:: warnings:/,/^:: next:/p' "$dir/install.log" | grep '^   - ' | sed 's/^   - //')
  sudo_asks "after the install"
  check "greetd with this repo's greeter is the login screen" "greetd.service isn't enabled, or its config is another one" \
    guest 'systemctl is-enabled -q greetd.service && grep -q /etc/greetd/hyprland.lua /etc/greetd/config.toml'
  # "reboot: greetd starts", says the installer. (Powered off and started again: the disk in between is what --quick uses)
  power_off || { bad "the machine powers off after the install" "it had to be forced"; return 1; }
  mv -f "$vm/new.qcow2" "$vm/installed.qcow2"
  chmod 0444 "$vm/installed.qcow2"
  date +%s >"$vm/installed.made"
  echo "$tree_name" >"$vm/tree"
}

# The installed disk, with a layer over it that is thrown away at the end
start_session() {
  qemu-img create -q -f qcow2 -F qcow2 -b "$vm/installed.qcow2" "$vm/run.qcow2" || die "the VM's disk couldn't be made."
  boot "$vm/run.qcow2" "$((cpus < 8 ? cpus : 8))" 8
  push_files
}

# --quick: this tree's configs and login screen into the last installed VM, on a console beside the login screen, by the
# two commands docs/install.md has for it. Packages, fonts and what install.sh does besides stay from that install
part_sync() {
  section "sync"
  start_session
  copy_tree
  until_ok 120 guest 'pgrep -u greeter -x regreet' # (or the console would be taken from under the typing)
  press ctrl-alt-f2
  if ! console_login 2; then
    shot sync-console 0
    bad "the account logs in on the console" "see sync-console.png"
    return 1
  fi
  type_keys $'cd caelestia_4\n'
  at_console 2 20 "" './tools/install-main.sh >/tmp/sync.log 2>&1 && ./tools/greetd-setup.sh'
  shot sync-console 0
  guest 'cat /tmp/sync.log' >"$dir/sync.log" 2>/dev/null
  [[ -n $console_rc ]] || return 1
  check "tools/install-main.sh and tools/greetd-setup.sh end well" "exit code $console_rc; see sync.log and sync-console.png" test "$console_rc" = 0 || return 1
  skipped "install" "--quick: packages, services and fonts are those of the last clean install"
  power_off || { bad "the machine powers off" "it had to be forced"; return 1; }
  # (started again from the same layer)
  start_session() { boot "$vm/run.qcow2" "$((cpus < 8 ? cpus : 8))" 8 && push_files; }
}

# uwsm_picked SHOT: whether that picture of the login screen has "Hyprland (uwsm-managed)" in its session field: ReGreet
# doesn't say it anywhere else. The other entry is only "Hyprland", so there is nothing where the longer name goes on
uwsm_picked() { over "$(screen detail "$vm/tmp/$1.ppm" 0.5,0.515,0.58,0.55)" 20; }
# pick_session uwsm|plain: from the login screen as it comes up, with the keyboard on its Login button, and back there
pick_session() {
  local key
  press shift-tab shift-tab
  for key in "" down up up; do
    [[ -z $key ]] || press "$key"
    shot login-session 3
    if uwsm_picked login-session; then [[ $1 == uwsm ]]; else [[ $1 == plain ]]; fi && { press tab tab; return 0; }
  done
  return 1
}

part_login() {
  local before from id
  section "login"
  until_ok 120 guest 'pgrep -u greeter -x regreet' || { shot login-screen 0; bad "the login screen comes up" "no ReGreet after 120 s; see login-screen.png"; return 1; }
  sleep 2
  shot login-screen 10
  over "$(screen detail "$vm/tmp/login-screen.ppm" 0.3,0.3,0.7,0.7)" 2 && ok "the login screen comes up" || bad "the login screen comes up" "nothing is drawn on it; see login-screen.png"
  if uwsm_picked login-screen; then info "the login screen has \"Hyprland (uwsm-managed)\" picked, this time (ReGreet's list has no fixed order)"
  else info "the login screen has the other \"Hyprland\" picked, this time (ReGreet's list has no fixed order)"; fi
  # ("log in with Hyprland (uwsm-managed)", says the installer)
  pick_session uwsm || { bad "Hyprland (uwsm-managed) can be picked" "see login-session.png"; return 1; }
  press ret
  sleep 3
  before=$(refusals)
  type_keys $'wrong\n'
  until_ok 20 more_refusals "$before" || problems+=("PAM didn't refuse it")
  sleep 3
  shot login-refused 5
  [[ -z $(session_id) ]] || problems+=("a session started")
  guest 'pgrep -u greeter -x regreet' >/dev/null || problems+=("the login screen is gone")
  if [[ ${#problems[@]} -eq 0 ]]; then ok "the login screen refuses a wrong password"
  else bad "the login screen refuses a wrong password" "${problems[*]}"; fi
  problems=()
  press ret
  sleep 3
  from=$SECONDS
  type_keys "$password"$'\n'
  if ! until_ok 60 eval '[[ -n $(session_id) ]]'; then
    shot login-stuck 0
    bad "the right password starts the session" "no session after 60 s; see login-stuck.png"
    return 1
  fi
  id=$(session_id)
  check "the right password starts the session" "it isn't a graphical one of greetd's: $(guest "loginctl show-session $id -p Type -p Service -p State | tr '\n' ' '")" \
    guest "loginctl show-session $id -p Type -p Service -p State | sort | tr '\n' ' ' | grep -x 'Service=greetd State=active Type=wayland '"
  if ! until_ok 120 shell_answers; then
    shot desktop 5
    shell_log
    bad "the shell answers" "not after 120 s; see desktop.png and shell.log: $(strange "$log_new" | tail -n 1)"
    return 1
  fi
  ok "the shell answers ($((SECONDS - from)) s after the password)"
  # Nothing to touch the keyboard for minutes would lock the session in the middle of the checks: "Keep awake"
  in_session "$ipc idleInhibitor enable; [ \"\$($ipc idleInhibitor isEnabled)\" = true ]" || bad "Keep awake turns on" "idleInhibitor"
  sleep 15
  # (moved out of the way of the pictures)
  shot desktop 10
  shell_was=$(shell_unit)
  over "$(screen detail "$vm/tmp/desktop.ppm" 0,0,0.03,1)" 10 && ok "the desktop has its bar and its background" || bad "the desktop has its bar and its background" "see desktop.png"
  [[ ${shell_was#* } == "0 " ]] && ok "the shell started once" || bad "the shell started once" "NRestarts=${shell_was#* }"
  verdict "nothing strange in the shell's log after the first login"
  units=$(guest 'systemctl --failed --plain --no-legend' | cut -d ' ' -f 1 | tr '\n' ' ')$(as_user 'systemctl --user --failed --plain --no-legend' | cut -d ' ' -f 1 | tr '\n' ' ')
  [[ -z $units ]] && ok "no service has failed" || bad "no service has failed" "$units"
  # (Hyprland's error bar comes from this; an empty line when there is none)
  units=$(in_session 'hyprctl configerrors' | tr -s ' \n' ' ')
  [[ -z ${units// /} || $units == *"no errors"* ]] && ok "Hyprland takes its config without an error" || bad "Hyprland takes its config without an error" "$units"
  # gnome-keyring opened with the login password: otherwise a dialog asks for it at the first app that keeps a key
  check "the login opened the keyring" "the login keyring is locked or missing" \
    as_user 'busctl --user get-property org.freedesktop.secrets /org/freedesktop/secrets/collection/login org.freedesktop.Secret.Collection Locked | grep -x "b false"'
}

part_panels() {
  local tab d
  section "panels"
  if [[ $(in_session "$ipc drawers list" 2>/dev/null | grep -cxE 'launcher|dashboard|sidebar|utilities|session|assistant|osd') != 7 ]]; then
    bad "the shell has all its drawers" "it lists: $(in_session "$ipc drawers list" 2>/dev/null | tr '\n' ' ')"
  fi
  shot_quietly closed 5
  # Where each one comes up, and about half of what is drawn on it when it is well
  drawer launcher 0.33,0.48,0.69,1 12
  drawer dashboard 0.27,0,0.75,0.52 12
  drawer sidebar 0.76,0,1,1 12
  drawer utilities 0.77,0.25,1,1 14
  drawer session 0.93,0.1,1,0.9 10
  drawer assistant 0.03,0,0.28,1 5
  drawer osd 0.97,0.34,1,0.66 12
  # The dashboard's other tabs
  in_session "$ipc drawers toggle dashboard" >/dev/null 2>&1
  sleep 2
  cp "$vm/tmp/closed.ppm" "$vm/tmp/closed.keep"
  for tab in media performance weather todo timer; do
    shot_quietly closed 4
    in_session "hyprctl dispatch 'hl.dsp.global(\"caelestia:dashNext\")'" >/dev/null 2>&1 || problems+=("its command fails")
    screen "$vm/qmp.sock" await "$vm/tmp/tab.ppm" "$vm/tmp/closed.ppm" 0.27,0.06,0.75,0.5 5 8
    screen png "$vm/tmp/tab.ppm" "$dir/dashboard-$tab.png"
    d=$(screen changed "$vm/tmp/closed.ppm" "$vm/tmp/tab.ppm" 0.27,0.06,0.75,0.5)
    over 5 "$d" && problems+=("the tab doesn't change: $d% differs")
    d=$(screen detail "$vm/tmp/tab.ppm" 0.27,0.06,0.75,0.5)
    over 2 "$d" && problems+=("it comes up empty: something is drawn on $d% of it")
    verdict "dashboard tab $tab"
  done
  in_session "$ipc drawers toggle dashboard" >/dev/null 2>&1
  mv "$vm/tmp/closed.keep" "$vm/tmp/closed.ppm"
  until_ok 8 in_session "[ \"\$($ipc drawers isOpen dashboard)\" = 0 ]"
  shot_quietly closed 5
  layer search 0.03,0.25,1,0.75 8 "search open" caelestia-overview "search close"
  layer cheatsheet 0.15,0.1,0.87,0.9 12 "cheatsheet open" caelestia-cheatsheet "cheatsheet close"
  layer osk 0.26,0.65,0.76,1 10 "osk open" caelestia-osk "osk close"
  part mediaControls 0.27,0,0.75,0.52 12 "$ipc mediaControls open" "[ \"\$($ipc drawers isOpen dashboard)\" = 1 ]" "$ipc mediaControls close"
  layer overlay 0,0,1,1 4 "overlay toggle" quickshell:overlay "overlay toggle"
  layer wallpaperSelector 0.15,0.1,0.86,0.9 5 "wallpaperSelector toggle" caelestia-wallpaper-selector "wallpaperSelector toggle"
  part "clipboard history" 0.33,0.85,0.69,1 3 "echo 'copied by the smoke test' | wl-copy >/dev/null 2>&1; sleep 2; hyprctl dispatch 'hl.dsp.global(\"quickshell:overviewClipboardToggle\")'" \
    "[ \"\$($ipc drawers isOpen launcher)\" = 1 ]" "$ipc drawers toggle launcher"
  part notification 0.76,0,1,0.12 5 "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify smoke 0 '' 'Smoke test' 'A notification' '[]' '{}' 20000" \
    "" "$ipc notifs clear"
  part toast 0.8,0.88,1,1 5 "$ipc toaster info 'Smoke test' 'A toast' info" "" "sleep 6"
  # The bar goes when it is told to and comes back
  in_session "$ipc bar close" >/dev/null 2>&1 || problems+=("bar close fails")
  screen "$vm/qmp.sock" await "$vm/tmp/bar-hidden.ppm" "$vm/tmp/closed.ppm" 0,0,0.03,1 40 8
  screen png "$vm/tmp/bar-hidden.ppm" "$dir/bar-hidden.png"
  over 10 "$(screen detail "$vm/tmp/bar-hidden.ppm" 0,0,0.03,1)" || problems+=("it is still drawn after bar close")
  in_session "$ipc bar open" >/dev/null 2>&1 || problems+=("bar open fails")
  sleep 1
  gone 0,0,0.03,1
  verdict bar
}

# nexus_pages: "route<TAB>title" of every page and sub-page of the tree under test, from its registry
nexus_pages() {
  python3 -I - "$repo/dots/.config/quickshell/ii/modules/caelestia/nexus/PageRegistry.qml" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
starts = [m for m in re.finditer(r'\bid: "(\w+)"', text)]
for i, m in enumerate(starts):
    page = text[m.start():starts[i + 1].start() if i + 1 < len(starts) else len(text)]
    label = re.search(r'\blabel: Tr\.tr\("([^"]+)"\)', page)
    subs = re.search(r"subPages: \[([^\]]*)\]", page)
    for sub in [""] + (re.findall(r'"([^"]+)"', subs[1]) if subs else []):
        print(m[1] + ("/" + sub if sub else ""), label[1] if label else "?", sep="\t")
PY
}
# nexus_window: its title, a tab, and where its page (right of the list, below the title) is on the screen, as a region
nexus_window() {
  in_session 'hyprctl -j clients; echo ---; hyprctl -j monitors' 2>/dev/null | python3 -I -c '
import json, sys
clients, monitors = (json.loads(t) for t in sys.stdin.read().split("---"))
for c in clients:
    if c["title"].startswith("Nexus"):
        m = next(m for m in monitors if m["id"] == c["monitor"])
        w, h = m["width"] / m["scale"], m["height"] / m["scale"]
        x, y = c["at"][0] - m["x"], c["at"][1] - m["y"]
        print(c["title"], ",".join(f"{v:.3f}" for v in ((x + .38 * c["size"][0]) / w, (y + .03 * c["size"][1]) / h,
              (x + .97 * c["size"][0]) / w, (y + .97 * c["size"][1]) / h)), sep="\t")
        break' 2>/dev/null
}
nexus_open() { [[ -n $(nexus_window) ]]; }
nexus_closed() { [[ -z $(nexus_window) ]]; }
nexus_close() { in_session 'a=$(hyprctl clients | grep -B1000 "title: Nexus" | grep "^Window" | tail -n 1 | cut -d " " -f 2); hyprctl dispatch "hl.dsp.window.close({ window = \"address:0x$a\" })"' >/dev/null 2>&1; }

part_nexus() {
  local pages route title window region d
  section "Nexus"
  # By its key, as the installer says ("settings: Super+I"), with the first-run welcome over it
  shot_quietly closed 5
  press meta_l-i
  if ! until_ok 20 nexus_open; then
    problems+=("no window")
    verdict "Nexus opens with Super+I"
    in_session "$ipc nexus open" >/dev/null 2>&1
    until_ok 20 nexus_open || { bad "Nexus opens by IPC" "no window; its pages can't be looked at"; return 1; }
  else
    look nexus 0.3,0.2,0.8,0.8 5
    verdict "Nexus opens with Super+I"
  fi
  # The welcome is a card over the pages: skipped, as its button does
  press esc
  pages=$(nexus_pages)
  [[ $(grep -c . <<<"$pages") -ge 20 ]] || bad "Nexus's list of pages can be read" "PageRegistry.qml has changed: only $(grep -c . <<<"$pages") found"
  cp "$vm/tmp/closed.ppm" "$vm/tmp/closed.keep"
  # (from a page that isn't the first of the list, so that the first one is a change too)
  in_session "$ipc nexus openAt about" >/dev/null 2>&1
  sleep 2
  while IFS=$'\t' read -r -u 3 route title; do # (3: ssh reads the standard input)
    case $route in
      appearance/category | network/detail | bluetooth/device | apps/info)
        skipped "Nexus $route" "it shows the folder, network, device or app that was clicked, and nothing was"
        continue
        ;;
    esac
    shot_quietly closed 2
    in_session "$ipc nexus openAt '$route'" >/dev/null 2>&1 || problems+=("its command fails")
    window=$(nexus_window)
    region=${window#*$'\t'}
    if [[ -z $window ]]; then
      problems+=("no window")
    else
      screen "$vm/qmp.sock" await "$vm/tmp/page.ppm" "$vm/tmp/closed.ppm" "$region" 2 8
      screen png "$vm/tmp/page.ppm" "$dir/nexus-${route//\//-}.png"
      window=$(nexus_window)
      [[ ${window%%$'\t'*} == "Nexus — $title" ]] || problems+=("the window is on \"${window%%$'\t'*}\", not on \"$title\"")
      d=$(screen changed "$vm/tmp/closed.ppm" "$vm/tmp/page.ppm" "$region")
      over 2 "$d" && problems+=("the page doesn't change: $d% differs from the one before")
      d=$(screen detail "$vm/tmp/page.ppm" "$region")
      # (a title alone is about 1%, the emptiest page that is well 2.3%)
      over 1.6 "$d" && problems+=("it comes up empty: something is drawn on $d% of it")
      d=$(screen white "$vm/tmp/page.ppm" "$region")
      over "$d" 5 && problems+=("a plain white box on the dark theme, $d% of it")
    fi
    verdict "Nexus $route"
  done 3<<<"$pages"
  nexus_close
  until_ok 10 nexus_closed || problems+=("its window doesn't close")
  mv "$vm/tmp/closed.keep" "$vm/tmp/closed.ppm"
  gone 0,0,1,1
  verdict "Nexus closes"
}

part_session() {
  local wall=/home/$guest_user/Pictures/Wallpapers/smoke.png d
  section "wallpaper and windows"
  # Another wallpaper, as large as the screen or larger (for a smaller one the shell asks a question), then the colours made from it
  python3 -I "$here/screen.py" picture "$vm/tmp/smoke.png" || die "the test's wallpaper couldn't be made."
  guest "cat >/tmp/smoke.png && install -D -o $guest_user -g $guest_user -m 644 /tmp/smoke.png $wall && chown $guest_user: /home/$guest_user/Pictures /home/$guest_user/Pictures/Wallpapers" <"$vm/tmp/smoke.png"
  shot_quietly closed 5
  in_session "$ipc wallpaper set $wall" >/dev/null 2>&1 || problems+=("wallpaper set fails")
  until_ok 20 in_session "[ \"\$($ipc wallpaper get)\" = $wall ]" || problems+=("the shell doesn't say it is the wallpaper")
  screen "$vm/qmp.sock" await "$vm/tmp/wallpaper.ppm" "$vm/tmp/closed.ppm" 0.1,0.1,0.9,0.9 60 20
  screen png "$vm/tmp/wallpaper.ppm" "$dir/wallpaper.png"
  d=$(screen changed "$vm/tmp/closed.ppm" "$vm/tmp/wallpaper.ppm" 0.1,0.1,0.9,0.9)
  over 60 "$d" && problems+=("the background doesn't change: $d% differs")
  verdict "a new wallpaper"
  until_ok 60 as_user 'grep -q colours .local/state/caelestia/scheme.json && test -s .local/state/quickshell/user/generated/colors.json && test -s .config/qtengine/config.json' ||
    problems+=("no colours from it after 60 s")
  sleep 5
  shot colours 8
  over 20 "$(screen changed "$vm/tmp/closed.ppm" "$vm/tmp/colours.ppm" 0,0,0.03,1)" && problems+=("the bar keeps its old colours")
  verdict "colours made from the wallpaper"
  shot_quietly closed 3
  # A terminal by its key (Super+Return); then the switcher over two windows
  press meta_l-ret
  until_ok 20 in_session 'hyprctl clients | grep -c "^Window" | grep -qx 1' || problems+=("no window")
  look terminal 0.1,0.1,0.9,0.9 0
  verdict "a terminal opens with Super+Return"
  press meta_l-ret
  until_ok 20 in_session 'hyprctl clients | grep -c "^Window" | grep -qx 2' || problems+=("no second window")
  sleep 2
  shot_quietly closed 5
  part "window switcher" 0.35,0.35,0.65,0.65 3 "$ipc windowSwitcher next" "" "$ipc windowSwitcher cancel"
  close_windows
}
close_windows() {
  in_session 'for a in $(hyprctl clients | sed -n "s/^Window \([0-9a-f]*\) .*/\1/p"); do hyprctl dispatch "hl.dsp.window.close({ window = \"address:0x$a\" })"; done' >/dev/null 2>&1
  until_ok 10 in_session '! hyprctl clients | grep -q "^Window"'
}

# lock_with LABEL FILE: locks, tries a wrong password and the right one. "Locked" is the compositor's own word, and that the
# keys no longer reach the window that had them
locked() { in_session 'hyprctl -j locked | grep -q true'; }
unlocked() { in_session 'hyprctl -j locked | grep -q false'; }
lock_with() {
  local label=$1 file=lock-$2 before was typed=/home/$guest_user/c4vm-typed
  was=$(shell_unit)
  shot_quietly closed 5
  in_session "$ipc lock activate" >/dev/null 2>&1 || problems+=("its command fails")
  until_ok 15 locked || problems+=("Hyprland says the session isn't locked")
  sleep 2
  screen "$vm/qmp.sock" await "$vm/tmp/$file.ppm" "$vm/tmp/closed.ppm" 0.1,0,0.9,1 60 10
  screen png "$vm/tmp/$file.ppm" "$dir/$file.png"
  over 60 "$(screen changed "$vm/tmp/closed.ppm" "$vm/tmp/$file.ppm" 0.1,0,0.9,1)" && problems+=("the desktop is still on the screen")
  if ! locked; then
    verdict "$label: it locks"
    skipped "$label: passwords" "it never locked"
    return 1
  fi
  verdict "$label: it locks"
  before=$(refusals)
  type_keys $'wrong\n'
  until_ok 20 more_refusals "$before" || problems+=("PAM didn't refuse it")
  # (PAM waits 2 s before it answers, then hyprlock says so for 2 s)
  sleep 2.7
  shot "$file-refused" 0
  sleep 1
  locked || problems+=("the session is unlocked")
  [[ $(as_user "cat $typed") == before ]] || problems+=("what was typed reached the window under the lock")
  verdict "$label: a wrong password is refused"
  type_keys "$password"$'\n'
  if until_ok 20 unlocked; then
    gone 0,0,1,1
  else
    shot "$file-stuck" 0
    problems+=("the session is still locked after 20 s; see $file-stuck.png")
  fi
  [[ $(as_user "cat $typed") == before ]] || problems+=("a password that was typed reached the window under the lock")
  verdict "$label: the right password unlocks"
  if [[ $(shell_unit) == "$was" ]]; then ok "$label: the shell is still the same process"
  else bad "$label: the shell is still the same process" "PID and restarts were $was, now $(shell_unit)"; fi
  unlocked
}

part_lock() {
  section "lock screen"
  # A window that writes down what is typed into it: it has the keyboard when the lock comes
  in_session 'rm -f ~/c4vm-typed; hyprctl dispatch "hl.dsp.exec_cmd(\"kitty sh -c \\\"cat >~/c4vm-typed\\\"\")"' >/dev/null 2>&1
  until_ok 20 in_session 'hyprctl clients | grep -c "^Window" | grep -qx 1'
  sleep 2
  type_keys $'before\n'
  until_ok 5 as_user 'grep -qx before ~/c4vm-typed' || { bad "keys reach a window before the lock" "nothing was typed into it, so the lock can't be told from this"; return 1; }
  if ! lock_with "hyprlock" hyprlock; then
    # (USR1 is hyprlock's own way out: the rest can still be looked at)
    as_user 'pkill -USR1 -x hyprlock'
    until_ok 10 unlocked || { skipped "the shell's own lock" "the session stays locked"; return 1; }
  fi
  # Nexus > Power & idle > Lock screen > Use hyprlock, off: the lock that the shell draws itself
  as_user 'python3 -I - <<P
import json, os
path = os.path.expanduser("~/.config/illogical-impulse/config.json")
config = json.load(open(path))
config.setdefault("lock", {})["useHyprlock"] = False
open(path, "w").write(json.dumps(config, indent=2))
P' || bad "the lock can be changed" "config.json"
  sleep 3
  lock_with "the shell's own lock" shell
  close_windows
}

part_after() {
  local now dumps
  section "after all of it"
  sleep 5
  now=$(shell_unit)
  [[ $now == "$shell_was" ]] && ok "the shell never restarted" || bad "the shell never restarted" "PID and restarts were $shell_was, now $now"
  verdict "nothing strange in the shell's log since the last check"
  dumps=$(guest 'coredumpctl list --no-legend --no-pager 2>/dev/null' | awk '{ print $(NF - 1) }' | sort | uniq -c | tr '\n' ' ')
  [[ -z $dumps ]] && ok "nothing crashed" || bad "nothing crashed" "$dumps"
  sudo_asks "at the end"
}

# The login screen lists the "Hyprland" of Hyprland's own package as well, and until somebody has logged in once it may
# be the one that is picked. The shell doesn't run in it; then at least something has to say so
part_other_session() {
  section "the other session"
  as_user 'uwsm stop' >/dev/null 2>&1
  if ! until_ok 60 guest 'pgrep -u greeter -x regreet'; then
    shot after-logout 0
    bad "logging out leads back to the login screen" "no ReGreet after 60 s; see after-logout.png"
    return 1
  fi
  ok "logging out leads back to the login screen"
  if guest 'test -e /usr/share/wayland-sessions/hyprland.desktop'; then
    bad "the login screen has no session without the shell" "it lists the plain \"Hyprland\" too"
  else
    ok "the login screen has no session without the shell"
    # Who keeps that entry (or starts it from a console) still has to be told: back for the rest of this part
    guest "install -m644 /home/$guest_user/caelestia_4/dots-extra/uwsm/hyprland.desktop /usr/share/wayland-sessions/hyprland.desktop && systemctl restart greetd"
    sleep 5
    until_ok 60 guest 'pgrep -u greeter -x regreet' || { bad "the login screen comes back" "no ReGreet after 60 s"; return 1; }
  fi
  sleep 3
  shot after-logout 10
  # (the windows that a login opens again would hide that nothing else is there)
  as_user 'rm -f .local/state/caelestia4/hypr-session.lua'
  pick_session plain || { bad "the plain Hyprland can be picked" "see login-session.png"; return 1; }
  press ret
  sleep 3
  type_keys "$password"$'\n'
  until_ok 60 eval '[[ -n $(session_id) ]]' || { shot plain-session 0; bad "the plain Hyprland starts" "no session; see plain-session.png"; return 1; }
  sleep 20
  shot plain-session 10
  # (a mouse pointer alone is about 0.05%)
  over "$(screen detail "$vm/tmp/plain-session.ppm")" 0.3 && ok "the session called \"Hyprland\" has the shell, or says what is missing" ||
    bad "the session called \"Hyprland\" has the shell, or says what is missing" "an empty screen, see plain-session.png"
  # Hidden by who has just used it: ReGreet remembers that session, and with nothing picked a login has no desktop.
  # (a sudo that knows the password: nobody sits at a console here)
  guest "install -d /tmp/bin && printf '#!/bin/sh\necho $password | exec /usr/bin/sudo -S -p \"\" \"\$@\"\n' >/tmp/bin/sudo && chmod 755 /tmp/bin /tmp/bin/sudo"
  check "tools/plain-session.sh hides it" "see journal.txt" as_user 'PATH=/tmp/bin:$PATH caelestia_4/tools/plain-session.sh hide && [ ! -e /usr/share/wayland-sessions/hyprland.desktop ]'
  guest 'systemctl restart greetd'
  sleep 5
  until_ok 60 guest 'pgrep -u greeter -x regreet'
  sleep 3
  shot after-hiding 10
  uwsm_picked after-hiding && ok "the login screen then has \"Hyprland (uwsm-managed)\" picked" || bad "the login screen then has \"Hyprland (uwsm-managed)\" picked" "see after-hiding.png"
}

# What was seen, for whoever looks into a finding
collect() {
  guest 'journalctl -b -q --no-pager' >"$dir/journal.txt" 2>/dev/null
  guest 'cat /var/log/regreet/log' >"$dir/regreet.log" 2>/dev/null
  cp "$vm/console.log" "$dir/console.log" 2>/dev/null
}

# --- the run ----------------------------------------------------------------------------------------------------------

cmd_smoke() {
  local from=$repo
  die_rc=2
  while [[ $# -gt 0 ]]; do
    case $1 in
      --from) [[ $# -ge 2 ]] || die "smoke: --from needs a folder"; from=$2; shift ;;
      --quick) quick=yes ;;
      --keep) keep=yes ;;
      *) die "smoke: unknown option $1" ;;
    esac
    shift
  done
  [[ -d $from ]] || die "smoke: no folder $from"
  repo=$(git -C "$from" rev-parse --show-toplevel 2>/dev/null) || die "smoke: $from isn't a git checkout."
  [[ -f $repo/install.sh && -f $repo/tools/install-main.sh ]] || die "smoke: $repo isn't a caelestia_4 tree."
  tree_name="$(git -C "$repo" rev-parse --short HEAD)$([[ -z $(git -C "$repo" status --porcelain) ]] || echo ' with uncommitted changes') from $repo"
  [[ ! -d $vm || -f $vm/smoke ]] || die "'$name' is a VM of vm.sh's, not a smoke test's: another --name."
  (doctor no) || exit 2
  mkdir -p "$vm" && chmod 0700 "$vm" || die "$vm can't be made."
  lock
  : >"$vm/smoke"
  # (this script holds the lock, so nobody watches a VM that is running: its run was killed)
  if running; then
    note "stopping the VM of an earlier run that was killed"
    monitor quit
    wait_off 10 || die "the VM of an earlier run doesn't end (pid $(qemu_pid))."
  fi
  trap finish EXIT
  trap 'exit 3' INT TERM HUP
  mkdir -p "$vm/tmp"
  rm -f "${vm:?}/run.qcow2"
  cpus=$(($(nproc) / 2))
  ((cpus > 16)) && cpus=16
  ((cpus < 2)) && cpus=2
  if [[ $quick == yes ]]; then
    [[ -f $vm/installed.qcow2 && -f $vm/base.qcow2 ]] || die "smoke --quick: no installed smoke VM yet; run it once without --quick."
  else
    base_fresh || make_base
  fi
  die_rc=3
  dir=$vm/smoke-runs/$(date -u +%Y%m%d-%H%M%S)
  mkdir -p "$dir"
  # (about 100 MB each, screenshots mostly: the last ten are kept)
  find "$vm/smoke-runs" -mindepth 1 -maxdepth 1 -type d -name '20*' | sort | head -n -10 | xargs -r -d '\n' rm -r --
  if [[ $quick == yes ]]; then
    what="NOT A CLEAN INSTALL: $tree_name put into a VM installed $(age_of "$vm/installed.made") ago from $(<"$vm/tree")."
  else
    what="A clean install of $tree_name on an Arch Linux updated $(age_of "$vm/base.made") before."
  fi
  say "$what"
  sections_left=(login panels Nexus "wallpaper and windows" "lock screen" "after all of it" "the other session")
  if [[ $quick == yes ]]; then sections_left=(sync "${sections_left[@]}"); else sections_left=(install "${sections_left[@]}"); fi
  # A part that can't go on says so and returns 1: what needs it is then skipped, by name
  if if [[ $quick == yes ]]; then part_sync; else part_install; fi && start_session && part_login; then
    part_panels
    part_nexus
    part_session
    part_lock
    part_after
    part_other_session
  else
    [[ ${#sections_left[@]} -eq 0 ]] || for section in "${sections_left[@]}"; do skipped "$section" "what comes before it failed"; done
  fi
  ! running || collect
  finished=yes
}

# (tools/tests/vm sources this file for its functions)
[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0
# (one line: bash reads a script as it goes, and this one may be edited while it runs)
cmd_smoke "$@"; exit
