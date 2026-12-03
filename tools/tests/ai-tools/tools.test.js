#!/usr/bin/env node
// caelestia4: tests for services/ai/tools.js (the assistant's tools and the list each API format is sent).
// Usage: tools/tests/ai-tools/run.sh
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const src = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/services/ai/tools.js"), "utf8").replace(/^\.pragma library\s*/, "");
const T = new Function(src + "\nreturn { definitions, forFormat, modes, byName, approvalFor };")();
let n = 0;
const ok = name => { n++; console.log(`ok: ${name}`); };

// The four tables as services/Ai.qml had them (`property var tools`) before tools.js replaced them. Frozen: a copy
// of that text, not to be edited to follow tools.js.
const FROZEN = {
    // caelestia4: Gemini Interactions API tool format (flat {type, name, description, parameters})
    "gemini-interactions": {
        "functions": [
            {
                "type": "function",
                "name": "switch_to_search_mode",
                "description": "Search the web",
            },
            {
                "type": "function",
                "name": "get_shell_config",
                "description": "Get the desktop shell config file contents",
            },
            {
                "type": "function",
                "name": "set_shell_config",
                "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "key": {
                            "type": "string",
                            "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting.",
                        },
                        "value": {
                            "type": "string",
                            "description": "The value to set, e.g. `true`"
                        }
                    },
                    "required": ["key", "value"]
                }
            },
            {
                "type": "function",
                "name": "run_shell_command",
                "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "command": {
                            "type": "string",
                            "description": "The bash command to run",
                        },
                    },
                    "required": ["command"]
                }
            },
        ],
        "search": [{
            "type": "google_search"
        }],
        "none": [],
    },
    "gemini": {
        "functions": [{"functionDeclarations": [
            {
                "name": "switch_to_search_mode",
                "description": "Search the web",
            },
            {
                "name": "get_shell_config",
                "description": "Get the desktop shell config file contents",
            },
            {
                "name": "set_shell_config",
                "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "key": {
                            "type": "string",
                            "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting.",
                        },
                        "value": {
                            "type": "string",
                            "description": "The value to set, e.g. `true`"
                        }
                    },
                    "required": ["key", "value"]
                }
            },
            {
                "name": "run_shell_command",
                "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "command": {
                            "type": "string",
                            "description": "The bash command to run",
                        },
                    },
                    "required": ["command"]
                }
            },
        ]}],
        "search": [{
            "google_search": {}
        }],
        "none": []
    },
    "openai": {
        "functions": [
            {
                "type": "function",
                "function": {
                    "name": "get_shell_config",
                    "description": "Get the desktop shell config file contents",
                    "parameters": {}
                },
            },
            {
                "type": "function",
                "function": {
                    "name": "set_shell_config",
                    "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
                    "parameters": {
                        "type": "object",
                        "properties": {
                            "key": {
                                "type": "string",
                                "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting.",
                            },
                            "value": {
                                "type": "string",
                                "description": "The value to set, e.g. `true`"
                            }
                        },
                        "required": ["key", "value"]
                    }
                }
            },
            {
                "type": "function",
                "function": {
                    "name": "run_shell_command",
                    "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
                    "parameters": {
                        "type": "object",
                        "properties": {
                            "command": {
                                "type": "string",
                                "description": "The bash command to run",
                            },
                        },
                        "required": ["command"]
                    }
                },
            },
        ],
        "search": [],
        "none": [],
    },
    "mistral": {
        "functions": [
            {
                "type": "function",
                "function": {
                    "name": "get_shell_config",
                    "description": "Get the desktop shell config file contents",
                    "parameters": {}
                },
            },
            {
                "type": "function",
                "function": {
                    "name": "set_shell_config",
                    "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
                    "parameters": {
                        "type": "object",
                        "properties": {
                            "key": {
                                "type": "string",
                                "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting.",
                            },
                            "value": {
                                "type": "string",
                                "description": "The value to set, e.g. `true`"
                            }
                        },
                        "required": ["key", "value"]
                    }
                }
            },
            {
                "type": "function",
                "function": {
                    "name": "run_shell_command",
                    "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
                    "parameters": {
                        "type": "object",
                        "properties": {
                            "command": {
                                "type": "string",
                                "description": "The bash command to run",
                            },
                        },
                        "required": ["command"]
                    }
                },
            },
        ],
        "search": [],
        "none": [],
    }
}
;

const FORMATS = ["gemini-interactions", "gemini", "openai", "mistral"];
const MODES = ["functions", "search", "none"];
const EXISTING = ["switch_to_search_mode", "get_shell_config", "set_shell_config", "run_shell_command"];
const EMPTY_SCHEMA = { type: "object", properties: {} };
const plain = v => JSON.parse(JSON.stringify(v));

// The declarations in a format's "functions" list, whatever wraps them
const declarations = (format, list) => format === "gemini" ? list[0].functionDeclarations : list;
const inner = (format, d) => format === "openai" || format === "mistral" ? d.function : d;
// A "functions" list with only the tools of the frozen tables
function withoutNewTools(format, list) {
    const keep = declarations(format, list).filter(d => EXISTING.includes(inner(format, d).name));
    return format === "gemini" ? [{ functionDeclarations: keep }] : keep;
}

// 1. The frozen tables themselves are what this test thinks they are
{
    assert.deepStrictEqual(Object.keys(FROZEN).sort(), FORMATS.slice().sort());
    for (const f of FORMATS) assert.deepStrictEqual(Object.keys(FROZEN[f]), MODES, f);
    const names = f => declarations(f, FROZEN[f].functions).map(d => inner(f, d).name);
    assert.deepStrictEqual(names("gemini"), EXISTING);
    assert.deepStrictEqual(names("gemini-interactions"), EXISTING);
    assert.deepStrictEqual(names("openai"), EXISTING.slice(1));
    assert.deepStrictEqual(names("mistral"), EXISTING.slice(1));
    ok("the frozen copy holds four formats, three modes each, and the four tools");
}

// 2. forFormat gives today's tables for the four existing tools. The one documented change: `parameters: {}`
//    (get_shell_config for openai and mistral, not a JSON schema) is now an object schema with no properties.
{
    let fixed = 0;
    for (const f of FORMATS) {
        for (const m of MODES) {
            const want = plain(FROZEN[f][m]);
            if (m === "functions") {
                for (const d of declarations(f, want)) {
                    const p = inner(f, d).parameters;
                    if (p && Object.keys(p).length === 0) { inner(f, d).parameters = plain(EMPTY_SCHEMA); fixed++; }
                }
            }
            const got = T.forFormat(f, m);
            assert.ok(Array.isArray(got), `${f}/${m} is an array`);
            assert.deepStrictEqual(plain(m === "functions" ? withoutNewTools(f, got) : got), want, `${f}/${m}`);
            // Key order too: the request body is this, serialised
            assert.strictEqual(JSON.stringify(m === "functions" ? withoutNewTools(f, got) : got), JSON.stringify(want), `${f}/${m} key order`);
        }
    }
    assert.strictEqual(fixed, 2, "the `parameters: {}` fix touches get_shell_config for openai and mistral only");
    ok("forFormat equals the frozen tables for every format and mode (apart from the `parameters: {}` fix)");
}

// 3. save_note: sent in every format after the existing tools, in that format's shape, waiting for approval
{
    for (const f of FORMATS) {
        const list = declarations(f, T.forFormat(f, "functions"));
        const last = list[list.length - 1];
        assert.strictEqual(inner(f, last).name, "save_note", f);
        assert.strictEqual(list.filter(d => inner(f, d).name === "save_note").length, 1, f);
        assert.deepStrictEqual(plain(inner(f, last).parameters),
            { type: "object", properties: { text: plain(T.byName("save_note").parameters.properties.text) }, required: ["text"] }, f);
        assert.strictEqual(Object.keys(last).join(), Object.keys(list[list.length - 2]).join(), `${f}: same shape as its neighbour`);
        for (const m of ["search", "none"])
            assert.ok(!JSON.stringify(T.forFormat(f, m)).includes("save_note"), `${f}/${m}`);
    }
    assert.strictEqual(T.byName("save_note").parameters.properties.text.type, "string");
    assert.strictEqual(T.approvalFor("save_note"), "always");
    ok("save_note is offered in every format's functions mode and always asks");
}

// 4. definitions: names, approval, formats, and every parameters a valid object schema
{
    const names = T.definitions.map(d => d.name);
    assert.deepStrictEqual(names, [...EXISTING, "save_note"]);
    assert.strictEqual(new Set(names).size, names.length, "no name twice");
    for (const d of T.definitions) {
        assert.ok(/^[a-z][a-z0-9_]*$/.test(d.name), d.name);
        assert.ok(typeof d.description === "string" && d.description.length > 0, `${d.name}: description`);
        assert.ok(["never", "always", "rules"].includes(d.approval), `${d.name}: approval`);
        if (d.formats !== undefined) {
            assert.ok(Array.isArray(d.formats) && d.formats.length > 0, `${d.name}: formats`);
            for (const f of d.formats) assert.ok(FORMATS.includes(f), `${d.name}: format ${f}`);
        }
        assertObjectSchema(d.parameters, d.name);
    }
    assert.deepStrictEqual(T.definitions.filter(d => d.formats).map(d => d.name), ["switch_to_search_mode"]);
    assert.deepStrictEqual(T.byName("switch_to_search_mode").formats.slice().sort(), ["gemini", "gemini-interactions"]);
    // And every schema that is actually sent
    for (const f of FORMATS) {
        for (const d of declarations(f, T.forFormat(f, "functions"))) {
            const p = inner(f, d).parameters;
            if (f === "openai" || f === "mistral") assert.ok(p, `${f}/${inner(f, d).name}: parameters always sent`);
            if (p !== undefined) assertObjectSchema(p, `${f}/${inner(f, d).name}`);
            assert.ok(!("approval" in d) && !("formats" in d) && !("approval" in inner(f, d)) && !("formats" in inner(f, d)),
                `${f}: approval and formats are not sent`);
        }
    }
    ok("every definition is named, described, has an approval and an object schema with required within properties");
}
function assertObjectSchema(p, what) {
    assert.ok(p && typeof p === "object" && !Array.isArray(p), `${what}: parameters is an object`);
    assert.strictEqual(p.type, "object", `${what}: type "object"`);
    assert.ok(p.properties && typeof p.properties === "object" && !Array.isArray(p.properties), `${what}: properties`);
    for (const [k, v] of Object.entries(p.properties)) {
        assert.ok(v && typeof v.type === "string", `${what}.${k}: a type`);
        assert.ok(typeof v.description === "string" && v.description.length > 0, `${what}.${k}: a description`);
    }
    if (p.required !== undefined) {
        assert.ok(Array.isArray(p.required), `${what}: required is a list`);
        for (const r of p.required) assert.ok(Object.prototype.hasOwnProperty.call(p.properties, r), `${what}: required ${r} is a property`);
        assert.strictEqual(new Set(p.required).size, p.required.length, `${what}: required has no repeats`);
    }
    for (const k of Object.keys(p)) assert.ok(["type", "properties", "required"].includes(k), `${what}: unexpected key ${k}`);
}

// 5. Approval: the frozen behaviour (two run at once, two wait) plus the fail-closed default
{
    assert.strictEqual(T.approvalFor("switch_to_search_mode"), "never");
    assert.strictEqual(T.approvalFor("get_shell_config"), "never");
    assert.strictEqual(T.approvalFor("set_shell_config"), "always");
    assert.strictEqual(T.approvalFor("run_shell_command"), "rules");
    for (const bad of ["", "rm", "RUN_SHELL_COMMAND", " get_shell_config", "get_shell_config ", "constructor", "__proto__",
        "toString", undefined, null, 0, {}, ["get_shell_config"]])
        assert.strictEqual(T.approvalFor(bad), "always", `approvalFor(${JSON.stringify(bad)})`);
    ok("approvalFor: never / always / rules as defined, and always for anything that is not a tool");
}

// 6. byName: a copy, null for what is not a tool
{
    assert.strictEqual(T.byName("run_shell_command").name, "run_shell_command");
    assert.deepStrictEqual(Object.keys(T.byName("run_shell_command").parameters.properties), ["command"]);
    for (const bad of ["", "nope", "constructor", "__proto__", undefined, null, 3])
        assert.strictEqual(T.byName(bad), null, `byName(${JSON.stringify(bad)})`);
    const d = T.byName("run_shell_command");
    d.approval = "never"; d.parameters.properties.command.type = "number";
    assert.strictEqual(T.approvalFor("run_shell_command"), "rules");
    assert.strictEqual(T.byName("run_shell_command").parameters.properties.command.type, "string");
    ok("byName returns a copy of the definition, or null");
}

// 7. Unknown format or mode: no tools. And a result can be changed without changing the next one.
{
    for (const [f, m] of [["anthropic", "functions"], ["", "functions"], [undefined, "functions"], [null, "search"],
        ["OpenAI", "functions"], ["gemini", "tools"], ["gemini", ""], ["gemini", undefined], ["openai", "Functions"],
        ["constructor", "functions"], ["__proto__", "search"], ["gemini", "constructor"], [undefined, undefined]])
        assert.deepStrictEqual(T.forFormat(f, m), [], `forFormat(${JSON.stringify(f)}, ${JSON.stringify(m)})`);
    assert.deepStrictEqual(T.modes("nope"), []);
    assert.deepStrictEqual(T.modes(undefined), []);
    for (const f of FORMATS) {
        assert.deepStrictEqual(T.modes(f), MODES, f);   // what Object.keys(tools[format]) gave
        const before = JSON.stringify(T.forFormat(f, "functions"));
        const a = T.forFormat(f, "functions");
        const decl = declarations(f, a);
        inner(f, decl[decl.length - 2]).parameters.properties.command.description = "changed";
        decl.pop(); a.push("x");
        assert.strictEqual(JSON.stringify(T.forFormat(f, "functions")), before, f);
        const s = T.forFormat(f, "search"); s.push("x");
        assert.ok(!T.forFormat(f, "search").includes("x"), f);
    }
    ok("an unknown format or mode gets [], and results are fresh copies");
}

// 8. The file stays loadable by Qt's QML engine as a library: no imports, no module syntax, nothing newer
{
    assert.ok(/^\.pragma library\n/.test(fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/services/ai/tools.js"), "utf8")));
    assert.ok(!/^\s*\.import\b|^\s*(import|export)\b|\brequire\(|\bclass\b|(?<!\w)#\w+\s*[=(;]|\b\d+n\b/m.test(src), "no imports, classes or BigInt");
    assert.ok(!/Qt\.|Config\.|Translation\./.test(src), "no QML objects");
    ok("tools.js is a plain .pragma library file");
}

console.log(`tools.js: ${n} checks passed`);
