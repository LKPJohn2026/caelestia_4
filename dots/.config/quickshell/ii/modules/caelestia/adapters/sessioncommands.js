.pragma library

// caelestia4: which session commands are a power-off or a restart, for SessionCommands.qml (and node, in
// tools/tests/power-routing). The same reading as Caelestia's SessionManager::exec
// (third_party/caelestia-shell/plugin/src/Caelestia/Services/sessionmanager.cpp): the first word, or the second when it
// is exactly "systemctl X" or "loginctl X", without - and _, in lower case. Anything else, such as a custom
// ["systemctl", "poweroff", "-i"], is not one of them: it runs as it is, and the shutdown service still catches it.

// A plain array of strings from a JS array or a Qt sequence (no Array.isArray or flatMap: a QML list<string> is neither)
function toList(command) {
    const out = [];
    if (command === undefined || command === null)
        return out;
    const n = command.length ?? 0;
    for (let i = 0; i < n; i++)
        out.push(String(command[i]));
    return out;
}

// "poweroff", "reboot" or ""
function kindOf(command) {
    const cmd = toList(command);
    if (cmd.length === 0)
        return "";
    let word = cmd[0];
    if ((word === "systemctl" || word === "loginctl") && cmd.length === 2)
        word = cmd[1];
    word = word.split("-").join("").split("_").join("").toLowerCase();
    if (word === "poweroff" || word === "reboot")
        return word;
    return "";
}

// Whether the command is only that power action, with nothing of its own to keep (a custom command, such as
// "systemctl reboot --firmware-setup", is run as it is once the update is done)
function isPlain(command) {
    const cmd = toList(command);
    return kindOf(cmd) !== "" && (cmd.length === 1 || cmd.length === 2);
}

// The restart into the firmware setup, as Session.rebootToFirmware() gives it
function isFirmware(command) {
    return toList(command).indexOf("--firmware-setup") >= 0;
}

// What logind is asked before a power action: its Can... methods (org.freedesktop.login1.Manager)
function questions(kind, command) {
    const out = [kind === "poweroff" ? "CanPowerOff" : "CanReboot"];
    if (isFirmware(command))
        out.push("CanRebootToFirmwareSetup");
    return out;
}

// What its answers (`s "yes"`, a line each, as busctl prints them) say: "na" (this computer can't), "no" (this account
// may not), "blocked" (a program's inhibitor, which can't be overruled here), "inhibited" (an inhibitor that a password
// may overrule: only the request tells) or "" (go on: yes, challenge, where polkit asks for the password, or no answer)
function verdict(text) {
    const found = [];
    const lines = String(text ?? "").split("\n");
    for (let i = 0; i < lines.length; i++) {
        const m = /^s "([a-z-]+)"$/.exec(lines[i].trim());
        if (m)
            found.push(m[1]);
    }
    for (const word of ["na", "no"])
        if (found.indexOf(word) >= 0)
            return word;
    if (found.indexOf("inhibitor-blocked") >= 0 || found.indexOf("challenge-inhibitor-blocked") >= 0)
        return "blocked";
    return found.indexOf("inhibited") >= 0 ? "inhibited" : "";
}
