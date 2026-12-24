// caelestia4: the scales Nexus > Display offers and applies (cleanScale and cleanScales in pages/DisplayPage.qml, run as
// they are in the file), against Hyprland's own check, written again here from CMonitor::applyMonitorRule (0.57):
// whatever the resolution, Hyprland must take each one as it is, without its red "invalid scale" message.
const fs = require("fs");
const qml = fs.readFileSync(process.argv[2], "utf8");
let fails = 0;
function check(ok, what) {
    console.log((ok ? "ok: " : "FAIL: ") + what);
    if (!ok) fails++;
}

// A function of the page with its QML types taken off
function take(name) {
    const m = qml.match(new RegExp(`^    function ${name}\\(([^)]*)\\)[^{]*\\{\\n([\\s\\S]*?)^    \\}`, "m"));
    if (!m) throw new Error(`no function ${name} in DisplayPage.qml`);
    return `function ${name}(${m[1].replace(/: *\w+/g, "")}) {\n${m[2]}}`;
}
const scales = JSON.parse(qml.match(/property list<real> scales: (\[.*\])/)[1]);
const page = new Function("scales", `${take("cleanScale")}\n${take("cleanScales")}\nreturn { cleanScale, cleanScales };`)(scales);

// Hyprland's: the scale it ends up with for the one it is given, and whether it complains
function hyprland(w, h, asked) {
    const whole = s => w / s === Math.round(w / s) && h / s === Math.round(h / s);
    const given = Math.fround(asked); // it keeps scales as 32-bit floats
    if (whole(given)) return { scale: given, warns: false };
    const near = Math.round(given * 120);
    if (whole(near / 120)) return { scale: near / 120, warns: false };
    for (let i = 1; i < 90; i++) {
        if (whole((near + i) / 120)) return { scale: (near + i) / 120, warns: true };
        if (whole((near - i) / 120)) return { scale: (near - i) / 120, warns: true };
    }
    return { scale: 0, warns: true };
}

const modes = [[1280, 720], [1280, 800], [1280, 1024], [1360, 768], [1366, 768], [1440, 900], [1600, 900], [1680, 1050],
    [1920, 1080], [1920, 1200], [2160, 1440], [2256, 1504], [2560, 1080], [2560, 1440], [2560, 1600], [2880, 1800],
    [2880, 1920], [3000, 2000], [3440, 1440], [3456, 2160], [3840, 1600], [3840, 2160], [5120, 1440], [5120, 2880],
    [7680, 2160], [7680, 4320]];
const rate = "@" + "60.00";
let refused = [], differs = [], bad = [];
for (const [w, h] of modes) {
    const mode = `${w}x${h}${rate}`;
    const offered = page.cleanScales(mode, 1);
    for (const s of offered)
        if (hyprland(w, h, s).warns) refused.push(`${w}x${h} at ${s}`);
    if (offered[0] !== 1 || new Set(offered).size !== offered.length || offered.some((s, i) => i && s <= offered[i - 1]))
        bad.push(`${w}x${h}: ${offered}`);
    for (let n = 60; n <= 480; n++) // any scale at all, as when only the resolution changes
        if (Math.abs(page.cleanScale(mode, n / 100) - hyprland(w, h, n / 100).scale) > 1e-6) differs.push(`${w}x${h} at ${n} %`);
}
check(!refused.length, `every scale offered is taken as it is, at ${modes.length} resolutions ${refused.join(", ")}`);
check(!bad.length, `each menu starts at 100 %, rises and has no scale twice ${bad.join("; ")}`);
check(!differs.length, `any scale moves to the one Hyprland would pick ${differs.slice(0, 5).join(", ")}`);

const percents = (w, h, now = 1) => page.cleanScales(`${w}x${h}${rate}`, now).map(s => Math.round(s * 100)).join(" ");
check(percents(3840, 2160) === "100 125 150 160 167 200 250 300", `4K: 175 % becomes 167 % (${percents(3840, 2160)})`);
check(percents(2560, 1440) === "100 125 160 167 200 250 320", `1440p: one 160 %, no 150 % (${percents(2560, 1440)})`);
check(percents(3840, 2160, 4 / 3).startsWith("100 125 133 150"), "a screen's own clean scale is in its menu");
check(page.cleanScale(`2560x1440${rate}`, 3 / 2) === 1.6, "a new resolution alone moves the scale kept from the old one");
if (fails) process.exit(1);
