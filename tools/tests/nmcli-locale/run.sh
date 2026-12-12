#!/usr/bin/env bash
# caelestia4: the nmcli and VPN processes whose output the shell parses run in the C locale, LANGUAGE included
# (upstream 284d111f). gettext reads LANGUAGE before LC_ALL/LANG, so a session with LANGUAGE set (the owner's is
# Vietnamese) could hand the parsers translated states. Static check, no nmcli runs: every environment block in
# adapters/Nmcli.qml and adapters/VPN.qml sets LANG, LC_ALL and LANGUAGE to C.UTF-8, and the three known blocks
# (Nmcli's monitor and command processes, VPN's status process) are still there.
# Usage: tools/tests/nmcli-locale/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
A=dots/.config/quickshell/ii/modules/caelestia/adapters
python3 -I - "$A/Nmcli.qml" 2 "$A/VPN.qml" 1 <<'PY'
import re, sys
fail = 0
args = sys.argv[1:]
for path, want in zip(args[::2], args[1::2]):
    text = open(path, encoding="utf-8").read()
    blocks = re.findall(r"environment:\s*\(\{(.*?)\}\)", text, re.S)
    if len(blocks) != int(want):
        print(f"FAIL: {path}: {len(blocks)} environment blocks, expected {want}")
        fail = 1
    for i, block in enumerate(blocks, 1):
        for var in ("LANG", "LC_ALL", "LANGUAGE"):
            if not re.search(rf'^\s*{var}:\s*"C\.UTF-8"', block, re.M):
                print(f"FAIL: {path}: environment block {i} does not set {var} to C.UTF-8")
                fail = 1
    if not fail:
        print(f"ok: {path}: {len(blocks)} environment blocks in the C locale, LANGUAGE included")
sys.exit(fail)
PY
