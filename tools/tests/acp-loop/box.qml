// caelestia4: the permission box (aiChat/AcpPermissionBox.qml) built for real, offscreen, with the real AcpClient.qml,
// acp.js, safety.js and Caelestia plugin, the stub agent's requests, and stub colours and controls (stubs-box/): what
// it shows for a command, an "always" option once the session is tainted, and the shell's settings tool. Its texts and
// buttons are read back from the items, and a button is clicked. Prints PASS/FAIL lines and "BOX DONE fails=N". Run by
// run.sh.
import QtQuick
import Quickshell
import qs.services.acp
import qs.modules.common
import qs.modules.caelestia.assistant.aiChat

ShellRoot {
    id: root
    property int fails: 0
    property int at: 0
    property real since: Date.now()
    property var msg: null

    function check(ok, what) { console.log((ok ? "PASS " : "FAIL ") + what); if (!ok) root.fails += 1; }
    function all() { return AcpClient.messageIDs.map(id => AcpClient.messageByID[id]); }
    function permMsg() { return all().find(m => AcpClient.pendingPermission(m) !== null); }
    function texts(item) {
        let out = [];
        if (!item.visible) return out;
        if (typeof item.text === "string" && item.text.length > 0) out.push(item.text);
        for (const child of item.children) out = out.concat(texts(child));
        return out;
    }
    // The option buttons (the Repeater's delegates)
    function buttons(item) {
        let out = typeof item.refuse === "boolean" ? [item] : [];
        for (const child of item.children) out = out.concat(buttons(child));
        return out;
    }

    // A window (offscreen), so the box's layouts run as they do in the sidebar: the option buttons get their width
    FloatingWindow {
        implicitWidth: 400
        implicitHeight: 800
        visible: true
        AcpPermissionBox { id: box; width: 400; messageData: root.msg }
    }

    property var plan: [
        { name: "start", run: () => AcpClient.ensureStarted() },
        { name: "ready", wait: () => AcpClient.ready && !AcpClient.busy, run: () => AcpClient.sendUserMessage("perm") },
        { name: "command", wait: () => root.permMsg() !== undefined, run: () => {
            root.msg = root.permMsg();
            const t = root.texts(box);
            const b = root.buttons(box);
            console.log("TEXTS1 " + JSON.stringify(t));
            root.check(t.includes("The agent asks for permission") && t.includes("Kind: Runs a command") && t.includes("Tool: Bash"), "a command: heading, kind and tool");
            root.check(t.includes("touch stub-marker.txt && ls -l stub-marker.txt") && t.some(x => x.includes('"command": "touch stub-marker.txt')), "the command and its input, as the request has them");
            root.check(box.risk.tier === "write" && t.includes("Can change files"), "the badge: " + box.risk.tier);
            root.check(t.some(x => x.startsWith("Files: ") && x.endsWith("stub-marker.txt")), "the files line");
            root.check(b.length === 2 && b[0].text === "Yes  ·  once" && b[1].text === "No  ·  no" && b.every(x => x.enabled), "one button per option, in order: " + b.map(x => x.text));
            root.check(!t.some(x => x.includes("Always")) && !t.some(x => x.includes("content from outside")), "no always or taint line");
            root.check(!t.includes(root.msg.content), "nothing from the message's text");
            b[1].clicked();
            root.check(AcpClient.pendingPermission(root.msg) !== null, "a click within 500 ms of the box showing is ignored");
            // caelestia4: a narrow page and a long option: the label wraps inside its button, nothing is cut
            box.width = 280;
            b[0].text = "Yes, and also " + "a very long option label from the agent ".repeat(5);
        } },
        { name: "narrow", wait: () => Date.now() - root.since > 200, run: () => {
            const b = root.buttons(box);
            root.check(b.every(x => x.x >= 0 && x.x + x.width <= box.width + 0.5 && x.label.width <= x.width + 0.5
                && x.label.wrapMode !== Text.NoWrap && !x.label.truncated),
                "at 280 px every option stays in the box, its label wrapped: "
                + b.map(x => Math.round(x.x) + "+" + Math.round(x.width) + "/" + Math.round(x.label.width)));
            root.check(b[0].label.lineCount > 1 && b[0].height > b[1].height,
                "a long option takes more lines, not more width: " + b[0].label.lineCount);
            box.width = 400;
        } },
        { name: "command click", wait: () => Date.now() - root.since > 600, run: () => root.buttons(box)[1].clicked() },
        { name: "rejected", wait: () => !AcpClient.busy, run: () => {
            root.check(box.view === null && root.buttons(box).length === 0, "answered: the box has no buttons left");
            root.check(root.all().some(m => m.content.includes(AcpClient.statusWords.failed)), "No: the tool failed");
            AcpClient.sendUserMessage("fetch");
        } },
        { name: "fetch", wait: () => !AcpClient.busy, run: () => AcpClient.sendUserMessage("perm-always") },
        { name: "always", wait: () => root.permMsg() !== undefined, run: () => {
            root.msg = root.permMsg();
            const t = root.texts(box);
            const b = root.buttons(box);
            console.log("TEXTS2 " + JSON.stringify(t));
            root.check(b.length === 3 && b[1].text.endsWith("·  always") && !b[1].enabled && b[1].disabled && b[0].enabled && b[2].enabled, "tainted: the always button is disabled: " + b.map(x => x.text + "=" + x.enabled));
            root.check(t.includes("\"Always\" is off: this session has read content from outside"), "the always-off line");
            root.check(t.some(x => x.startsWith("This session has read content from outside (a web page, ")), "the taint line, the web page first"); // then the other MCP server's tool
            root.check(t.includes("Kind: Uses a tool") && !t.includes("Can change files") && !t.includes("Dangerous"), "a tool that is not a command: no badge");
        } },
        { name: "always click", wait: () => Date.now() - root.since > 600, run: () => root.buttons(box)[2].clicked() },
        { name: "always done", wait: () => !AcpClient.busy, run: () => AcpClient.sendUserMessage("exit-plan") },
        // The adapter's ExitPlanMode request: its bypass options are drawn disabled, and a click on one is refused
        { name: "plan", wait: () => root.permMsg() !== undefined, run: () => {
            root.msg = root.permMsg();
            const b = root.buttons(box);
            console.log("BUTTONS4 " + JSON.stringify(b.map(x => x.text + "=" + x.enabled)));
            // (auto is an "always" option: off here as the session is tainted)
            root.check(b.length === 5 && !b[0].enabled && !b[1].enabled && !b[2].enabled && b[3].enabled && b[4].enabled, "exit plan: the two bypass buttons are disabled: " + b.map(x => x.text + "=" + x.enabled));
        } },
        { name: "plan click", wait: () => Date.now() - root.since > 600, run: () => {
            const b = root.buttons(box);
            b[1].clicked();
            b[0].clicked();
            root.check(AcpClient.pendingPermission(root.msg) !== null, "a click on a bypass button answers nothing");
            b[3].clicked();
        } },
        { name: "plan done", wait: () => !AcpClient.busy, run: () => {
            root.check(root.all().some(m => m.content === "Plan answer: exit-plan-default"), "the manual option was sent");
            AcpClient.sendUserMessage("shell-set c:appearance.anim.durations.scale 0.5");
        } },
        { name: "setting", wait: () => root.permMsg() !== undefined, run: () => {
            root.msg = root.permMsg();
            const t = root.texts(box);
            console.log("TEXTS3 " + JSON.stringify(t));
            root.check(t.includes("Changes a shell setting: c:appearance.anim.durations.scale -> 0.5") && t.includes("Each change is asked for, even after an \"always\" answer"), "the shell's settings tool: the setting and the one-by-one line");
            root.check(root.buttons(box).length === 3, "its three options");
            AcpClient.stopTurn();
        } },
        { name: "setting stop", wait: () => !AcpClient.busy, run: () => {
            root.check(root.buttons(box).length === 0, "Stop: the box has no buttons left");
            // Phase 3: a computer-use request (the server listed), in a new session without outside text
            Config.options.ai.acp.handsServers = [{ "name": "handsy", "stop": "", "match": "" }];
            AcpClient.newSession();
        } },
        { name: "hands new", wait: () => AcpClient.ready && !AcpClient.busy && AcpClient.taintReasons.length === 0,
            run: () => AcpClient.sendUserMessage("hands") },
        { name: "hands", wait: () => root.permMsg() !== undefined, run: () => {
            root.msg = root.permMsg();
            const t = root.texts(box);
            const b = root.buttons(box);
            console.log("TEXTS5 " + JSON.stringify(t));
            root.check(t.includes("Drives your mouse or keyboard") && t.includes("Server: handsy (dynamic)"),
                "computer use: the header line and its server");
            root.check(!t.some(x => x.includes("may have read your screen")) && !t.some(x => x.startsWith("Refused")),
                "no screen line before a call has run, no refusal");
            root.check(!t.some(x => x.includes("content from outside")) && AcpClient.taintReasons.length === 0,
                "the first computer-use box: no line that the session has read anything: " + AcpClient.taintReasons);
            root.check(b.length === 3 && b[0].enabled && !b[1].enabled && b[1].text.endsWith("always") && b[2].enabled,
                "only once and no can be clicked: " + b.map(x => x.text + "=" + x.enabled));
        } },
        { name: "hands click", wait: () => Date.now() - root.since > 600, run: () => root.buttons(box)[0].clicked() },
        { name: "hands ran", wait: () => !AcpClient.busy, run: () => AcpClient.sendUserMessage("hands") },
        { name: "hands 2", wait: () => root.permMsg() !== undefined && root.permMsg() !== root.msg, run: () => {
            root.msg = root.permMsg();
            const t = root.texts(box);
            root.check(t.includes("The agent may have read your screen; check what it will do"),
                "after a computer-use call ran: the screen line");
            root.check(t.includes("This session has read content from outside (your screen, read by computer-use "
                + "tools): check this request carefully") && !t.some(x => x.includes("((") || x.includes("))")),
                "and the taint line, with one pair of brackets: " + t.filter(x => x.includes("outside")));
        } },
        { name: "hands 2 no", wait: () => Date.now() - root.since > 600, run: () => root.buttons(box)[2].clicked() },
        { name: "hands 2 done", wait: () => !AcpClient.busy, run: () => AcpClient.sendUserMessage("bash-input") },
        { name: "input command", wait: () => root.permMsg() !== undefined && root.permMsg() !== root.msg
            && (AcpClient.pendingPermission(root.permMsg())?.hands ?? "") !== "", run: () => {
            root.msg = root.permMsg();
            const t = root.texts(box);
            const b = root.buttons(box);
            root.check(t.includes("Drives your mouse or keyboard") && !t.some(x => x.startsWith("Server:")),
                "an input command: the header line, no server");
            root.check(b.filter(x => x.text.endsWith("always")).every(x => !x.enabled),
                "its always option is disabled");
            AcpClient.stopTurn();
        } },
        { name: "input command stop", wait: () => !AcpClient.busy, run: () => AcpClient.stopAgent() },
        { name: "stopped", wait: () => !AcpClient.procAlive, run: () => {} },
    ]

    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            const step = root.plan[root.at];
            if (!step || Date.now() - root.since > 20000) {
                if (step) root.check(false, "timeout at " + step.name);
                console.log("BOX DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (step.wait && !step.wait()) return;
            root.at += 1;
            root.since = Date.now();
            step.run();
        }
    }
}
