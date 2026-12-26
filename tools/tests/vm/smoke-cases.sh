#!/usr/bin/env bash
# caelestia4: tools/vm/smoke.sh without a VM (tools/tests/vm/run.sh runs this, with its temp dir, stub QEMU and stub ssh in the
# environment): its options, that nothing it does can reach the host, who types what at the console, what counts as
# strange in the shell's log, what it sees in a picture, and how it ends.
# shellcheck disable=SC2034,SC2154,SC2317,SC2329  # smoke.sh's variables and functions: it is sourced below; some are replaced here
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
t=${1:?run by tools/tests/vm/run.sh}
fail=0
t_ok() { echo "ok: smoke: $1"; }
t_bad() { echo "FAIL: smoke: $1"; fail=1; }
t_check() { if "${@:2}"; then t_ok "$1"; else t_bad "$1"; fi; }

vms=$XDG_STATE_HOME/caelestia4/vm
fails_with() { local rc=0; bash tools/vm/vm.sh "${@:3}" >"$t/out" 2>&1 || rc=$?; [[ $rc == "$1" ]] && grep -q -- "$2" "$t/out"; }
t_check "an unknown option is exit 2" fails_with 2 "unknown option" smoke --fast
t_check "--from without a folder is exit 2" fails_with 2 "needs a folder" smoke --from
mkdir -p "$t/other" && git init -q "$t/other"
t_check "--from something else than caelestia_4 is exit 2" fails_with 2 "isn't a caelestia_4 tree" smoke --from "$t/other"
mkdir -p "$vms/mine" && echo installed >"$vms/mine/stage"
t_check "a VM of vm.sh's is never used" fails_with 2 "is a VM of vm.sh's" --name mine smoke
t_check "that VM is as it was" test "$(ls "$vms/mine")" == stage
mkdir -p "$vms/smoketest" && : >"$vms/smoketest/smoke"
t_check "vm.sh doesn't install into the smoke test's VM" fails_with 1 "is the smoke test's VM" --name smoketest install --dev
t_check "vm.sh doesn't reset it" fails_with 1 "is the smoke test's VM" --name smoketest reset --pristine

# shellcheck source=tools/vm/smoke.sh
set -- --name smoketest
. tools/vm/smoke.sh
set +e
mkdir -p "$vm/tmp" "$t/run"
trap 'kill "$(cat "$vm/qemu.pid" 2>/dev/null)" 2>/dev/null' EXIT
dir=$t/run

# The account in the VM: like a person's, not like a test's
template=$(grep -v '^ *#' tools/vm/smoke-user-data.in)
honest() {
  ! grep -qi -e nopasswd -e linger -e ssh_authorized_keys <<<"$template" && grep -q 'sudo: "ALL=(ALL:ALL) ALL"' <<<"$template"
}
t_check "the account's sudo asks for the password, and it has no key and no lingering manager" honest
t_check "the test's own key is root's" bash -c 'grep -q "@SSH_PUBKEY@.*>/root/.ssh/authorized_keys" tools/vm/smoke-user-data.in'

# The way into the VM: with none running, no ssh at all; with one, a command that does nothing on another machine
echo 2222 >"$vm/ssh.port"; : >"$t/ssh-args"
PATH=$t/bin:$PATH guest 'touch /' >/dev/null 2>&1
t_check "guest: no VM, no ssh" test $? -eq 97 -a ! -s "$t/ssh-args"
start_vm "$vm/disk.qcow2" headless 2 2
t_check "qemu: a QMP socket in the VM's folder" grep -qx "unix:$vm/qmp.sock,server=on,wait=off" "$t/args"
PATH=$t/bin:$PATH guest 'touch /root/x' >/dev/null 2>&1
guarded() { [[ $(tail -n 1 "$t/ssh-args") == '[ "$(uname -n)" = c4vm ] && [ -e /etc/c4vm-smoke ] || exit 98; touch /root/x' ]] && grep -qx root@127.0.0.1 "$t/ssh-args"; }
t_check "guest: the command first checks which machine it is on" guarded
last_line() { tail -n 1 "$t/ssh-args"; }
rc=0
(uname() { echo pc; }; export -f uname; bash -c "$(last_line)") || rc=$?
t_check "guest: on another machine it does nothing" test "$rc" -eq 98
PATH=$t/bin:$PATH as_user 'id -u' >/dev/null 2>&1
t_check "as_user: the account, with nothing of root's environment" bash -c 'tail -n 1 "$1" | grep -q "runuser -u arch -- env -i "' _ "$t/ssh-args"

# At the console: a person who reads. Each round of the script is one look at the screen
rounds=() typed=()
play() { # play ROUND...: what the console shows, look after look
  rounds=("$@") typed=()
  echo 0 >"$t/round"
  at_console 1 1 "" ./install.sh >"$t/out" 2>&1 # (not in a subshell: its results are variables)
}
eval "real_$(declare -f guest)" # (back for the rest)
guest() { :; }
sleep() { :; }
type_keys() { typed+=("${1%$'\n'}"); }
press() { typed+=("<$*>"); }
console() { local n; n=$(<"$t/round"); echo $((n + 1)) >"$t/round"; printf '%b\n' "${rounds[n]:-0\nworks\nshown\n$}"; }
play 'running\nwaits\nhidden\nsome output\n[sudo] password for arch:' 'running\nworks\nshown\nbuilding' '0\nworks\nshown\n$'
t_check "console: the password goes to sudo's question, once" test "${typed[*]:1}" == arch -a "$asked" == 1 -a "$console_rc" == 0 -a ${#surprises[@]} == 0
play 'running\nworks\nshown\n:: Proceed with installation? [Y/n]' 'running\nwaits\nshown\n?? Set it up? [Y/n]' '0\nworks\nshown\n$'
t_check "console: the installer's own question gets Enter, a line that only looks like one nothing" test "${typed[*]:1}" == "<ret>" -a ${#surprises[@]} == 0
play 'running\nwaits\nshown\nrm: remove write-protected file?' 'running\nwaits\nshown\nrm: remove write-protected file?' '1\nworks\nshown\n$'
t_check "console: any other question is a finding" test "${surprises[*]}" == "rm: remove write-protected file?" -a "$console_rc" == 1
play 'running\nwaits\nhidden\nEnter passphrase:' 'running\nwaits\nhidden\nEnter passphrase:' '0\nworks\nshown\n$'
t_check "console: the password goes to nothing but sudo" test "${typed[*]:1}" == y -a "$asked" == 0
eval "$(declare -f real_guest | sed '1s/real_//')"; unset -f sleep type_keys press console

# The shell's log
log='  INFO qml: fine
  WARN quickshell.dbus.objectmanager: Failed to create DBusObjectManagerInterface for "org.bluez" "/" : QDBusError("", "")
  WARN scene: @modules/x.qml[1:2]: TypeError: Cannot read property of null'
t_check "log: a QML error is strange, a known line of the VM's isn't" test "$(strange "$log")" == "$(tail -n 1 <<<"$log")"
t_check "log: another missing file than the first login's is strange" test -n "$(strange '  WARN scene: QML FileView at @a.qml[1:1]: Read of /home/arch/.config/x.json failed: File does not exist.')"
t_check "log: a script that breaks is strange" test -n "$(strange $'Traceback (most recent call last):\nx.sh: line 3: foo: command not found')"
reasons() { awk '/^#/ { why = 1; next } /^$/ { why = 0; next } !why { bad = 1 } END { exit bad }' tools/vm/smoke-allow.txt; }
t_check "log: every allowed line has its reason above it" reasons

# Nexus's pages, from this tree
pages=$(nexus_pages)
t_check "nexus: its pages and their titles are found" bash -c '[[ $(wc -l <<<"$1") -ge 60 ]] && grep -qx $'"'"'panels/taskbar\tPanels'"'"' <<<"$1" && ! grep -q $'"'"'\t?'"'"' <<<"$1"' _ "$pages"

# Pictures: a flat dark one, the same with a pattern on its right half, and with a white box there
python3 -I - "$t" <<'PY'
import sys
W, H = 320, 160
def save(name, at):
    with open(f"{sys.argv[1]}/{name}.ppm", "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (W, H) + b"".join(bytes(at(x, y)) for y in range(H) for x in range(W)))
dark = (20, 20, 30)
save("flat", lambda x, y: dark)
save("drawn", lambda x, y: (200, 200, 200) if x >= W // 2 and x % 8 < 3 else dark)
save("white", lambda x, y: (255, 255, 255) if x >= W // 2 else dark)
PY
sees() { [[ $(screen "${@:2}") == "$1" ]]; }
t_check "picture: the same twice hasn't changed" sees 0.00 changed "$t/flat.ppm" "$t/flat.ppm"
t_check "picture: half of it has" sees 50.00 changed "$t/flat.ppm" "$t/drawn.ppm"
t_check "picture: only the region counts" sees 0.00 changed "$t/flat.ppm" "$t/drawn.ppm" 0,0,0.5,1
t_check "picture: a flat colour has nothing on it, a white one neither" sees 0.00 detail "$t/white.ppm" 0.5,0,1,1
t_check "picture: a drawn region has" sees 100.00 detail "$t/drawn.ppm" 0.5,0,1,1
t_check "picture: a white box is seen" sees 100.00 white "$t/white.ppm" 0.5,0,1,1
t_check "picture: grey stripes aren't one" sees 0.00 white "$t/drawn.ppm"
t_check "picture: it becomes a PNG" bash -c 'python3 -I tools/vm/screen.py png "$1/drawn.ppm" "$1/drawn.png" && head -c 8 "$1/drawn.png" | tail -c 7 | head -c 3 | grep -qx PNG' _ "$t"

# Keys, against a stand-in for QEMU's QMP socket that writes down what is pressed
python3 -I - "$t" <<'PY' &
import json, socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1] + "/qmp"); s.listen(1)
c = s.accept()[0].makefile("rw")
c.write('{"QMP": {}}\n'); c.flush()
with open(sys.argv[1] + "/keys", "w") as out:
    for line in c:
        m = json.loads(line)
        if m["execute"] == "send-key":
            out.write("+".join(k["data"] for k in m["arguments"]["keys"]) + " ")
        c.write('{"event": "X"}\n{"return": {}}\n'); c.flush()
PY
for _ in {1..50}; do [[ -S $t/qmp ]] && break; sleep 0.1; done
screen "$t/qmp" type $'aB/; $\n'; wait $!
t_check "keys: letters, capitals, signs and Enter" test "$(<"$t/keys")" == "a shift+b slash semicolon spc shift+4 ret "

# How it ends: the VM stopped, its disk gone, the exit code
ends() { # ends RC WHAT-IT-SAYS SETUP
  rc=0
  running || start_vm "$vm/disk.qcow2" headless 2 2
  : >"$vm/run.qcow2"; : >"$vm/new.qcow2"; mkdir -p "$vm/snap.x"; : >"$dir/result.txt"
  (monitor() { kill "$(qemu_pid)"; }; trap finish EXIT; trap 'exit 3' INT TERM HUP; sections_left=(panels lock); eval "$3") >"$t/out" 2>&1 || rc=$?
  [[ $rc == "$1" ]] && grep -q -- "$2" "$t/out" && ! running && [[ ! -e $vm/run.qcow2 && ! -e $vm/new.qcow2 && ! -e $vm/snap.x ]]
}
t_check "end: nothing found is 0" ends 0 "1 ok, 0 FAILED" 'ok one; finished=yes'
t_check "end: a finding is 1, and named again" ends 1 "^  FAIL: two (why)" 'ok one; bad two why; finished=yes'
t_check "end: a skipped part is named" ends 0 "^  skipped: three (why)" 'ok one; skipped three why; finished=yes'
t_check "end: Ctrl+C is 3, never a verdict, and says what wasn't run" ends 3 "CUT SHORT.*Not run: panels; lock;" 'ok one; kill -INT $BASHPID; sleep 5'
t_check "end: giving up half way is 3" ends 3 "CUT SHORT" 'die_rc=3; die "the VM is gone"'
exit $fail
