// caelestia4: unit tests of modules/common/functions/latex.js, run by run.sh with node (offline).
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const shell = process.argv[2];
const L = {};
vm.createContext(L);
vm.runInContext(fs.readFileSync(path.join(shell, "modules/common/functions/latex.js"), "utf8").replace(/^\.pragma library\s*$/m, ""), L);

let failed = 0;
function check(ok, what) {
    if (!ok) failed++;
    console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
}
function maths(text, ...want) {
    const got = L.mathsIn(text);
    check(JSON.stringify(got) === JSON.stringify(want), `${JSON.stringify(text)} -> ${JSON.stringify(got)}`);
}

// Money
maths("free tier available; paid: $0.75 / $3.75 per 1M input / output tokens");
maths("between $5 and $10");
maths("$5-$10");
maths("$5–$10, or US$5/US$10");
maths("it was $30 (now $20)");
maths("it costs $5 and 10$ more");
maths("$1,000.50 or more, up to 2,000$");
maths("\\$5 and \\$10$");
maths("just one $ here");
// Shell
maths("$HOME and $PATH");
maths("$HOME/$USER");
maths("run `echo $HOME$` or ``a ` $x$ b``");
maths("$$");
// Maths
maths("so $x$ is", "$x$");
maths("$x$, $y$ and ($z$).", "$x$", "$y$", "$z$");
maths("$E = mc^2$", "$E = mc^2$");
maths("$2 + 2 = 4$", "$2 + 2 = 4$");
maths("$3x$ and $5\\%$", "$3x$", "$5\\%$");
maths("the $n$th of the $k$s", "$n$", "$k$");
maths("值$x$是, giá trị là $y$.", "$x$", "$y$");
maths("$a \\$ b$", "$a \\$ b$");
maths("$a\nb$", "$a\nb$");
maths("$a\n\nb$");
maths("$$\\int_0^1 x\\,dx$$ then \\[a+b\\] and \\(c\\)", "$$\\int_0^1 x\\,dx$$", "\\[a+b\\]", "\\(c\\)");
maths("it costs $5, and $x$ is unknown", "$x$");
maths("an open ` and $x$", "$x$");
// What isn't text, and what never closes
maths("");
check(L.mathsIn(undefined).length === 0, "undefined");
L.mathsIn("$a ".repeat(20000) + "`".repeat(3) + "\\[".repeat(20000));
const cpu = process.cpuUsage();
check((cpu.user + cpu.system) / 1e6 < 5, "a long reply that opens and never closes is read in reasonable time");

// The shell's own texts: none of them has maths
const own = JSON.parse(fs.readFileSync(path.join(shell, "translations/vi_VN.json"), "utf8"));
let texts = Object.keys(own);
for (const f of fs.readdirSync(path.join(shell, "translations")).filter(f => f.endsWith(".json")))
    texts = texts.concat(Object.values(JSON.parse(fs.readFileSync(path.join(shell, "translations", f), "utf8"))));
texts = texts.filter(t => typeof t === "string" && t.includes("$"));
const wrong = texts.filter(t => L.mathsIn(t).length > 0);
check(texts.length > 0 && wrong.length === 0, `${texts.length} texts of the shell with a dollar sign, none taken for maths ${wrong.join(" | ")}`);
const block = fs.readFileSync(path.join(shell, "modules/caelestia/assistant/aiChat/MessageTextBlock.qml"), "utf8");
check(/for \(const expression of Latex\.mathsIn\(segmentContent\)\)/.test(block), "the assistant's messages use it");

console.log(failed === 0 ? "latex-maths tests: OK" : `latex-maths tests: ${failed} FAILED`);
process.exit(failed === 0 ? 0 : 1);
