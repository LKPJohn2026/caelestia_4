#!/usr/bin/bash -p
# caelestia4: passwordless sudo for a while, for the account that asks. tools/passwordless-sudo-setup.sh installs a
# root-owned copy as /usr/local/lib/caelestia4/passwordless-sudo; the shell's "Passwordless sudo" button starts that copy
# through pkexec, which asks for the password. While a grant is on, any program running under the account can become root.
#
#   on 900|3600|14400|restart   (as root, through pkexec or sudo) every sudo command of the calling account needs no
#                               password, for that many seconds or until the computer restarts. Again: a new grant takes
#                               the old one's place
#   off                         ends the calling account's grant (sudo -n, which the grant itself allows, is enough)
#   expire UID ID               for the timer: ends that grant, and no newer one
#   off-all                     for the setup tool: ends every account's grant
# Exit codes: 0 done, 1 failed, 2 usage, 3 this account can't use it, 4 another sudo rule still asks for the password.
#
# A grant is one file in /run/caelestia4-sudo/rules, which /etc/sudoers.d/zz-caelestia4-passwordless includes. /run is
# memory, so a restart ends any grant. The end is in the rule itself (NOTAFTER, checked by sudo); a timer takes the file
# away then, by the wall clock and by the time that passed, whichever comes first: suspend stops the second, a clock set
# back stops the first. /run/caelestia4-sudo/state-UID says the same for the shell, which can't read the rules.
#
# Every step fails closed: the old grant goes first, the timer and the state are there before the rule, and a failure or a
# signal at any point leaves no rule. Only being killed outright (SIGKILL) can't be answered: the state is there by then,
# so the shell shows that grant, and off ends it. Nothing here comes from the caller but the two arguments, checked below: -p and the cleared
# environment keep out its functions, its PATH and the rest.
set -euo pipefail

caller=${PKEXEC_UID:-${SUDO_UID:-}}
for v in $(compgen -e); do
  unset -v "$v" 2>/dev/null || true
done
export PATH=/usr/bin:/bin LC_ALL=C
umask 022
cd /
# Whoever starts this must not be able to end it half way, or to hold it there with the lock taken, when neither off nor
# the timer could end the grant. So: no end by a message nobody can read any more (PIPE), no stop from the terminal's
# keys (TSTP; TTIN and TTOU, for reading or writing in the background), and not the caller's limits, of which the one on
# processor time kills
trap '' PIPE TSTP TTIN TTOU
for v in t f v d; do ulimit "-$v" unlimited 2>/dev/null || true; done

self=/usr/local/lib/caelestia4/passwordless-sudo
include=/etc/sudoers.d/zz-caelestia4-passwordless
run_dir=/run/caelestia4-sudo
rules=$run_dir/rules
unit=caelestia4-passwordless-sudo

# What this says goes to the caller, who may never read it, and the writing then waits for good: only with everything done
# (or undone) and the lock given back
unlock() {
  exec 9>&-
  trap - HUP INT TERM
}
say() {
  unlock
  echo "$*" 2>/dev/null || true
}
# fail CODE MESSAGE
fail() {
  undo "$1"
  unlock
  echo "passwordless-sudo: $2" >&2 || true
  exit "$1"
}
usage() { fail 2 "usage: passwordless-sudo on 900|3600|14400|restart, or off"; }
journal() { logger -t caelestia4-passwordless-sudo -- "$*" 2>/dev/null || true; }

# The account that asked, never one named by an argument: uid and name. A person's account only: root has nothing to
# gain, and a service's account (below 1000, or nobody) has no business here
caller_account() {
  local entry entry_uid
  [[ $caller =~ ^[1-9][0-9]{0,9}$ ]] || fail 3 "start this through pkexec or sudo, from your own account."
  uid=$caller
  ((uid >= 1000 && uid != 65534)) || fail 3 "not for a system account (uid $uid)."
  entry=$(getent passwd "$uid") || fail 3 "there is no account with uid $uid."
  IFS=: read -r name _ entry_uid gid _ <<<"$entry"
  [[ $entry_uid == "$uid" && $gid =~ ^[0-9]+$ && $name =~ ^[A-Za-z0-9_][A-Za-z0-9_.@-]*$ ]] || fail 3 "can't use the account with uid $uid."
}

# One at a time: a grant, its end and its timer never work on the same files at once. (The lock is in the folder only
# root can enter: anyone who can open a file can lock it, and so keep a grant from being ended)
lock() {
  install -d -m 0755 "$run_dir" || fail 1 "can't make $run_dir."
  install -d -m 0750 "$rules" || fail 1 "can't make $rules."
  exec 9>"$rules/.lock" || fail 1 "can't lock $rules."
  flock -w 60 9 || fail 1 "another change is still running."
}

# The timer of an account's grant. Its service only waits for the lock or finds its grant gone, so it can be stopped,
# except by itself (expire)
stop_timer() {
  systemctl stop "$unit-$1.timer" 2>/dev/null || true
  [[ ${2:-} == expire ]] || systemctl stop "$unit-$1.service" 2>/dev/null || true
  systemctl reset-failed "$unit-$1.timer" "$unit-$1.service" 2>/dev/null || true
}

# Ends an account's grant: the rule first, as it is what counts
remove() {
  rm -f -- "$rules/uid-$1" || return 1
  rm -f -- "$run_dir/state-$1" || return 1
}

# The id of an account's grant, from its rule, or from its state when there is no rule; empty with neither
grant_id() {
  local id=""
  [[ ! -f $rules/uid-$1 ]] || id=$(sed -nE 's/^# grant ([0-9a-f-]+)$/\1/p' "$rules/uid-$1" | head -n 1)
  [[ -n $id || ! -f $run_dir/state-$1 ]] || id=$(sed -nE 's/^\{"id":"([0-9a-f-]+)",.*$/\1/p' "$run_dir/state-$1" | head -n 1)
  printf '%s' "$id"
}

# Whether the account may already run everything through sudo, with its password. Asked about a shell, which is
# everything, and about a command nobody would list by name, with an argument no rule for one task has: a rule for a few
# commands doesn't pass. Its own old grant must be gone by now, or that would be the answer
may_use_sudo() {
  sudo -n -l -U "$name" -- /usr/bin/bash caelestia4-any-command >/dev/null 2>&1 &&
    sudo -n -l -U "$name" -- "$self" caelestia4-any-command >/dev/null 2>&1
}

# On every way out before the grant is complete (granting is set): nothing of it stays. undo CODE: the exit code to come
granting=""
tmp=""
undo() {
  [[ -n $tmp$granting ]] || return 0
  trap '' HUP INT TERM
  [[ -z $tmp ]] || rm -f -- "$tmp" || true
  tmp=""
  if [[ -n $granting ]]; then
    remove "$uid" || true
    stop_timer "$uid"
    journal "not turned on for $name (uid $uid): exit $1"
    granting=""
  fi
}
on_exit() {
  local rc=$?
  undo "$rc"
  exit "$rc"
}

turn_on() {
  local choice=$1 id now ends notafter="" when
  case $choice in
    900 | 3600 | 14400 | restart) ;;
    *) usage ;;
  esac
  caller_account
  [[ -f $include ]] || fail 1 "not set up: run sudo tools/passwordless-sudo-setup.sh enable in the caelestia_4 clone."
  trap on_exit EXIT
  trap 'exit 1' HUP INT TERM
  lock

  # 1. the old grant and its timer go first
  granting=1
  remove "$uid" || fail 1 "can't take the old rule out."
  stop_timer "$uid"
  may_use_sudo || fail 3 "$name may not run everything through sudo, so not without a password either."

  id=$(</proc/sys/kernel/random/uuid)
  [[ $id =~ ^[0-9a-f-]{36}$ ]] || fail 1 "couldn't make an id for the grant."
  now=$(date +%s)
  ends=0
  when="until the computer restarts"

  # 2. what will take the rule out, before there is a rule
  if [[ $choice != restart ]]; then
    ends=$((now + choice))
    notafter="NOTAFTER=$(date -u -d "@$ends" +%Y%m%d%H%M%SZ) "
    [[ $notafter =~ ^NOTAFTER=[0-9]{14}Z\ $ ]] || fail 1 "couldn't work out when it ends."
    when="until $(date -d "@$ends" '+%F %H:%M')"
    systemd-run --quiet --collect --unit="$unit-$uid" --description="caelestia_4: end passwordless sudo for uid $uid" \
      --on-calendar="@$ends" --on-active="$choice" --timer-property=AccuracySec=1s \
      -- "$self" expire "$uid" "$id" 9>&- || fail 1 "couldn't set the timer that ends it: not turned on."
  fi

  # 3. what the shell reads. Before the rule, so that there is never a rule the shell doesn't show
  tmp=$(mktemp "$run_dir/.state-XXXXXXXX") || fail 1 "can't write in $run_dir."
  printf '{"id":"%s","since":%s,"until":%s}\n' "$id" "$now" "$ends" >"$tmp" || fail 1 "can't write the state."
  chmod 0644 "$tmp" || fail 1 "can't write the state."
  mv -fT -- "$tmp" "$run_dir/state-$uid" || fail 1 "can't write the state."
  tmp=""

  # 4. the rule. (A dot in its first name: sudo doesn't read it until it passed visudo and is renamed.) The account by
  # number, which needs no quoting
  tmp=$(mktemp "$rules/.new-XXXXXXXX") || fail 1 "can't write in $rules."
  printf '# grant %s\n#%s ALL=(ALL:ALL) %sNOPASSWD: ALL\n' "$id" "$uid" "$notafter" >"$tmp" || fail 1 "can't write the rule."
  chmod 0440 "$tmp" || fail 1 "can't write the rule."
  visudo -cqf "$tmp" >/dev/null 2>&1 || fail 1 "visudo refused the rule: not turned on."
  mv -fT -- "$tmp" "$rules/uid-$uid" || fail 1 "can't write the rule."
  tmp=""

  # 5. does sudo do it? Asked as the account, a password given earlier left out (-k): a rule read later may still ask
  timeout -k 5 30 setpriv --reuid="$uid" --regid="$gid" --init-groups -- sudo -n -k /usr/bin/true >/dev/null 2>&1 9>&- </dev/null ||
    fail 4 "another sudo rule still asks $name for the password: not turned on."

  granting=""
  journal "on for $name (uid $uid) $when"
  say "On: sudo asks $name for no password $when. To end it now: sudo -n $self off"
}

turn_off() {
  local had
  caller_account
  lock
  trap '' HUP INT TERM # (a moment's work, not left half done)
  had=$(grant_id "$uid")
  remove "$uid" || fail 1 "can't take the rule out."
  stop_timer "$uid"
  [[ -z $had ]] || journal "off for $name (uid $uid)"
  say "Off: sudo asks $name for the password again."
}

expire() {
  [[ $1 =~ ^[1-9][0-9]{0,9}$ && $2 =~ ^[0-9a-f-]{36}$ ]] || usage
  lock
  if [[ $(grant_id "$1") != "$2" ]]; then
    say "That grant is over already."
    return 0
  fi
  trap '' HUP INT TERM
  remove "$1" || fail 1 "can't take the rule out."
  # (The other of its two times is still to come)
  stop_timer "$1" expire
  journal "ended for uid $1: its time is over"
  say "Off: the time of uid $1's grant is over."
}

off_all() {
  local f had=""
  lock
  trap '' HUP INT TERM
  for f in "$rules"/uid-* "$rules"/.new-* "$run_dir"/state-* "$run_dir"/.state-*; do
    [[ -e $f || -L $f ]] || continue
    had=1
    rm -f -- "$f" || fail 1 "can't remove $f."
  done
  systemctl stop "$unit-*.timer" "$unit-*.service" 2>/dev/null || true
  [[ -z $had ]] || journal "off for every account"
  say "Off: sudo asks every account for its password again."
}

[[ $(id -u) -eq 0 ]] || fail 1 "this needs root: start it through pkexec or sudo."
case "${1:-}:$#" in
  on:2) turn_on "$2" ;;
  off:1) turn_off ;;
  expire:3) expire "$2" "$3" ;;
  off-all:1) off_all ;;
  *) usage ;;
esac
