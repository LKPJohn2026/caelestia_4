#!/usr/bin/env bash
# Tests for tools/passwordless-sudo/passwordless-sudo.sh (root's helper) and tools/passwordless-sudo-setup.sh (which
# installs it), in a temporary directory. The helper reads no setting from its environment, so a copy of it is tested,
# with only its fixed paths changed by sed; stub id (root), sudo, setpriv, systemd-run, systemctl, logger, getent and mv on
# its PATH log what would run and fail when told to. Nothing runs as root; no real sudoers, /run or systemd is touched.
# Checked:
#   - the rule: the account by number, NOTAFTER in UTC at the state's end (none until restart), 0440, accepted by visudo;
#     the state for the shell; the timer by both clocks, there before the rule;
#   - odd callers and arguments are refused; an account sudo doesn't let do everything gets nothing (its own old grant
#     not counting as such a right); another rule that still asks: exit 4;
#   - a failure or a signal at any step leaves no rule, state or timer, and no old grant either;
#   - its caller can't keep a grant from being ended: Ctrl+Z, a pipe nobody reads, its own limit on processor time; killed
#     outright, the state is there with the rule, and off ends it;
#   - off, expire (never a newer grant) and off-all; the caller's environment changes nothing;
#   - the setup tool: what it installs, a sudoers that stops parsing gets the include out again, a second enable keeps a
#     grant that is on, status, disable leaves nothing.
# Usage: tools/tests/passwordless-sudo/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
[[ $(id -u) -ne 0 ]] || { echo "Not as root: the setup tool would work on the real system." >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
check() { # NAME COMMAND...: the command succeeds, else a failure with the log and the helper's output
  local name=$1
  shift
  if "$@"; then ok "$name"; else bad "$name"; sed 's/^/    /' "$log" "$tmp/out" 2>/dev/null || true; fi
}

# (The first one that knows NOTAFTER: where sudo is sudo-rs, as on Ubuntu, that is the classic one's visudo.ws. The setup
# tool refuses a sudo without it)
real_visudo=""
probe=$(mktemp)
printf '#1000 ALL=(ALL:ALL) NOTAFTER=20300101000000Z NOPASSWD: ALL\n' >"$probe"
for v in visudo visudo.ws; do
  v=$(PATH="$PATH:/usr/sbin:/sbin" command -v "$v") || continue
  if "$v" -cf "$probe" >/dev/null 2>&1; then real_visudo=$v; break; fi
done
rm -f "$probe"
if [[ -z $real_visudo ]]; then
  if [[ ${CI:-} == true ]]; then bad "no visudo that knows NOTAFTER (CI=true: the rules' syntax must be checked)"
  else echo "skip: no visudo that knows NOTAFTER (the rules' syntax isn't checked)"; fi
fi

# ---- the copy of the helper: its paths under $tmp, its PATH the stubs first, a short wait for the lock
src=$repo/tools/passwordless-sudo/passwordless-sudo.sh
bin=$tmp/bin run_dir=$tmp/run/caelestia4-sudo include=$tmp/include helper=$tmp/passwordless-sudo
rules=$run_dir/rules log=$tmp/calls.log stubenv=$tmp/stubenv
mkdir -p "$bin" "$tmp/run"
: >"$include"
: >"$log"
sed -e "s|^export PATH=/usr/bin:/bin |export PATH=$bin:/usr/bin:/bin |" -e "s|^self=.*|self=$helper|" \
  -e "s|^include=.*|include=$include|" -e "s|^run_dir=.*|run_dir=$run_dir|" -e 's|flock -w 60 9|flock -w 3 9|' "$src" >"$helper"
chmod +x "$helper"
[[ $(diff "$src" "$helper" | grep -c '^>') -eq 5 ]] || { echo "FAIL: the test's copy doesn't differ in exactly its 5 lines"; exit 1; }
[[ -x $src && -x $repo/tools/passwordless-sudo-setup.sh ]] && ok "both are executable" || bad "not executable"

# The stubs read their settings from a file, as the helper clears the environment. (A failure asked for by STUB_FAIL)
stub() { printf '#!/usr/bin/env bash\n. %q\n%s\n' "$stubenv" "$2" >"$bin/$1"; chmod +x "$bin/$1"; }
stub id 'echo "${STUB_ID:-0}"'
stub logger 'echo "logger $*" >>"$STUB_LOG"'
stub getent '
echo "CPU-LIMIT $(ulimit -St)" >>"$STUB_LOG"
case "$1 $2" in
  "passwd 1000") echo "alice:x:1000:1000:Alice:/home/alice:/usr/bin/fish" ;;
  "passwd 1001") echo "bob:x:1001:1001::/home/bob:/bin/bash" ;;
  "passwd 1002") echo "-u root:x:1002:1002::/:/bin/bash" ;;
  "passwd 1003") echo "carol:x:0:0::/:/bin/bash" ;;
  *) exit 2 ;;
esac'
# systemctl: a stopped timer is gone (find deletes only plain files of that name in the timers folder)
stub systemctl '
echo "systemctl $*" >>"$STUB_LOG"
[[ $1 != stop ]] || for u in "${@:2}"; do find "${STUB_TIMERS:?}" -maxdepth 1 -type f -name "$u" -delete; done
exit 0'
# systemd-run: fails when the unit exists already, else makes the timer; notes whether a rule was there by then
stub systemd-run '
echo "systemd-run $*" >>"$STUB_LOG"
compgen -G "$STUB_RULES/uid-*" >/dev/null && echo "RULE-BEFORE-TIMER" >>"$STUB_LOG"
[[ ${STUB_FAIL:-} != systemd-run ]] || exit 1
for a in "$@"; do [[ $a != --unit=* ]] || u=${a#--unit=}; done
[[ ! -e $STUB_TIMERS/$u.timer ]] || { echo "ALREADY-LOADED" >>"$STUB_LOG"; exit 1; }
: >"$STUB_TIMERS/$u.timer"
[[ ${STUB_SIGNAL:-} != systemd-run ]] || kill -TERM "$PPID"
exit 0'
# sudo as root: sudo -n -l -U NAME -- CMD ARG (may the account run it?). STUB_MAY: everything (default), task (only
# commands with these exact names, any argument: bash), none, grant (only through the old grant)
stub sudo '
echo "sudo $*" >>"$STUB_LOG"
if [[ "$1 $2 $3" == "-n -l -U" && $5 == -- ]]; then
  case ${STUB_MAY:-everything} in
    everything) exit 0 ;;
    task) [[ $6 == /usr/bin/bash ]] ;;
    grant) compgen -G "$STUB_RULES/uid-*" >/dev/null ;;
    *) exit 1 ;;
  esac
  exit
fi
# as the account: sudo -n -k /usr/bin/true
[[ "$*" == "-n -k /usr/bin/true" ]] || exit 9
[[ ${STUB_FAIL:-} != verify ]] || { echo "sudo: a password is required" >&2; exit 1; }
[[ -f $STUB_RULES/uid-${STUB_AS:-} ]]'
# setpriv --reuid=U --regid=G --init-groups -- CMD: as that account
stub setpriv '
echo "setpriv $*" >>"$STUB_LOG"
[[ -z ${STUB_SLOW:-} ]] || sleep "$STUB_SLOW"
[[ ${STUB_SIGNAL:-} != verify ]] || kill -TERM "$(ps -o ppid= -p "$PPID" | tr -d " ")"
export STUB_AS=${1#--reuid=}
while [[ $1 != -- ]]; do shift; done
shift
exec "$@"'
# (STUB_SIG: the signal, TERM if not set)
stub mv '
case ${STUB_FAIL:-}:${!#} in mv-rule:*/uid-* | mv-state:*/state-*) exit 1 ;; esac
/usr/bin/mv "$@" || exit
[[ ${STUB_SIGNAL:-}:${!#} != mv-rule:*/uid-* && ${STUB_SIGNAL:-}:${!#} != mv-state:*/state-* ]] || kill "-${STUB_SIG:-TERM}" "$PPID"'
stub visudo "
[[ \${STUB_FAIL:-} != visudo ]] || exit 1
[[ -n '$real_visudo' ]] || exit 0
exec '$real_visudo' \"\$@\""
timers=$tmp/timers
mkdir -p "$timers"

# as UID [VAR=value...] -- ARGS...: the helper, started by pkexec for that uid; its exit code in $rc
as() {
  local uid=$1 a
  shift
  { printf 'export STUB_LOG=%q STUB_RULES=%q STUB_TIMERS=%q\n' "$log" "$rules" "$timers"
    while [[ $1 != -- ]]; do printf 'export %q\n' "$1"; shift; done; } >"$stubenv"
  shift
  : >"$log"
  rc=0
  a=()
  [[ -z $uid ]] || a=("PKEXEC_UID=$uid")
  env -u PKEXEC_UID -u SUDO_UID "${a[@]}" "$helper" "$@" >"$tmp/out" 2>&1 </dev/null || rc=$?
}
code() { [[ $rc -eq $1 ]]; }
logged() { grep -q -- "$1" "$log"; }
not_logged() { ! grep -q -- "$1" "$log"; }
none_for() { [[ ! -e $rules/uid-$1 && ! -e $run_dir/state-$1 && ! -e $timers/caelestia4-passwordless-sudo-$1.timer ]]; }
nothing_left() { [[ -z $(find "$run_dir" -type f ! -name .lock) && -z $(ls -A "$timers") ]]; }
field() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$run_dir/state-$1" "$2"; }
rule_line() { grep -v '^# ' "$rules/uid-$1"; }

# ---- 1. a timed grant
before=$(date +%s)
as 1000 -- on 900
after=$(date +%s)
check "on 900: exit 0" code 0
id=""
if [[ -f $rules/uid-1000 && -f $run_dir/state-1000 ]]; then
  end=$(field 1000 until) since=$(field 1000 since) id=$(field 1000 id)
  ((since >= before && since <= after && end == since + 900)) && ok "the state says since when and until when" || bad "since $since, until $end"
  [[ $(rule_line 1000) == "#1000 ALL=(ALL:ALL) NOTAFTER=$(date -u -d "@$end" +%Y%m%d%H%M%SZ) NOPASSWD: ALL" ]] &&
    ok "the rule: the account by number, its end in UTC" || bad "rule: $(rule_line 1000)"
  grep -qx "# grant $id" "$rules/uid-1000" && ok "rule and state have the same id" || bad "ids differ"
  [[ $(wc -l <"$run_dir/state-1000") -eq 1 ]] && ok "the state is one line" || bad "state: $(cat "$run_dir/state-1000")"
  [[ $(stat -c %a "$rules/uid-1000") == 440 && $(stat -c %a "$run_dir/state-1000") == 644 ]] && ok "rule 0440, state 0644" || bad "modes"
  [[ $(stat -c %a "$run_dir") == 755 && $(stat -c %a "$rules") == 750 ]] && ok "folders 0755 and 0750" || bad "folder modes"
  if [[ -n $real_visudo ]]; then
    "$real_visudo" -cf "$rules/uid-1000" >/dev/null 2>&1 && ok "visudo accepts the rule" || bad "visudo refuses the rule"
  fi
  check "the timer: by the wall clock and by the time passed, to the second" \
    grep -qE "^systemd-run .*--unit=caelestia4-passwordless-sudo-1000 .*--on-calendar=@$end --on-active=900 --timer-property=AccuracySec=1s -- $helper expire 1000 $id\$" "$log"
else
  bad "no rule or no state: $(cat "$tmp/out")"
fi
check "the timer is there before the rule" not_logged "RULE-BEFORE-TIMER"
check "sudo was asked as the account, without a password given earlier" logged "^setpriv --reuid=1000 --regid=1000 --init-groups -- sudo -n -k /usr/bin/true$"
check "and first whether the account may do everything" logged "^sudo -n -l -U alice -- /usr/bin/bash "
check "the journal has it" logged "^logger .*on for alice (uid 1000) until 2"
check "nothing half made is left" bash -c "[[ -z \$(find '$run_dir' -name '.new-*' -o -name '.state-*') ]]"

# another account of the PC, its own grant
as 1001 -- on 3600
check "another account: its own rule and state" bash -c "[[ $rc -eq 0 && -f '$rules/uid-1000' && -f '$rules/uid-1001' && -f '$run_dir/state-1001' ]]"

# ---- 2. again, until restart: takes the old one's place
old=$id
as 1000 -- on restart
check "on restart: exit 0" code 0
[[ $(rule_line 1000) == "#1000 ALL=(ALL:ALL) NOPASSWD: ALL" ]] && ok "until restart: no NOTAFTER" || bad "rule: $(rule_line 1000)"
[[ $(field 1000 until) == 0 && $(field 1000 id) != "$old" ]] && ok "until 0, a new id" || bad "state: $(cat "$run_dir/state-1000")"
check "the older grant's timer is stopped, and no new one made" bash -c "[[ ! -e '$timers/caelestia4-passwordless-sudo-1000.timer' ]] && ! grep -q systemd-run '$log'"
check "the other account's grant isn't touched" test -f "$timers/caelestia4-passwordless-sudo-1001.timer"
as 1000 -- on 14400
check "a time again after that: 4 h" bash -c "[[ $rc -eq 0 ]] && grep -q NOTAFTER '$rules/uid-1000'"
as 1000 -- on 900
check "a time after a time: the old timer goes first" bash -c "[[ $rc -eq 0 ]] && ! grep -q ALREADY-LOADED '$log'"

# ---- 3. the timer: only its own grant
id=$(field 1000 id)
as "" -- expire 1000 "$old"
check "expire with an old id: the newer grant stays" bash -c "[[ $rc -eq 0 && -f '$rules/uid-1000' && -f '$run_dir/state-1000' ]]"
as "" -- expire 1000 "$id"
check "expire with its id: rule, state and timer gone" none_for 1000
check "expire doesn't stop its own service" not_logged "stop .*-1000.service"
check "and the journal has it" logged "^logger .*ended for uid 1000"
as "" -- expire 1000 "$id"
check "a second time (its other clock): nothing to do, exit 0" code 0
as 1000 -- on 900
id=$(field 1000 id)
mv "$run_dir/state-1000" "$tmp/state.away"
as "" -- expire 1000 "$id"
check "a rule whose state is missing is known by its own id" none_for 1000
for a in "x $id" "1000 x" "0 $id" "../1000 $id" "1000 ../../x" "1000 "; do
  as "" -- expire "${a%% *}" "${a#* }"
  code 2 && ok "expire '$a': usage" || bad "expire '$a': exit $rc"
done

# ---- 4. off
as 1000 -- on 3600
as 1000 -- off
check "off: exit 0" code 0
check "off: rule, state and timer gone" none_for 1000
check "off: the other account's stays" test -f "$rules/uid-1001"
as 1000 -- off
check "off with nothing on: exit 0" code 0
as 1000 -- on 900
as "" -- off
check "off by nobody: refused, and the grant stays" bash -c "[[ $rc -eq 3 && -f '$rules/uid-1000' ]]"
# (sudo, which the shell uses for off, says who in SUDO_UID)
rc=0
env -u PKEXEC_UID SUDO_UID=1000 "$helper" off >"$tmp/out" 2>&1 || rc=$?
check "off through sudo: exit 0, gone" bash -c "[[ $rc -eq 0 && ! -e '$rules/uid-1000' ]]"
as 1000 -- on 900
as "" -- off-all
check "off-all: exit 0" code 0
check "off-all: every account's rule, state and timer gone" nothing_left

# ---- 5. who and what is refused
for u in "" 0 00 999 65534 4242 1002 1003 -1 1e3 "1000 0" "1000;id" 99999999999; do
  as "$u" -- on 900
  if code 3 && nothing_left && not_logged systemd-run; then ok "caller '$u' refused (3)"; else bad "caller '$u': exit $rc"; fi
done
for c in "" 901 0 60 -1 forever "900 " "900;id" RESTART; do
  as 1000 -- on "$c"
  if code 2 && nothing_left; then ok "on '$c': usage (2)"; else bad "on '$c': exit $rc"; fi
done
as 1000 -- on
check "on with no time: usage" code 2
as 1000 -- on 900 1001
check "on with another account named: usage" code 2
as 1000 --
check "no command: usage" code 2
as 1000 STUB_ID=1000 -- on 900
check "without root: exit 1, nothing made" bash -c "[[ $rc -eq 1 && ! -e '$rules/uid-1000' ]]"
as 1000 STUB_MAY=none -- on 900
check "an account without sudo: 3" code 3
check "and nothing is left" nothing_left
as 1000 STUB_MAY=task -- on 900
check "an account with sudo for some commands only: 3" code 3
as 1000 -- on 3600
as 1000 STUB_MAY=grant -- on 900
check "sudo rights only through the old grant don't count: 3" code 3
check "and that grant is over" nothing_left
mv "$include" "$include.away"
as 1000 -- on 900
check "not set up (no include): exit 1, nothing made" bash -c "[[ $rc -eq 1 && ! -e '$rules/uid-1000' ]]"
mv "$include.away" "$include"

# ---- 6. every step fails closed, with an older grant on that must not survive either
for step in systemd-run:1 visudo:1 mv-rule:1 verify:4 mv-state:1; do
  as 1000 -- on restart
  as 1000 "STUB_FAIL=${step%:*}" -- on 900
  check "failure at ${step%:*}: exit ${step#*:}" code "${step#*:}"
  check "failure at ${step%:*}: nothing left, the old grant neither" nothing_left
done
for step in systemd-run mv-rule verify mv-state; do
  as 1000 -- on restart
  as 1000 "STUB_SIGNAL=$step" -- on 900
  check "a signal at $step: not done" bash -c "[[ $rc -ne 0 ]]"
  check "a signal at $step: nothing left" nothing_left
done

# ---- 6b. what a caller could do to keep a grant from being ended
# Killed outright, nothing can clean up: then there is no rule without the state, which the shell shows, and off ends it
as 1000 STUB_SIGNAL=mv-rule STUB_SIG=KILL -- on restart
check "killed right after the rule: the state is there too" bash -c "[[ $rc -eq 137 && -f '$rules/uid-1000' && -f '$run_dir/state-1000' ]]"
as 1000 -- off
check "and off ends it" nothing_left
as 1000 STUB_SIGNAL=mv-state STUB_SIG=KILL -- on 900
check "killed right after the state: no rule yet" bash -c "[[ $rc -eq 137 && ! -e '$rules/uid-1000' && -f '$run_dir/state-1000' ]]"
as 1000 -- off
check "and off clears it" nothing_left
# (A limit on processor time kills at its end. As this account the test can only lower the soft one, which is enough)
if [[ $(ulimit -Ht) == unlimited ]]; then
  (ulimit -St 1000; as 1000 -- on restart)
  check "the caller's limit on processor time isn't the helper's" logged "^CPU-LIMIT unlimited$"
  as 1000 -- off
else echo "skip: this account's processor time is limited (the helper couldn't lift that without root)"; fi
# Ctrl+Z in the terminal it runs in, while the rule is there and sudo is being asked. (A shell with job control starts it,
# as a terminal's does, and stays: a stopped job nobody watches would be ended by the system)
as 1000 STUB_SLOW=1.5 -- off
rm -f "$tmp/pty.rc"
python3 - "$rules/uid-1000" "$tmp/pty.rc" "$helper" <<'PY'
import os, pty, sys, time
rule, out, helper = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.environ["PKEXEC_UID"] = "1000"
    os.execvp("bash", ["bash", "-m", "-c", '"$1" on restart; echo $? >"$2.new"; mv "$2.new" "$2"; sleep 5', "x", helper, out])
for _ in range(100):
    if os.path.exists(rule):
        break
    time.sleep(.05)
time.sleep(.3)
os.write(fd, b"\x1a")
for _ in range(100):
    if os.path.exists(out):
        break
    time.sleep(.05)
os.close(fd)
PY
check "Ctrl+Z while it works: it goes on to the end" bash -c "[[ \$(cat '$tmp/pty.rc') == 0 && -f '$rules/uid-1000' && -f '$run_dir/state-1000' ]]"
as 1000 -- off
check "and off ends it" bash -c "[[ $rc -eq 0 && ! -e '$rules/uid-1000' ]]"
# Its output is a full pipe nobody reads: it waits there for good, with everything done (or undone) and no lock held.
# unread LINE [VAR=value...]: on restart like that until LINE is in its journal, then off, whose code goes in $rc
unread() {
  local line=$1 py
  shift
  as 1000 "$@" -- off
  : >"$log"
  : >"$tmp/unread"
  python3 - "$log" "$line" "$helper" >"$tmp/unread" 2>&1 <<'PY' &
import fcntl, os, subprocess, sys, time
log, line, helper = sys.argv[1:]
r, w = os.pipe()
fcntl.fcntl(w, fcntl.F_SETFL, os.O_NONBLOCK)
for chunk in (b"x" * 4096, b"x"):
    try:
        while True:
            os.write(w, chunk)
    except BlockingIOError:
        pass
fcntl.fcntl(w, fcntl.F_SETFL, 0)
p = subprocess.Popen([helper, "on", "restart"], env={"PKEXEC_UID": "1000", "PATH": os.environ["PATH"]},
                     stdin=subprocess.DEVNULL, stdout=w, stderr=w)
os.close(w)
for _ in range(100):
    if line in open(log).read():
        break
    time.sleep(.05)
time.sleep(.5)
print("waiting" if p.poll() is None else "ended", flush=True)
time.sleep(5)
os.close(r)
p.wait()
PY
  py=$!
  for _ in {1..150}; do [[ ! -s $tmp/unread ]] || break; sleep .05; done
  before_off=$(find "$run_dir" -name 'uid-*' -o -name 'state-*' | wc -l)
  rc=0
  PKEXEC_UID=1000 "$helper" off >"$tmp/out" 2>&1 </dev/null || rc=$?
  wait "$py" || true
}
unread "on for alice"
check "its output never read: the grant is whole, and off ends it" bash -c "[[ '$(cat "$tmp/unread")' == waiting && $before_off -eq 2 && $rc -eq 0 ]]"
check "nothing of it is left" nothing_left
unread "not turned on for alice" STUB_FAIL=verify
check "its error never read: undone before it is said, no lock held" bash -c "[[ '$(cat "$tmp/unread")' == waiting && $before_off -eq 0 && $rc -eq 0 ]]"

# ---- 7. one at a time
as 1000 -- on 900
exec 8>"$rules/.lock"
flock 8
as 1000 -- on 3600
check "while another change runs: exit 1 after waiting" code 1
flock -u 8
exec 8>&-
as 1000 -- off
pids=()
for c in 900 3600 14400 restart 900 3600; do
  env PKEXEC_UID=1000 "$helper" on "$c" >/dev/null 2>&1 &
  pids+=("$!")
done
for p in "${pids[@]}"; do wait "$p" || true; done
[[ $(find "$rules" -name 'uid-*' | wc -l) -eq 1 && -z $(find "$run_dir" -name '.new-*' -o -name '.state-*') ]] &&
  grep -qx "# grant $(field 1000 id)" "$rules/uid-1000" && ok "six at once: one whole grant" || bad "six at once: $(ls -A "$rules" "$run_dir")"
as 1000 -- off
check "and off ends it" nothing_left

# ---- 8. the caller's environment: its PATH, functions, startup file, time zone and our tests' settings change nothing
evil=$tmp/evil
mkdir -p "$evil"
for c in date visudo sudo getent flock rm mv; do
  printf '#!/bin/sh\necho "EVIL %s" >>%q\nexit 0\n' "$c" "$tmp/evil.log" >"$evil/$c"
  chmod +x "$evil/$c"
done
echo "echo EVIL env >>'$tmp/evil.log'" >"$evil/env.sh"
rc=0
env PKEXEC_UID=1000 SUDO_UID=1001 PATH="$evil:$PATH" BASH_ENV="$evil/env.sh" ENV="$evil/env.sh" TZ=Asia/Tokyo LANG=ja_JP.UTF-8 IFS=0 \
  C4_SUDO_ROOT="$evil" "BASH_FUNC_date%%=() { echo EVIL function >>'$tmp/evil.log'; }" \
  rules="$evil" run_dir="$evil" granting="" tmp="$evil/env.sh" "$helper" on 900 >"$tmp/out" 2>&1 || rc=$?
check "a hostile environment: exit 0" code 0
[[ ! -e $tmp/evil.log && -e $evil/env.sh ]] && ok "nothing of it ran" || bad "ran: $(cat "$tmp/evil.log" 2>/dev/null)"
end=$(field 1000 until)
[[ $(rule_line 1000) == *"NOTAFTER=$(date -u -d "@$end" +%Y%m%d%H%M%SZ) "* ]] && ok "the end is right in any time zone" || bad "$(rule_line 1000)"
grep -q 'C4_' "$src" && bad "the helper reads a C4_ variable" || ok "the helper has no test setting to abuse"
as 1000 -- off

# ---- 9. the setup tool, under C4_SUDO_ROOT
r=$tmp/root
tool=$repo/tools/passwordless-sudo-setup.sh
mkdir -p "$r/etc/sudoers.d"
printf 'root ALL=(ALL:ALL) ALL\n%%wheel ALL=(ALL:ALL) ALL\n@includedir %s/etc/sudoers.d\n' "$r" >"$r/etc/sudoers"
# visudo for it: the real one when there is one. STUB_VISUDO_N=n: the n-th call fails (1 and 4 check all of sudoers, 2
# whether sudo knows NOTAFTER, 3 the include alone)
sbin=$tmp/sbin
mkdir -p "$sbin"
cat >"$sbin/visudo" <<SH
#!/usr/bin/env bash
echo x >>"$tmp/visudo.n"
[[ \$(wc -l <"$tmp/visudo.n") != "\${STUB_VISUDO_N:-}" ]] || { echo "stub: syntax error" >&2; exit 1; }
[[ -n '$real_visudo' ]] || exit 0
exec '$real_visudo' "\$@"
SH
chmod +x "$sbin/visudo"
setup() { : >"$tmp/visudo.n"; rc=0; PATH="$sbin:$PATH" C4_SUDO_ROOT=$r "$tool" "$@" >"$tmp/out" 2>&1 || rc=$?; }
is() { setup status; [[ $(cat "$tmp/out") == "$1" ]] && ok "status: $1 ($2)" || bad "status ($2): $(cat "$tmp/out"), want $1"; }
files() { find "$r" \( -type f -o -type l \) ! -path "$r/etc/sudoers" | sed "s|^$r||" | sort; }
inc=$r/etc/sudoers.d/zz-caelestia4-passwordless lib=$r/usr/local/lib/caelestia4
policy=$r/etc/polkit-1/actions/org.caelestia4.passwordless-sudo.policy conf=$r/etc/tmpfiles.d/caelestia4-passwordless-sudo.conf
rr=$r/run/caelestia4-sudo

is off "before enable"
out=$(env -u C4_SUDO_ROOT "$tool" enable 2>&1) && bad "enable without root: exit 0" || true
[[ $out == "Run this with sudo"* ]] && ok "enable without root refused" || bad "enable without root: $out"
for n in 1 2 3; do
  STUB_VISUDO_N=$n setup enable
  if [[ $rc -ne 0 && ! -e $inc && ! -e $lib/passwordless-sudo.stamp ]]; then ok "visudo's answer $n is no: no include, no stamp"; else bad "visudo $n: exit $rc, $(files)"; fi
done
STUB_VISUDO_N=4 setup enable
[[ $rc -ne 0 && ! -e $inc && ! -e $lib/passwordless-sudo.stamp ]] && ok "all of sudoers stops parsing: the include goes again" || bad "visudo 4: exit $rc, $(files)"
is off "after a failed enable"
setup enable
check "enable: exit 0" code 0
is on "after enable"
want="/etc/polkit-1/actions/org.caelestia4.passwordless-sudo.policy
/etc/sudoers.d/zz-caelestia4-passwordless
/etc/tmpfiles.d/caelestia4-passwordless-sudo.conf
/usr/local/lib/caelestia4/passwordless-sudo
/usr/local/lib/caelestia4/passwordless-sudo.stamp"
[[ $(files) == "$want" ]] && ok "exactly its five files" || bad "installed: $(files)"
[[ $(grep -v '^#' "$inc") == "@includedir $rr/rules" && $(stat -c %a "$inc") == 440 ]] && ok "the include: that folder only, 0440" || bad "include: $(cat "$inc")"
cmp -s "$src" "$lib/passwordless-sudo" && [[ $(stat -c %a "$lib/passwordless-sudo") == 755 && $(stat -c %a "$lib/passwordless-sudo.stamp") == 644 ]] &&
  ok "the helper is a copy, 0755, its stamp readable" || bad "helper or stamp"
[[ $(stat -c %a "$rr") == 755 && $(stat -c %a "$rr/rules") == 750 ]] && ok "the folders are there" || bad "folders"
python3 - "$policy" <<'PY' && ok "polkit: the password every time, only for the helper's on, in five more languages" || bad "policy: $(cat "$policy")"
import sys, xml.etree.ElementTree as E
a, = E.parse(sys.argv[1]).getroot().findall("action")
lang = "{http://www.w3.org/XML/1998/namespace}lang"
notes = {n.get("key"): n.text for n in a.findall("annotate")}
ok = (a.get("id") == "org.caelestia4.passwordless-sudo"
      and {d.tag: d.text for d in a.find("defaults")} == {"allow_any": "no", "allow_inactive": "no", "allow_active": "auth_admin"}
      and notes == {"org.freedesktop.policykit.exec.path": "/usr/local/lib/caelestia4/passwordless-sudo",
                    "org.freedesktop.policykit.exec.argv1": "on"}
      and all([m.get(lang) for m in a.findall(t)] == [None, "vi", "ja", "ko", "zh_CN", "zh_TW"] for t in ("message", "description"))
      and all("sudo" in m.text for m in a.findall("message")))
sys.exit(not ok)
PY
grep -qx 'd /run/caelestia4-sudo 0755 root root -' "$conf" && grep -qx 'd /run/caelestia4-sudo/rules 0750 root root -' "$conf" &&
  [[ $(grep -c '^r! /run/caelestia4-sudo/' "$conf") -eq 4 && $(grep -vc '^\(#\|d /run/caelestia4-sudo\|r! /run/caelestia4-sudo\)' "$conf") -eq 0 ]] &&
  ok "tmpfiles: makes the folders, empties them only at boot" || bad "tmpfiles: $(cat "$conf")"

# a grant that is on: a second enable keeps it, whole
printf '# grant x\n#1000 ALL=(ALL:ALL) NOPASSWD: ALL\n' >"$rr/rules/uid-1000"
chmod 0440 "$rr/rules/uid-1000"
echo '{"id":"x","since":1,"until":0}' >"$rr/state-1000"
if [[ -n $real_visudo ]]; then
  LC_ALL=C "$real_visudo" -cf "$r/etc/sudoers" 2>/dev/null | grep "rules/uid-1000" >/dev/null && ok "sudo's files, read whole, take in the grant" || bad "the include doesn't reach the rules"
fi
echo "0000" >"$lib/passwordless-sudo.stamp"
is outdated "another version's stamp"
setup enable
[[ $rc -eq 0 && -f $rr/rules/uid-1000 && -f $rr/state-1000 ]] && grep -q "stays on" "$tmp/out" && ok "enable again: the grant stays, and it says so" || bad "enable again: exit $rc, $(cat "$tmp/out")"
is on "after enable again"
echo "# changed" >>"$lib/passwordless-sudo"
is outdated "another helper"
setup enable
mv "$policy" "$tmp/policy.away"
is outdated "the polkit action is gone"
STUB_VISUDO_N=4 setup enable
[[ $rc -ne 0 && ! -e $inc && ! -e $rr/rules/uid-1000 && ! -e $rr/state-1000 ]] && ok "enable again, and sudoers stops parsing: include and grant gone" || bad "exit $rc: $(files)"
setup enable
printf '#1000 ALL=(ALL:ALL) NOPASSWD: ALL\n' >"$rr/rules/uid-1000"
echo x >"$rr/state-1000"
echo "other" >"$lib/another-tool"
setup disable
[[ $rc -eq 0 && $(files) == "/usr/local/lib/caelestia4/another-tool" && ! -e $rr ]] && ok "disable removes everything, and only its own" || bad "left after disable: $(files)"
is off "after disable"
mv "$lib/another-tool" "$tmp/another-tool"
setup disable
[[ $rc -eq 0 && ! -e $lib && ! -e $r/etc/polkit-1/actions ]] && ok "disable again: fine, the empty folders go" || bad "disable again: exit $rc"
if [[ -n $real_visudo ]]; then
  setup enable
  mv "$rr" "$tmp/run.away"
  "$real_visudo" -cf "$r/etc/sudoers" >/dev/null 2>&1 && ok "sudo's files parse without the folder in /run (early at boot)" || bad "a missing /run folder breaks sudoers"
fi

((fails == 0)) || { echo "passwordless-sudo tests: $fails FAILED"; exit 1; }
echo "passwordless-sudo tests: OK"
