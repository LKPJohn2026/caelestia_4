#!/usr/bin/env node
// caelestia4: tests for services/ai/ollama.js (which local models can call tools, and the context a loaded one runs
// with) and for scripts/ai/show-installed-ollama-models.sh, run against stub `curl` and `ollama` commands: nothing
// here talks to a real server.
// Usage: tools/tests/ai-tools/run.sh
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("assert");
const { spawnSync } = require("child_process");
const II = path.join(__dirname, "../../../dots/.config/quickshell/ii");
const whole = fs.readFileSync(path.join(II, "services/ai/ollama.js"), "utf8");
const O = new Function(whole.replace(/^\.pragma library\s*/, "") + "\nreturn { modelList, cloudName, hasTools, contextLength, smallForTools, MIN_TOOL_CONTEXT };")();
let n = 0;
const ok = name => { n++; console.log(`ok: ${name}`); };

{
    const api = JSON.stringify([{ name: "qwen3.5:2b", capabilities: ["completion", "vision", "tools", "thinking"] },
                                { name: "lmstudio/old-model:latest", capabilities: ["completion"] },
                                { name: "gemma:2b", capabilities: null }]);
    assert.deepStrictEqual(O.modelList(api), [
        { name: "qwen3.5:2b", capabilities: ["completion", "vision", "tools", "thinking"] },
        { name: "lmstudio/old-model:latest", capabilities: ["completion"] },
        { name: "gemma:2b", capabilities: null }]);
    // the `ollama` command's plain names: what they can do is not known
    assert.deepStrictEqual(O.modelList('["llama3:8b","phi4:latest"]'), [{ name: "llama3:8b", capabilities: null }, { name: "phi4:latest", capabilities: null }]);
    assert.deepStrictEqual(O.modelList("[]"), []);
    // what can't be read, names that are not model names, and repeats are dropped
    for (const bad of ["", "{", "null", "{}", '"x"', "5", undefined, null]) assert.deepStrictEqual(O.modelList(bad), [], String(bad));
    assert.deepStrictEqual(O.modelList(JSON.stringify(["ok:1", "", "a b", "x\ny", "$(id)", "../x", "`id`", "n".repeat(300), 5, null, {}, { name: 7 },
                                                       { name: "ok:1", capabilities: ["tools"] }, { name: "two", capabilities: ["tools", 5, null] }])),
                           [{ name: "ok:1", capabilities: null }, { name: "two", capabilities: ["tools"] }]);
    // tools only when the server says so
    assert.strictEqual(O.hasTools(["completion", "tools"]), true);
    // as a QML var property gives the list back: array-like, not an array
    assert.strictEqual(O.hasTools({ 0: "completion", 1: "tools", length: 2 }), true);
    assert.strictEqual(O.hasTools({ 0: "completion", length: 1 }), false);
    for (const no of [null, undefined, [], ["completion"], "tools", { tools: true }, ["Tools"]]) assert.strictEqual(O.hasTools(no), false, JSON.stringify(no));
    // one the server passes on to another machine: it says so, or the tag does
    assert.deepStrictEqual(O.modelList(JSON.stringify([{ name: "a:1b", cloud: true }, { name: "b:1b", cloud: false }, { name: "c:1b", cloud: "yes" }, "gpt-oss:120b-cloud"])),
        [{ name: "a:1b", capabilities: null, cloud: true }, { name: "b:1b", capabilities: null }, { name: "c:1b", capabilities: null },
         { name: "gpt-oss:120b-cloud", capabilities: null, cloud: true }]);
    assert.deepStrictEqual(["glm:cloud", "x/y:120b-cloud", "Z:CLOUD", "cloud", "cloud:8b", "my-cloud:latest", "x:cloudy", "x:1b-cloud-q4", undefined].map(O.cloudName),
        [true, true, true, false, false, false, false, false, false]);
    ok("the model list: capabilities from the server, unknown is no tools");
}

{
    const ps = JSON.stringify({ models: [{ name: "qwen3.5:2b", model: "qwen3.5:2b", context_length: 4096 },
                                         { name: "big:latest", model: "big:latest", context_length: 32768 },
                                         { name: "odd:latest", context_length: "4096" }, null, 5] });
    assert.strictEqual(O.contextLength(ps, "qwen3.5:2b"), 4096);
    assert.strictEqual(O.contextLength(ps, "big:latest"), 32768);
    assert.strictEqual(O.contextLength(ps, "not-loaded:1"), -1);
    assert.strictEqual(O.contextLength(ps, "odd:latest"), -1);
    for (const bad of ["", "{", "[]", "null", '{"models": 5}', '{"models": []}', undefined]) assert.strictEqual(O.contextLength(bad, "qwen3.5:2b"), -1, String(bad));
    assert.strictEqual(O.MIN_TOOL_CONTEXT, 8192);
    assert.deepStrictEqual([4096, 8191, 8192, 32768, -1, 0, NaN, "4096", undefined].map(O.smallForTools), [true, true, false, false, false, false, false, false, false]);
    ok("the context of a loaded model: small under 8192 tokens, unknown is not small");
}

{
    // The listing script against stubs. curl answers /api/tags and /api/show from files; ollama prints a list
    const T = fs.mkdtempSync(path.join(os.tmpdir(), "ai-ollama-"));
    try {
        // PATH holds only the stubs and the few tools the script needs, so a real ollama or curl is never reached
        const bin = path.join(T, "bin"), tools = path.join(T, "tools");
        fs.mkdirSync(bin);
        fs.mkdirSync(tools);
        const which = name => spawnSync("bash", ["-c", `command -v ${name}`], { env: { PATH: "/usr/bin:/bin" }, encoding: "utf8" }).stdout.trim();
        for (const tool of ["bash", "jq", "tail", "awk", "cat"])
            if (which(tool)) fs.symlinkSync(which(tool), path.join(tools, tool));
        fs.writeFileSync(path.join(bin, "curl"), `#!/usr/bin/env bash
printf '%s\\n' "$*" >> "${T}/curl.log"
for a in "$@"; do case "$a" in
  */api/tags) [ -f "${T}/tags.json" ] && cat "${T}/tags.json" && exit 0; exit 7 ;;
  */api/show) [ -f "${T}/show.json" ] && cat "${T}/show.json" && exit 0; exit 22 ;;
esac; done
exit 2
`, { mode: 0o755 });
        fs.writeFileSync(path.join(bin, "ollama"), `#!/usr/bin/env bash
[ "$1" = list ] || exit 1
printf 'NAME ID SIZE MODIFIED\\nllama3:8b abc 4.7GB today\\nphi4:latest def 9GB today\\n'
`, { mode: 0o755 });
        const script = path.join(II, "scripts/ai/show-installed-ollama-models.sh");
        const run = () => {
            const r = spawnSync(path.join(tools, "bash"), [script], { env: { PATH: `${bin}:${tools}`, HOME: T }, encoding: "utf8" });
            assert.strictEqual(r.status, 0, r.stderr);
            assert.strictEqual(r.stdout.trim().split("\n").length, 1, "the list is not one line: " + r.stdout);
            return O.modelList(r.stdout);
        };
        const haveJq = fs.existsSync(path.join(tools, "jq"));
        // no server: the command's names, nothing known about tools
        assert.deepStrictEqual(run(), [{ name: "llama3:8b", capabilities: null }, { name: "phi4:latest", capabilities: null }]);
        if (haveJq) {
            // the server's list with capabilities: one request, no ollama command
            fs.writeFileSync(path.join(T, "tags.json"), JSON.stringify({ models: [
                { name: "qwen3.5:2b", details: { context_length: 262144 }, capabilities: ["completion", "tools"] },
                { name: "plain:1b", capabilities: ["completion"] }, { nome: "junk" },
                { name: "far:1", capabilities: ["completion"], remote_model: "far:1", remote_host: "https://ollama.com:443" },
                { name: "near:1", capabilities: ["completion"], remote_host: "" }] }));
            fs.writeFileSync(path.join(T, "curl.log"), "");
            assert.deepStrictEqual(run(), [{ name: "qwen3.5:2b", capabilities: ["completion", "tools"] }, { name: "plain:1b", capabilities: ["completion"] },
                { name: "far:1", capabilities: ["completion"], cloud: true }, { name: "near:1", capabilities: ["completion"] }]);
            const log = fs.readFileSync(path.join(T, "curl.log"), "utf8");
            assert.ok(log.includes("http://localhost:11434/api/tags") && !log.includes("/api/show"), log);
            // an older server: no capabilities in the list, so each model is asked
            fs.writeFileSync(path.join(T, "tags.json"), JSON.stringify({ models: [{ name: "old:1" }, { name: "old:2" }] }));
            fs.writeFileSync(path.join(T, "show.json"), JSON.stringify({ capabilities: ["completion", "tools"], details: {} }));
            fs.writeFileSync(path.join(T, "curl.log"), "");
            assert.deepStrictEqual(run(), [{ name: "old:1", capabilities: ["completion", "tools"] }, { name: "old:2", capabilities: ["completion", "tools"] }]);
            assert.ok(/api\/show.*"model":"old:1"/.test(fs.readFileSync(path.join(T, "curl.log"), "utf8")));
            // ... and when that fails too, nothing is known
            fs.rmSync(path.join(T, "show.json"));
            assert.deepStrictEqual(run(), [{ name: "old:1", capabilities: null }, { name: "old:2", capabilities: null }]);
            // an answer that is not the API's falls back to the command
            fs.writeFileSync(path.join(T, "tags.json"), "<html>not ollama</html>");
            assert.deepStrictEqual(run().map(m => m.name), ["llama3:8b", "phi4:latest"]);
        } else {
            console.log("note: jq is not installed, the HTTP API cases of the listing script were not run");
        }
        // neither a server nor the command: an empty list
        fs.rmSync(path.join(T, "tags.json"), { force: true });
        fs.rmSync(path.join(bin, "ollama"));
        assert.deepStrictEqual(run(), []);
    } finally {
        fs.rmSync(T, { recursive: true, force: true });
    }
    ok("the listing script: the server's API first, the ollama command when it doesn't answer");
}

{
    assert.ok(whole.startsWith(".pragma library\n"));
    assert.ok(!/^\s*\.import\b|\brequire\(|^\s*import\b/m.test(whole) && !/\(\?<[=!]/.test(whole));
    ok("ollama.js is a plain .pragma library file");
}
console.log(`ollama.js: ${n} checks passed`);
