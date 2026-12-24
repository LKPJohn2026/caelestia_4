#!/usr/bin/env bash
# caelestia4: tools/ci/sandbox.sh, where every test runs. Made for real here, also inside another one (C4_SANDBOX_FORCE;
# skipped with a note where user namespaces aren't allowed, as in most containers). Checked: a socket in /tmp and one in
# /run, a server on 127.0.0.1 and a process outside can't be reached; nothing outside the temporary folders can be
# written; no capabilities; what it leaves running ends with it, also when it is stopped; arguments and the exit code go
# through; without unshare the command doesn't run. No real service is named or asked.
# Usage: tools/tests/sandbox/run.sh
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
box=$(cd "$here/../../ci" && pwd)/sandbox.sh
tmp=$(mktemp -d)
server=""
trap '[[ -z $server ]] || kill "$server" 2>/dev/null; rm -rf -- "$tmp"' EXIT
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
check() { local n=$1; shift; if "$@"; then ok "$n"; else bad "$n"; fi; }
in_box() { env C4_SANDBOX_FORCE=1 HOME="$here" "$box" "$@"; }

# Without unshare: not run at all
mkdir "$tmp/bin"
for t in bash id env dirname; do ln -s "$(command -v "$t")" "$tmp/bin/$t"; done
rc=0; out=$(PATH="$tmp/bin" C4_SANDBOX_FORCE=1 "$box" bash -c 'echo ran' 2>&1) || rc=$?
check "no unshare: exit 2, the command isn't run" test "$rc" = 2 -a "${out/ran/}" = "$out"
rc=0; "$box" >/dev/null 2>&1 || rc=$?
check "no command: exit 2" test "$rc" = 2

if ! in_box true 2>/dev/null; then
  echo "NOTE user namespaces aren't allowed here: the sandbox itself isn't checked"
  [[ $fails -eq 0 ]] && echo "sandbox tests: OK (without the sandbox itself)" || echo "sandbox tests: FAILED"
  exit $((fails > 0))
fi

python3 -I - "$tmp" <<'P' &
import os, socket, sys, time
t = sys.argv[1]
u = socket.socket(socket.AF_UNIX); u.bind(t + "/sock"); u.listen()
i = socket.socket(); i.bind(("127.0.0.1", 0)); i.listen()
open(t + "/port.new", "w").write(str(i.getsockname()[1])); os.rename(t + "/port.new", t + "/port")
time.sleep(120)
P
server=$!
for _ in $(seq 200); do [[ -e $tmp/port ]] && break; sleep 0.05; done
port=$(<"$tmp/port")
probe='import socket, sys
s = socket.socket(socket.AF_UNIX) if sys.argv[1] == "u" else socket.socket()
s.settimeout(3)
s.connect(sys.argv[2] if sys.argv[1] == "u" else ("127.0.0.1", int(sys.argv[2])))'
check "(both can be reached from outside)" python3 -I -c "$probe" u "$tmp/sock"
check "(and the server)" python3 -I -c "$probe" i "$port"
no() { ! in_box "$@" >/dev/null 2>&1; }
check "a socket in /tmp can't be reached" no python3 -I -c "$probe" u "$tmp/sock"
check "a server on 127.0.0.1 can't either" no python3 -I -c "$probe" i "$port"
check "a process outside can't be seen or stopped" no kill -0 "$server"
check "/run holds no socket" test "$(in_box find /run -type s 2>/dev/null | wc -l)" = 0
check "the clone can't be written" no touch "$here/written"
check "nor a folder outside" no touch "/var/written-by-sandbox-test"
check "the temporary folders can, and are its own" in_box bash -c 'touch /tmp/a /var/tmp/a /dev/shm/a && [[ $(ls -A /var/tmp) == a ]]'
check "no capabilities" test "$(in_box sed -n 's/^CapEff:\t//p' /proc/self/status)" = 0000000000000000
check "no session left in the environment" test -z "$(DBUS_SESSION_BUS_ADDRESS=x WAYLAND_DISPLAY=x XDG_RUNTIME_DIR=x in_box bash -c 'echo "${DBUS_SESSION_BUS_ADDRESS:-}${WAYLAND_DISPLAY:-}${XDG_RUNTIME_DIR:-}"')"
rc=0; out=$(in_box bash -c 'printf "<%s>" "$@"; exit 7' x "a b" '$HOME' '') || rc=$?
check "arguments and the exit code go through" test "$rc:$out" = '7:<a b><$HOME><>'

# What is left running ends with it: a process that ignores every signal it can, found by a length nothing else sleeps
len=$((100000 + $$ % 90000)).25
in_box bash -c "trap '' TERM INT HUP; (trap '' TERM INT HUP; sleep $len) & sleep 0.3"
check "a process left behind ends with it" test -z "$(pgrep -f "sleep $len")"
for sig in TERM INT HUP KILL; do
  (trap - INT; exec env C4_SANDBOX_FORCE=1 HOME="$here" python3 -I -c 'import os, signal, sys
signal.signal(signal.SIGINT, signal.SIG_DFL); os.execv(sys.argv[1], sys.argv[1:])' "$box" bash -c "trap '' TERM INT HUP; (trap '' TERM INT HUP; sleep $len) & wait; sleep $len") &
  run=$!
  for _ in $(seq 100); do [[ -n $(pgrep -f "^sleep $len") ]] && break; sleep 0.05; done
  there=$(pgrep -f "^sleep $len")
  kill -"$sig" "$run"
  for _ in $(seq 100); do [[ -z $(pgrep -f "^sleep $len") ]] && break; sleep 0.05; done
  check "stopped half way with $sig: nothing is left" test -n "$there" -a -z "$(pgrep -f "^sleep $len")"
  pkill -KILL -f "^sleep $len"
  wait "$run" 2>/dev/null
done

[[ $fails -eq 0 ]] && echo "sandbox tests: OK" || echo "sandbox tests: FAILED"
exit $((fails > 0))
