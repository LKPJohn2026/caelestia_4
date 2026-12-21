.pragma library
// caelestia4: what the bar's privacy group shows for the agent, its computer-use tools and dictation (StatusIcons.qml),
// and the live keys of a shell shortcut for its popout (popouts/Privacy.qml). Pure, so tools/tests/agent-binds checks
// it in node.

// state: { dictationEnabled, daemonState, barIndicator, busy, hands: { present, active } }. The hands icon shows
// whenever the agent has computer-use tools, whatever barIndicator says (that option only hides the busy icon).
// Dictation shows any recording the daemon makes, ours or not
function indicator(state) {
    var s = state || {};
    var hands = s.hands || {};
    var daemon = s.dictationEnabled === true ? String(s.daemonState || "") : "";
    var out = {
        dictation: daemon === "recording" || daemon === "streaming" ? "mic"
            : daemon === "transcribing" ? "graphic_eq" : "",
        busy: s.barIndicator !== false && s.busy === true,
        hands: hands.present === true,
        handsActive: hands.present === true && hands.active === true
    };
    out.shown = out.dictation !== "" || out.busy || out.hands;
    return out;
}

// What the bar shows for reviews, from TeamController.snapshot(): `active` is the attempts still running, `waiting`
// the cards that wait for the user's answer. Two numbers, never one sum: a card that waits needs the user, a run
// that works does not. Anything that is not a snapshot counts as nothing
function reviews(enabled, snapshot) {
    var s = snapshot || {};
    var attempts = Array.isArray(s.attempts) ? s.attempts : [], cards = Array.isArray(s.cards) ? s.cards : [];
    var active = 0;
    for (var i = 0; i < attempts.length; i++)
        if (attempts[i] && attempts[i].ended === "") active += 1;
    var out = { active: enabled === true ? active : 0, waiting: enabled === true ? cards.length : 0 };
    out.shown = out.active > 0 || out.waiting > 0;
    return out;
}

// The privacy group collapses only when nothing in it is on
function privacyShown(micInUse, screenCaptured, ind) {
    return micInUse === true || screenCaptured === true || (ind ? ind.shown === true : false);
}

var MODS = [[64, "Super"], [4, "Ctrl"], [8, "Alt"], [1, "Shift"]];
var KEYS = { "escape": "Esc", "return": "Enter", "space": "Space", "tab": "Tab" };

// The descriptions keybinds.lua gives the shell's agent globals. Hyprland's Lua config reports a global bind in
// `hyprctl binds -j` as dispatcher "HL.Dispatcher(global)" with an opaque number for its arg, not the global's name:
// there the bind is known by its description
var DESCRIPTIONS = {
    agentPanic: "Shell: Stop the agent, its computer-use tools and running reviews",
    assistantAgent: "Shell: Open the agent",
    assistantTerminal: "Shell: Continue the agent's session in a terminal",
    assistantDictate: "Shell: Dictate into the assistant"
};

// The keys of the global shortcut `name` (appid quickshell) in `binds` (`hyprctl binds -j`), "Super+Shift+Esc"; a
// bind outside a submap first. `fallback` when it is not bound or the list can't be read
function bindName(binds, name, fallback) {
    if (!Array.isArray(binds)) return fallback;
    var want = "quickshell:" + name;
    var described = DESCRIPTIONS.hasOwnProperty(name) ? DESCRIPTIONS[name] : null;
    var found = null;
    for (var i = 0; i < binds.length; i++) {
        var b = binds[i];
        if (!b || typeof b !== "object") continue;
        if (b.dispatcher !== "global" && b.dispatcher !== "HL.Dispatcher(global)") continue;
        var byName = b.arg === want;
        var byDescription = described !== null && b.description === described
            && !(typeof b.arg === "string" && b.arg.indexOf(":") >= 0);
        if (!byName && !byDescription) continue;
        if (b.release === true) continue;
        if (found === null || (found.submap && !b.submap)) found = b;
    }
    if (found === null) return fallback;
    var key = typeof found.key === "string" ? found.key : "";
    if (key === "" && typeof found.keycode === "number" && found.keycode > 0) key = "code:" + found.keycode;
    if (key === "" || key.length > 40) return fallback;
    var parts = [];
    var mask = typeof found.modmask === "number" ? found.modmask : 0;
    for (var m = 0; m < MODS.length; m++)
        if ((mask & MODS[m][0]) !== 0) parts.push(MODS[m][1]);
    var named = KEYS[key.toLowerCase()];
    parts.push(named !== undefined ? named : key.length === 1 ? key.toUpperCase() : key);
    return parts.join("+");
}
