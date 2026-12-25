.pragma library
// caelestia4: the rules of the AI limits in the bar (AiLimits.qml), without Qt and with every clock passed in, so that
// node can test them (tools/tests/ai-limits). A window is what scripts/caelestia4/ai-limits.py prints:
// {key, minutes, label, percent, resetsAt}

const MAX_WAIT_MIN = 120;

// The script's line -> {error, windows}. Anything but such a line is "failed"
function parse(line) {
    try {
        const v = JSON.parse(line);
        if (v && typeof v.error === "string" && v.windows && typeof v.windows.filter === "function")
            return { error: v.error, windows: v.windows.filter(w => w && typeof w.percent === "number") };
    } catch (e) {}
    return { error: "failed", windows: [] };
}

// The windows still running: once one is reset, what was used of it says nothing any more
function live(windows, nowS) {
    return windows.filter(w => w.resetsAt === null || w.resetsAt > nowS);
}

// The highest percent of all windows, -1 with none
function worst(windows, nowS) {
    return live(windows, nowS).reduce((top, w) => Math.max(top, w.percent), -1);
}

// When the next window resets, epoch seconds; 0 with none
function nextReset(windows, nowS) {
    return live(windows, nowS).reduce((next, w) => w.resetsAt !== null && (next === 0 || w.resetsAt < next) ? w.resetsAt : next, 0);
}

// The same steps as the Assistant's own row (services/acp/present.js)
function level(percent) {
    return percent >= 90 ? "high" : percent >= 75 ? "warn" : "ok";
}

// How much of the window's time is over, 0 to 1; null when its length or its end isn't known
function pace(w, nowS) {
    if (!w.minutes || w.resetsAt === null)
        return null;
    return Math.max(0, Math.min(1, 1 - (w.resetsAt - nowS) / (w.minutes * 60)));
}

// How long until a program is asked again, in ms: `everyMin` after the last time, twice that after each failure in a
// row, 2 hours at most; never less than `least` (the shell has just started, or the computer has just woken up)
function wait(nowMs, lastMs, failures, everyMin, least) {
    const every = Math.min(MAX_WAIT_MIN, everyMin * Math.pow(2, Math.min(failures, 10))) * 60000;
    // (a time in the future: the clock was set back)
    return Math.max(least, lastMs > nowMs ? 0 : lastMs + every - nowMs);
}

// The limits a Claude chat in the Assistant tells by itself (acp.js applyUsage) as windows
function fromAcp(limits) {
    const out = [];
    for (const [name, key, minutes] of [["fiveHour", "session", 300], ["sevenDay", "weekly_all", 10080]]) {
        const w = limits ? limits[name] : null;
        if (w && typeof w.utilization === "number")
            out.push({
                key: key,
                minutes: minutes,
                label: "",
                percent: Math.max(0, Math.min(100, Math.round(w.utilization * 100))),
                resetsAt: typeof w.resetsAt === "number" ? w.resetsAt : null
            });
    }
    return out;
}

// `news` in place of the windows of the same names, the others as they were: a chat doesn't tell a model's own limit
function merge(windows, news) {
    const kept = windows.map(w => news.find(n => n.key === w.key) ?? w);
    return kept.concat(news.filter(n => !windows.some(w => w.key === n.key)));
}

// A program's state {windows, checkedMs, error, failures} after an answer. A failed one keeps the last numbers with their
// time. Reporting no limits is an answer, but asking often for it is as useless, so it counts as a failure too. Where there
// were numbers it may only have failed to fetch them, so they go when it says so twice in a row
function after(state, answer, nowMs) {
    if (answer.error === "")
        return { windows: answer.windows, checkedMs: nowMs, error: "", failures: 0 };
    const gone = answer.error === "notInstalled" || answer.error === "notSignedIn"
        || answer.error === "unsupported" && state.error === "unsupported";
    return { windows: gone ? [] : state.windows, checkedMs: gone ? 0 : state.checkedMs, error: answer.error, failures: state.failures + 1 };
}
