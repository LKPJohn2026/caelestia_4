#!/usr/bin/env bash
# Manual only. A fresh disposable VM login with no desktop or shell unit.
# Run with CAELESTIA4_DISPOSABLE_VM=review-workers. Never used by run.sh.
set -euo pipefail
refuse() { echo "Requires an explicitly opted-in, empty disposable VM login" >&2; exit 2; }
[[ ${CAELESTIA4_DISPOSABLE_VM:-} == review-workers && ${CI:-} == "" && $EUID != 0 ]] || refuse
/usr/bin/systemd-detect-virt --vm --quiet || refuse
if /usr/bin/systemd-detect-virt --container --quiet; then refuse; fi
[[ ${XDG_RUNTIME_DIR:-} == "/run/user/$UID" && -S $XDG_RUNTIME_DIR/bus && -z ${WAYLAND_DISPLAY:-} && -z ${DISPLAY:-} ]] || refuse
umask 077
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp"/{home,run,bin}
ln -s "$XDG_RUNTIME_DIR/bus" "$tmp/run/bus"
ln -s "$XDG_RUNTIME_DIR/systemd" "$tmp/run/systemd"
for stub in notify-send ydotool voxtype; do ln -s /usr/bin/false "$tmp/bin/$stub"; done
# These two VM-only proxies are the deliberate boundary to the guest manager.
for proxy in systemctl systemd-run; do
    cat > "$tmp/bin/$proxy" <<'EOF'
#!/bin/sh
/usr/bin/systemd-detect-virt --vm --quiet || exit 2
[ "$1" = --user ] || exit 2
exec "/usr/bin/${0##*/}" "$@"
EOF
    chmod 700 "$tmp/bin/$proxy"
done
here=$(cd "$(dirname "$0")/../../.." && pwd)
cp "$here/dots/.config/quickshell/ii/scripts/caelestia4/"{team-workers.py,agent-panic.py} "$tmp/"
cat > "$tmp/driver.py" <<'PY'
import json, os, pathlib, subprocess, sys
base = pathlib.Path(__file__).parent
worker = [sys.executable, "-I", str(base/"team-workers.py")]
owner = os.urandom(16).hex()
subprocess.run(worker+["startup", owner], check=True)
p = subprocess.Popen(worker+["launch", owner, "initial", "a1", "a2"], stdout=subprocess.PIPE)
assert json.loads(p.stdout.readline())["ready"]
state = base/"run/caelestia4-temp/team/state.json"
runs = json.loads(state.read_text())["runs"]
assert len(runs) == 2
for r in runs:
    assert pathlib.Path(f"/proc/{r['pid']}/cgroup").read_text().strip() == "0::"+r["cgroup"]
subprocess.run([sys.executable, "-I", str(base/"agent-panic.py")], check=True, timeout=8)
p.wait(timeout=8)
assert not json.loads(state.read_text())["runs"]
assert all(not pathlib.Path("/sys/fs/cgroup"+r["cgroup"]).exists() for r in runs)
print("PASS guest pipe handshake, membership and standalone stop")
PY
guest=(env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run")
unit=caelestia4-shell.service
[[ $("${guest[@]}" systemctl --user show "$unit" -p LoadState --value) == not-found ]] || refuse
left=$("${guest[@]}" systemctl --user list-units --all --no-legend 'caelestia4-review*') || refuse
[[ -z $left ]] || refuse
"${guest[@]}" systemd-run --user --pipe --wait --collect --unit="$unit" --property=RuntimeMaxSec=40s \
    /usr/bin/env -i PATH="$tmp/bin:/usr/bin:/bin" HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" \
    /usr/bin/python3 -I "$tmp/driver.py"
