#!/usr/bin/env bash
# caelestia4: every nmcli command process the Nmcli adapter creates is destroyed when it ends, and before its
# callback runs, so a throwing callback cannot leak it (upstream 6e6577dd). The processes are parented to the
# singleton, so one left alive lives until the shell restarts. Static check, no nmcli runs: CommandProcess's
# onExited calls processFinished() and proc.destroy() ahead of the callback, executeCommand no longer destroys
# it a second time, and physicalCheckProc still destroys its process before its callback.
# Usage: tools/tests/nmcli-proc-destroy/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
python3 -I - dots/.config/quickshell/ii/modules/caelestia/adapters/Nmcli.qml <<'PY'
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
fail = 0

def check(cond, msg):
    global fail
    if cond:
        print(f"ok: {msg}")
    else:
        print(f"FAIL: {path}: {msg}")
        fail = 1

m = re.search(r"component CommandProcess: Process \{(.*?)\n    component ", text, re.S)
check(m is not None, "CommandProcess component found")
if m:
    body = m.group(1)
    exited = body[body.find("onExited"):]
    d, f, c = exited.find("proc.destroy()"), exited.find("processFinished()"), exited.find("callback({")
    check(0 <= f < d < c, "CommandProcess emits processFinished and destroys itself before the callback")
    check(exited.count("processFinished()") == 1, "CommandProcess emits processFinished once")

m = re.search(r"function executeCommand\(.*?\n    \}\n", text, re.S)
check(m is not None and "destroy()" not in m.group(0), "executeCommand leaves the destroy to the process")

m = re.search(r"id: physicalCheckProc(.*?)\n    \}\n", text, re.S)
if m:
    body = m.group(1)
    d, c = body.find("proc.destroy()"), body.find("callback?.(result)")
    check(0 <= d < c, "physicalCheckProc destroys its process before the callback")
else:
    check(False, "physicalCheckProc component found")

sys.exit(fail)
PY
