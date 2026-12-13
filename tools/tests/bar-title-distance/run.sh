#!/usr/bin/env bash
# caelestia4: the bar's active-window title swaps without the fade when it changes by two edits or fewer (upstream
# 1e44367c). Runs ActiveWindow.qml's levenshteinGreaterThan under node (type annotations stripped) against a plain
# full Levenshtein on fixed and random strings, then checks the wiring: the opacity Behavior follows
# animateTitleChange, a title change sets it, and a later event-loop pass sets it back to true (so turning
# bar.activeWindow.showTitle on or off fades, whatever order the bindings are notified in).
# Nothing runs the shell. Usage: tools/tests/bar-title-distance/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
command -v node >/dev/null || { echo "skip: node is not installed"; exit 0; }
node - dots/.config/quickshell/ii/modules/caelestia/bar/components/ActiveWindow.qml <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
let fail = 0;
const check = (cond, msg) => { console.log(`${cond ? "ok" : "FAIL"}: ${msg}`); if (!cond) fail = 1; };

const m = src.match(/\n    function levenshteinGreaterThan\(first: string, second: string, threshold: int\): bool \{\n[\s\S]*?\n    \}\n/);
check(m, "levenshteinGreaterThan is in ActiveWindow.qml");
if (!m) process.exit(1);
const fn = new Function(`return (${m[0].trim().replace(/\(first: string, second: string, threshold: int\): bool/, "(first, second, threshold)")});`)();

function lev(a, b) {
  const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)]);
  for (let j = 1; j <= b.length; j++) d[0][j] = j;
  for (let i = 1; i <= a.length; i++)
    for (let j = 1; j <= b.length; j++)
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
  return d[a.length][b.length];
}

check(fn("Downloading 41%", "Downloading 42%", 2) === false, "a progress tick is not over two edits");
check(fn("(3) Inbox - Mail", "(12) Inbox - Mail", 2) === false, "an unread counter going to two digits is not over two");
check(fn("Firefox", "kitty", 2) === true, "a different window is over two edits");
check(fn("", "", 2) === false && fn("", "abc", 2) === true && fn("ab", "", 2) === false, "empty strings");

let seed = 7, mismatches = 0;
const rnd = n => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n; };
const word = () => Array.from({ length: rnd(9) }, () => "abc"[rnd(3)]).join("");
for (let k = 0; k < 5000; k++) {
  const a = word(), b = word(), t = rnd(4);
  if (fn(a, b, t) !== (lev(a, b) > t)) mismatches++;
}
check(mismatches === 0, `matches a full Levenshtein on 5000 random pairs (${mismatches} mismatches)`);

check(/Behavior on opacity \{\s*enabled: root\.animateTitleChange/.test(src), "the title's opacity Behavior follows animateTitleChange");
check(/onTextChanged: \{[\s\S]*?root\.animateTitleChange = !root\.Config\.bar\.activeWindow\.showTitle \|\| root\.levenshteinGreaterThan\(root\.current\.text, elidedText, 2\);/.test(src),
      "a title change sets animateTitleChange from the distance");
check(/root\.current = next;\s*\n\s*if \(!root\.animateTitleChange\)\s*\n\s*Qt\.callLater\(\(\) => root\.animateTitleChange = true\);/.test(src),
      "a swap without the fade sets animateTitleChange back to true on the next pass");
check(!/onShowTitleChanged/.test(src), "no reliance on the order of showTitle notifications");
check(!src.includes("??="), "no ??= in ActiveWindow.qml");
process.exit(fail);
JS
