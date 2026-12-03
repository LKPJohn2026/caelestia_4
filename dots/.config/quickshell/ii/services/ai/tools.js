.pragma library
// caelestia4: the assistant's tools, defined once, and the list each API format is sent. Pure functions, no QML, so
// tools/tests/ai-tools can load this file in node. Ai.qml used to keep one hand-copied table per format, and they had
// drifted apart.

// approval: "never" (runs at once), "always" (waits for Approve), "rules" (the user's command rules decide, and
// anything they do not allow waits for Approve). formats: only where a tool does not exist for every format.
// parameters is always an object schema, also for a tool that takes nothing.
var definitions = [
    {
        "name": "switch_to_search_mode",
        "description": "Search the web",
        "parameters": { "type": "object", "properties": {} },
        "approval": "never",
        // Only Gemini has a search tool to switch to
        "formats": ["gemini", "gemini-interactions"]
    },
    {
        "name": "get_shell_config",
        "description": "Get the desktop shell config file contents",
        "parameters": { "type": "object", "properties": {} },
        "approval": "never"
    },
    {
        "name": "set_shell_config",
        "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
        "parameters": {
            "type": "object",
            "properties": {
                "key": {
                    "type": "string",
                    "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting."
                },
                "value": {
                    "type": "string",
                    "description": "The value to set, e.g. `true`"
                }
            },
            "required": ["key", "value"]
        },
        "approval": "always"
    },
    {
        "name": "run_shell_command",
        "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
        "parameters": {
            "type": "object",
            "properties": {
                "command": {
                    "type": "string",
                    "description": "The bash command to run"
                }
            },
            "required": ["command"]
        },
        "approval": "rules"
    },
    {
        "name": "save_note",
        "description": "Save a short fact about the user or this desktop so it is known in later chats. Use it only when the user asks to remember something, one fact per call.",
        "parameters": {
            "type": "object",
            "properties": {
                "text": {
                    "type": "string",
                    "description": "The fact to keep, one short line"
                }
            },
            "required": ["text"]
        },
        "approval": "always"
    }
];

var FORMATS = ["gemini-interactions", "gemini", "openai", "mistral"];
var MODES = ["functions", "search", "none"];

function copy(value) {
    return JSON.parse(JSON.stringify(value));
}

function hasParameters(def) {
    return Object.keys(def.parameters.properties).length > 0;
}

function existsFor(def, format) {
    return !def.formats || def.formats.indexOf(format) !== -1;
}

// One tool in a format's own shape. The Gemini formats leave `parameters` out for a tool that takes nothing (their
// schema refuses an object with no properties); the OpenAI-style ones need the empty object schema.
function declaration(def, format) {
    var out;
    if (format === "gemini" || format === "gemini-interactions") {
        out = format === "gemini-interactions" ? { "type": "function" } : {};
        out.name = def.name;
        out.description = def.description;
        if (hasParameters(def)) out.parameters = copy(def.parameters);
        return out;
    }
    return {
        "type": "function",
        "function": {
            "name": def.name,
            "description": def.description,
            "parameters": copy(def.parameters)
        }
    };
}

// What a request is given as its tools: api_format is the model's, mode is "functions", "search" or "none". An
// unknown format or mode gets no tools. A new array each call, so a caller cannot change the definitions.
function forFormat(format, mode) {
    if (FORMATS.indexOf(format) === -1 || MODES.indexOf(mode) === -1) return [];
    if (mode === "none") return [];
    if (mode === "search") {
        if (format === "gemini-interactions") return [{ "type": "google_search" }];
        if (format === "gemini") return [{ "google_search": {} }];
        return [];
    }
    var list = [];
    for (var i = 0; i < definitions.length; i++) {
        if (existsFor(definitions[i], format)) list.push(declaration(definitions[i], format));
    }
    return format === "gemini" ? [{ "functionDeclarations": list }] : list;
}

// The modes a format has, in the order the UI lists them; [] for an unknown format
function modes(format) {
    return FORMATS.indexOf(format) === -1 ? [] : MODES.slice();
}

// The definition of a tool (a copy), or null when there is no tool of that name
function byName(name) {
    for (var i = 0; i < definitions.length; i++) {
        if (definitions[i].name === name) return copy(definitions[i]);
    }
    return null;
}

// "never", "always" or "rules". A name that is not a tool here is "always": nothing unknown runs unasked.
function approvalFor(name) {
    var def = typeof name === "string" ? byName(name) : null;
    var approval = def ? def.approval : "always";
    return approval === "never" || approval === "rules" ? approval : "always";
}
