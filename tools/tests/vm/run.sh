#!/usr/bin/env bash
# caelestia4: tools/vm/vm.sh without a VM: the snapshot --dev ships, the cloud-init seed, the QEMU command line (a stub
# QEMU that only records it), ssh's options (a stub ssh), a VM that can't be made, memtest's options, and the smoke test's
# cases (smoke-cases.sh). Everything in a temp dir; the real cache and state folders aren't touched.
# shellcheck disable=SC2034,SC2154  # vm.sh's variables: it is sourced below, which shellcheck doesn't follow
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
t=$(mktemp -d)
trap 'kill "$(cat "$t"/state/caelestia4/vm/test/qemu.pid 2>/dev/null)" 2>/dev/null; rm -rf "$t"' EXIT
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }
check() { if "${@:2}"; then ok "$1"; else bad "$1"; fi; }

export XDG_CACHE_HOME=$t/cache XDG_STATE_HOME=$t/state GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

# A stub QEMU: its arguments to a file, its pid to -pidfile, then it stays (its command line has the VM's name)
cat >"$t/qemu" <<'STUB'
#!/usr/bin/env bash
case " $* " in
  *" -device help "*) echo 'name "virtio-vga", bus PCI'; echo 'name "virtio-vga-gl", bus PCI'; exit 0 ;;
  *" -display help "*) printf 'none\ngtk\n'; exit 0 ;;
esac
printf '%s\n' "$@" >"$C4VM_STUB_ARGS"
while [[ $# -gt 0 ]]; do [[ $1 == -pidfile ]] && echo $$ >"$2"; shift; done
sleep 30
STUB
chmod +x "$t/qemu"
export C4VM_QEMU=$t/qemu C4VM_STUB_ARGS=$t/args

check "a bad --name is refused" bash -c '! tools/vm/vm.sh --name "../x" status >/dev/null 2>&1'
check "status without a VM" bash -c 'tools/vm/vm.sh --name test status | grep -q "no VM"'
check "run without an install is refused" bash -c 'mkdir -p "$XDG_STATE_HOME/caelestia4/vm/test"; ! tools/vm/vm.sh --name test run --headless >/dev/null 2>&1'
check "memtest: a block that doesn't exist is refused, exit 2" bash -c 'tools/vm/vm.sh --name test memtest --blocks drawers,drawer >/dev/null 2>"$1"; [[ $? == 2 ]] && grep -q "no block .drawer." "$1"' _ "$t/err"
check "memtest: --cycles has to be a number" bash -c 'tools/vm/vm.sh --name test memtest --cycles many >/dev/null 2>&1; [[ $? == 2 ]]'
check "memtest: an option without its value is exit 2" bash -c 'for o in --cycles --settle --blocks --net; do tools/vm/vm.sh --name test memtest $o >/dev/null 2>"$1"; [[ $? == 2 ]] && grep -q "needs a value" "$1" || exit 1; done' _ "$t/err"
check "memtest: --settle with a leading zero is refused" bash -c 'tools/vm/vm.sh --name test memtest --settle 08 >/dev/null 2>&1; [[ $? == 2 ]]'
check "report: no folder is exit 2" bash -c 'tools/vm/vm.sh --name test report >/dev/null 2>&1; [[ $? == 2 ]]'

# shellcheck source=tools/vm/vm.sh
set -- --name test
. tools/vm/vm.sh
set +e

# The snapshot: HEAD's files with the working tree's changes, untracked files, without ignored and deleted ones, and
# of the repo's history only HEAD's (no other branch, no dropped stash)
src=$t/src
git init -q "$src"
(cd "$src" && echo ignored.txt >.gitignore && echo one >a && echo two >b && echo three >old && echo four >gone &&
  git add -A && git commit -qm init &&
  git checkout -qb other && echo else >o && git add o && git commit -qm other && git checkout -q - &&
  echo stashed >a && git stash -q && git rev-parse 'stash@{0}:a' >"$t/stash-blob" && git stash drop -q &&
  echo changed >a && rm b && echo new >c && echo secret >ignored.txt &&
  git mv old moved && git rm -q gone)
before=$(git -C "$src" status --porcelain)
repo=$src
# (as vm.sh runs it: a failing command inside ends it)
(set -euo pipefail; snapshot "$t/snap")
check "snapshot: it ends well under errexit, with a tracked file deleted" test $? -eq 0
check "snapshot: the dropped stash was made" git -C "$src" cat-file -e "$(cat "$t/stash-blob")"
only_head() {
  ! git -C "$t/snap" cat-file -e "$(cat "$t/stash-blob")" 2>/dev/null && [[ -z $(git -C "$t/snap" remote) ]] &&
    [[ $(git -C "$t/snap" for-each-ref | wc -l) == 1 && ! -e $t/snap/o ]]
}
check "snapshot: no dropped stash, no other branch, no remote" only_head
check "snapshot: an uncommitted change is in" grep -qx changed "$t/snap/a"
check "snapshot: an untracked file is in" test -f "$t/snap/c"
check "snapshot: a deleted file is out" test ! -e "$t/snap/b"
check "snapshot: a moved file is in once, a staged removal is out" test -f "$t/snap/moved" -a ! -e "$t/snap/old" -a ! -e "$t/snap/gone"
check "snapshot: an ignored file is out" test ! -e "$t/snap/ignored.txt"
check "snapshot: it is a git repo with HEAD" git -C "$t/snap" cat-file -e HEAD
check "snapshot: the source is untouched" test "$before" == "$(git -C "$src" status --porcelain)"

# The seed's user-data
mkdir -p "$vm"
echo "ssh-ed25519 AAAATEST c4vm-test" >"$vm/id_ed25519.pub"
if command -v mformat >/dev/null && command -v mcopy >/dev/null; then
  make_seed
  mcopy -i "$vm/seed.img" ::user-data "$t/user-data"
  check "seed: user-data is a cloud-config" bash -c 'head -n 1 "$1" | grep -qx "#cloud-config"' _ "$t/user-data"
  check "seed: the key is in, no placeholder left" bash -c 'grep -q "AAAATEST" "$1" && ! grep -q "@[A-Z_]*@" "$1"' _ "$t/user-data"
  check "seed: its label is CIDATA" bash -c 'mdir -i "$1" :: | grep -qi "CIDATA"' _ "$vm/seed.img"
else
  echo "skipped: the seed (no mtools here)"
  : >"$vm/seed.img"
fi

# ssh into the guest: nothing of the user's ssh setup
mkdir -p "$t/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s"\n' "$t/ssh-args" >"$t/bin/ssh"
printf '#!/bin/sh\nexit 1\n' >"$t/bin/qemu-img"
chmod +x "$t/bin/ssh" "$t/bin/qemu-img"
echo 2222 >"$vm/ssh.port"
(PATH=$t/bin:$PATH gssh true)
ssh_opts() { local o; for o in "$@"; do grep -qx -- "$o" "$t/ssh-args" || return 1; done; }
check "ssh: no config file, no agent, this VM's key only, nothing forwarded" ssh_opts -F /dev/null IdentitiesOnly=yes \
  IdentityAgent=none ForwardAgent=no ForwardX11=no ControlMaster=no "$vm/id_ed25519" 2222

# A VM that can't be made (a qemu-img that fails) leaves no folder; a half-made one can be removed
mkdir -p "$cache" && : >"$image"
(PATH=$t/bin:$PATH name=half vm=$state/half && create_vm) >/dev/null 2>&1
check "create: a failure is reported and leaves no folder" test $? -ne 0 -a ! -e "$state/half"
mkdir -p "$state/half" && : >"$state/half/lock"
(name=half vm=$state/half && cmd_destroy --cache) >/dev/null 2>&1
check "destroy --cache: refused while another VM uses the image" test $? -ne 0 -a -f "$image" -a -d "$state/half"
(name=half vm=$state/half && cmd_destroy) >/dev/null 2>&1
check "destroy: a half-made VM is removed" test ! -e "$state/half"

# The memory test's numbers
quick_fits() { [[ $(mt_minutes 2 8 10 240 idle drawers panels nexus-window nexus-pages wallpaper wallpaper-picker notifications clipboard windows theme final-idle) -lt 50 ]]; }
check "memtest: --quick is estimated at well under an hour" quick_fits
check "memtest: the estimate follows the blocks and the cycles" test "$(mt_minutes 3 40 20 600 drawers)" -eq 32
theme_rule() { [[ $(theme_cycles 20) == 10 && $(theme_cycles 8) == 6 && $(theme_cycles 4) == 4 ]]; }
check "memtest: theme gets half the cycles, 6 at least when asked for" theme_rule
check "memtest: scenario.sh has the same theme rule" grep -qF '((n < 6)) && n=$((cycles < 6 ? cycles : 6))' tools/vm/guest/memtest/scenario.sh

# The QEMU command line
args() { tr '\n' ' ' <"$t/args"; }
start_vm "$vm/disk.qcow2" headless 4 8 install
check "qemu: the VM counts as running" running
check "qemu: ssh is forwarded on the host's loopback only" bash -c 'grep -q "hostfwd=tcp:127.0.0.1:[0-9]*-:22" "$1" && ! grep -q "hostfwd=tcp::" "$1"' _ "$t/args"
check "qemu: headless has no window and no GL" bash -c 'a=$(tr "\n" " " <"$1"); [[ $a == *"-display none"* && $a != *gl=on* ]]' _ "$t/args"
check "qemu: no memory balloon" bash -c '! grep -q balloon "$1"' _ "$t/args"
check "qemu: the install's disk cache, and no shared folder" bash -c 'grep -q "cache=unsafe" "$1" && ! grep -q -e virtfs -e virtiofs "$1"' _ "$t/args"
second() { ! (start_vm "$vm/disk.qcow2" headless 4 8) >/dev/null 2>&1; }
check "qemu: a second start is refused" second
kill "$(qemu_pid)" 2>/dev/null
sleep 0.3
stopped() { ! running; }
check "qemu: stopped" stopped
start_vm "$vm/disk.qcow2" window 4 8
check "qemu: a window is drawn by the CPU unless asked otherwise" bash -c 'a=$(tr "\n" " " <"$1"); [[ $a == *"-device virtio-vga,"* && $a == *gl=off* && $2 == soft ]]' _ "$t/args" "$gpu_used"
kill "$(qemu_pid)" 2>/dev/null
sleep 0.3
net=off gpu=virgl
start_vm "$vm/disk.qcow2" window 4 8
check "qemu: --net off restricts the guest" grep -q "restrict=on" "$t/args"
check "qemu: virgl asks for GL, and only then" bash -c 'grep -q "virtio-vga-gl" "$1" && grep -q "gl=on" "$1" && ! grep -q "cache=unsafe" "$1"' _ "$t/args"
kill "$(qemu_pid)" 2>/dev/null

# The smoke test's own cases, as a script of their own: it sources another file with another VM's name
sleep 0.3
bash tools/tests/vm/smoke-cases.sh "$t" || fail=1

for f in tools/vm/guest/*.sh tools/vm/guest/memtest/*.sh tools/vm/guest/smoke/*.sh; do bash -n "$f" || bad "$f doesn't parse"; done
[[ $fail -eq 0 ]] && echo "vm tests: OK" || echo "vm tests: FAILED"
exit $fail
