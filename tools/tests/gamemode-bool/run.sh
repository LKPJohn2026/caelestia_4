#!/usr/bin/env bash
# caelestia4: game mode reads animations:enabled as off when it's 0 (older Hyprland) or false (0.57's descriptions
# give bool options as JSON bools), and as on for 1 or true. Static check plus isOff run under node; nothing runs the
# shell. Usage: tools/tests/gamemode-bool/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
command -v node >/dev/null || { echo "skip: node is not installed"; exit 0; }
node - dots/.config/quickshell/ii/modules/caelestia/adapters/GameMode.qml <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
let fail = 0;
const check = (cond, msg) => { console.log(`${cond ? "ok" : "FAIL"}: ${msg}`); if (!cond) fail = 1; };
const m = src.match(/function isOff\(value: var\): bool \{([\s\S]*?)\n    \}/);
check(m, "GameMode has isOff");
if (!m) process.exit(1);
const isOff = new Function("value", m[1]);
check(isOff(0) && isOff(false), "0 and false are off");
check(!isOff(1) && !isOff(true) && !isOff(undefined), "1, true and not-read-yet are on");
check(/property bool enabled: root\.isOff\(Hypr\.options\["animations:enabled"\]\)/.test(src), "game mode's state goes through isOff");
check(!/Hypr\.options\[[^\]]*\]\s*[!=]==?\s*\d/.test(src), "no Hypr.options value compared to a bare number");
process.exit(fail);
JS
