#!/usr/bin/env bash
# caelestia4: tests for the window animation styles (dots/.config/hypr/hyprland/animations.lua) and the way a new style
# reaches Hyprland (modules/caelestia/adapters/WindowAnimations.qml). The Lua runs with a stand-in `hl` that takes only
# what Hyprland takes, on a made-up home: the standard look is today's to the letter, every style is valid, switching
# leaves nothing behind, a missing or broken config.json is the standard look, your own animations win, and Nexus offers
# exactly these styles. The QML's handler runs in node with a made-up Hypr. Nothing is animated or waited for, and never
# hyprctl. Without lua or node it's skipped with a note (CI=true: a failure).
# Usage: tools/tests/hypr-animations/run.sh (from the repo root)
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
lua=$(command -v lua5.4 || command -v lua || true)
node=$(command -v node || true)
if [[ -z $lua || -z $node ]]; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: lua or node is not installed"; exit 1; fi
  echo "skip: lua or node is not installed"; echo "hypr-animations tests: OK"; exit 0
fi
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-hypr-animations.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/.config/illogical-impulse"
ii=dots/.config/quickshell/ii
fail=0
env -i PATH="$PATH" HOME="$T" "$lua" tools/tests/hypr-animations/styles.lua dots/.config/hypr \
  "$ii/scripts/caelestia4/settings-catalogue.json" || fail=1
"$node" - "$ii/modules/caelestia/adapters/WindowAnimations.qml" "$ii/modules/caelestia/adapters/Hypr.qml" \
  "$ii/modules/caelestia/ServiceLoader.qml" <<'JS' || fail=1
const fs = require("fs");
const [qml, hypr, loader] = process.argv.slice(2).map(f => fs.readFileSync(f, "utf8"));
let fail = 0;
const check = (cond, msg) => { console.log(`${cond ? "ok" : "FAIL"}: ${msg}`); if (!cond) fail = 1; };
const body = (src, re) => (src.match(re) ?? [])[1] ?? "throw new Error('not found')";

const luaString = new Function("value", body(hypr, /\n    function luaString\(value: string\): string \{\n([\s\S]*?)\n    \}\n/));
const changed = new Function("s", "Hypr", `with (s) {${body(qml, /\n    onStyleChanged: \{\n([\s\S]*?)\n    \}\n/)}}`);
const messages = [], s = { style: "", sent: "" };
const pick = style => { s.style = style; changed(s, { luaString, extras: { message: m => messages.push(m) } }); };
pick("");
pick("gentle");
check(messages.length === 0, "the style the shell starts with isn't sent: Hyprland read it from the file");
pick("bounce");
check(messages.length === 1 && messages[0] === 'eval require("hyprland.animations").apply("bounce")', "a new style is sent once");
pick("");
pick("bounce");
check(messages.length === 1, "nothing is sent while the settings can't be read, nor for the same style again");
pick('x") os.exit() --');
check(messages[1] === 'eval require("hyprland.animations").apply("x\\034) os.exit() --")', "a name edited by hand stays a text");
check(/readonly property string style: E4C\.Config\.ready \? E4C\.Config\.options\.caelestia\.windowAnimations\.style : ""/.test(qml),
  "it follows the setting, once the settings are read");
check(/\n        WindowAnimations;/.test(loader), "the shell loads it at start");
process.exit(fail);
JS
if ((fail)); then echo "hypr-animations tests: FAILED"; exit 1; fi
echo "hypr-animations tests: OK"
