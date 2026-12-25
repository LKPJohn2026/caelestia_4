.pragma library
// caelestia4: checks for what the AI (and the pages it read) can put on screen or ask to run. Pure functions, no
// QML, so tools/tests/ai-safety/checks.js can load this file in node. Link schemes and the Markdown of replies are
// checked by modules/common/functions/untrusted.js (isWebUrl, markdownSafe), shared with the rest of the shell.

// Characters that are invisible or change how the text around them looks: zero-width and bidi controls, odd
// spaces, the blank braille pattern, the object replacement character, tag characters, variation selectors, musical
// formatting controls
const INVISIBLE = /[\u00A0\u00AD\u034F\u061C\u115F\u1160\u1680\u17B4\u17B5\u180E\u2000-\u200F\u2028-\u202F\u205F-\u206F\u2800\u3000\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF9-\uFFFC]|\uDB40[\uDC00-\uDDEF]|\uD834[\uDD73-\uDD7A]/;

function codePointLabel(ch) {
    return "\u27E8U+" + ch.codePointAt(0).toString(16).toUpperCase().padStart(4, "0") + "\u27E9";
}

// The text of a command or value as the approval box shows it: one character on screen for every character that
// runs. Control characters become their Unicode pictures (\r is ␍, ESC is ␛), tabs ⇥, runs of 3 or more spaces
// middle dots, and invisible characters ⟨U+XXXX⟩. Newlines stay newlines (the box also gives the line count), but more
// than 2 empty lines in a row become one line "⏎×N" (N newlines), so they can't push the rest out of sight.
function visibleText(text) {
    const s = String(text ?? "");
    let out = "";
    for (const ch of s) {
        const c = ch.codePointAt(0);
        if (ch === "\n") out += "\n";
        else if (ch === "\t") out += "\u21E5";
        else if (c < 0x20) out += String.fromCharCode(0x2400 + c);
        else if (c === 0x7F) out += "\u2421";
        else if (c >= 0x80 && c <= 0x9F) out += codePointLabel(ch);
        else if (INVISIBLE.test(ch)) out += codePointLabel(ch);
        else out += ch;
    }
    return out.replace(/ {3,}/g, m => "\u00B7".repeat(m.length))
        .replace(/\n{4,}/g, m => "\n\u23CE\u00D7" + m.length + "\n");
}

// How many characters of a text do not show on screen as themselves: control characters (not the newline or the tab)
// and the invisible ones visibleText labels. For a box that shows a text exactly as it is and says so beside it
function hiddenCount(text) {
    let n = 0;
    for (const ch of String(text ?? "")) {
        const c = ch.codePointAt(0);
        if (ch === "\n" || ch === "\t") continue;
        if (c < 0x20 || (c >= 0x7F && c <= 0x9F) || INVISIBLE.test(ch)) n += 1;
    }
    return n;
}

function lineCount(text) {
    return String(text ?? "").split("\n").length;
}

function charCount(text) {
    return Array.from(String(text ?? "")).length;
}

// Config keys the model may never ask to set, even with an approval: a value the shell runs (apps.* go through
// bash -c), sends to the network, reads or writes as a file, or that turns a safeguard off. One click on a box that
// shows the value faithfully is still one click on a value a page the model read wrote: these are changed in Nexus.
// A key is protected when it is one of these or under one
const PROTECTED_KEYS = [
    "apps",                         // commands run with bash -c (Session.qml, the quick toggles, the bar)
    "ai",                           // the system prompt, models, endpoints, tool mode
    "policies",                     // whether the AI (and its tools) are on at all
    "search",                       // engine URLs and the launcher's prefixes (search.prefix.shellCommand runs a shell)
    "networking",                   // the user agent of every request
    "overlay.floatingImage",        // imageSource: a URL fetched at start-up
    "lock",                         // the lock screen: keyring unlock, a password to power off, lock at start-up
    "caelestia.idle",               // auto-lock, lock before sleep (hypridle takes a change at once; 0 = never)
    "caelestia.games",              // no auto-lock while a game is fullscreen
    "caelestia.session",            // hold to confirm for log out, restart and shut down
    "battery.automaticSuspend",     // suspend before the battery runs out,
    "battery.suspend",              // and the level it happens at
    "audio.protection",             // the limit on sudden and loud volume
    "profile",                      // avatar paths
    "language.translator",          // the engine and languages passed to trans
    "caelestia.randomWallpaper",    // the site wallpapers are downloaded from
    "caelestia.backgroundMute",     // a regex of window classes
    "background.wallpaperPath", "background.thumbnailPath", "background.lockWall",
];
// The last part of a key that holds a path, a URL or a command, wherever it is (savePath, imageSource, ...)
const PROTECTED_LEAF = /(^|[a-z])(path|Path|dir|Dir|folder|Folder|url|Url|URL|uri|Uri|imageSource|command|Command|cmd|Cmd|exec|Exec|script|Script|program|Program|endpoint|Endpoint|userAgent)$/;

// "" when the model may ask to set this config key, or why not ("invalid key", "protected key"). The user still
// approves every change.
function configKeyProblem(key) {
    const k = String(key ?? "");
    if (k.length === 0) return "empty key";
    const parts = k.split(".");
    for (const p of parts) {
        if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(p)) return "invalid key";
        if (p === "__proto__" || p === "constructor" || p === "prototype") return "invalid key";
    }
    if (PROTECTED_KEYS.some(p => k === p || k.startsWith(p + "."))) return "protected key";
    if (PROTECTED_LEAF.test(parts[parts.length - 1])) return "protected key";
    return "";
}

// Whether a model's address is this machine: http(s) and a host that is exactly localhost, 127.0.0.1 or [::1]. The
// rest of the address is judged strictly too (no user info, nothing the shell or curl would read as more than one
// address), since Ai.qml writes it into a script: what isn't plainly local counts as online
function localEndpoint(url) {
    return /^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])(:[0-9]{1,5})?(\/[A-Za-z0-9._~%\/:=&?+-]*)?$/i.test(String(url ?? ""));
}

// The curl option for a request to that address: nothing for an online one. curl sends a request for localhost to a proxy
// too (http_proxy, all_proxy or ~/.curlrc, without an exception for it), and the whole chat would go there
function noProxy(url) {
    return localEndpoint(url) ? " --noproxy '*'" : "";
}

// A /key get message (the "API key:" template in any language: a short label, then the key alone in a txt fence).
// Chats saved before /key get became ephemeral hold the key in plain text: such a message is never saved, and is
// dropped from a chat file when it loads (Ai.qml loadChat)
function isApiKeyMessage(role, rawContent) {
    return role === "interface" && /^[^\n`]{1,40}\n\n```txt\n[^\n`]*\n```\s*$/.test(String(rawContent ?? ""));
}

// Text that goes into the chat's history around a command request: fenced only when the fence can't be closed early
// or hide part of it in a collapsed think block. The approval box shows the command itself either way.
function canFence(text) {
    const s = String(text ?? "");
    return !s.includes("```") && !/<\/?think>/i.test(s);
}

// A command that can't be fenced as it is, for the chat's history: a zero-width space between backticks that touch
// and after the "<" of think tags, so it stays inside its fence. Only a record of what ran; Approve runs the command
// from functionCall.args.
function breakFences(text) {
    return String(text ?? "").replace(/`(?=`)/g, "`\u200B").replace(/<(\/?think>)/gi, "<\u200B$1");
}

// ---- Commands the model asks to run: split, tier, the user's rules. Everything here judges functionCall.args.command
// only, and fails closed: what the scanner does not model is "cannot be read fully", the most dangerous tier. The
// tier is a label for the approval box and a condition for the user's allow rules; it never runs or refuses anything.

const TIERS = ["read", "write", "system", "danger"];
// Every reason commandTier can give (the approval box translates them: tierReasons() lists them all)
const WHY = {
    incomplete: "cannot be read fully",
    empty: "empty command",
    root: "runs as root",
    wrapper: "runs another command",
    unknown: "unknown command",
    path: "runs a program by its path",
    variable: "uses a variable whose value is not shown",
    assignment: "sets a variable for the command",
    environment: "changes PATH, HOME or how programs are loaded",
    redirect: "writes to a file",
    redirectSystem: "writes into a system directory",
    secretPath: "touches keys, keyrings, saved passwords or this shell's private files",
    secretTool: "works with keys or saved passwords",
    deleteTop: "deletes recursively or by force at the top level",
    disk: "overwrites a disk or a file system",
    permissionsTop: "changes permissions or owners recursively at the top level",
    pipeShell: "runs what a pipe gives it",
    downloadShell: "runs a download in a shell",
    power: "powers off, restarts, suspends or ends the session",
    session: "locks or ends a session",
    killAll: "kills every process it can",
    forcePush: "overwrites or deletes work on a git remote",
    hyprExec: "makes Hyprland run a command, exit or turn the screens off",
    packages: "installs or removes software",
    services: "changes services",
    system: "changes system settings",
    desktop: "changes the running desktop",
    kill: "stops processes",
    files: "changes files",
    code: "runs code",
    network: "downloads or sends data",
    git: "changes a git repository",
    settings: "changes this shell's settings",
    folder: "changes folder, so paths cannot be judged",
    walk: "reads through a folder that holds keys, saved passwords or private files",
    option: "uses an option that is not known to be read-only",
    notListed: "not on the list of read-only commands",
    gitRuns: "git can run programs named in a repository's settings",
    input: "drives the keyboard or mouse",
};

function tierReasons() {
    return Object.keys(WHY).map(k => WHY[k]);
}

function higherTier(a, b) {
    return TIERS.indexOf(b) > TIERS.indexOf(a) ? b : a;
}

// Variables whose value is the user's own session, not something a command line can have set unseen (setting one in
// the command raises the tier by itself)
const KNOWN_VARS = ["HOME", "USER", "LOGNAME", "PWD", "OLDPWD", "HOSTNAME", "SHELL", "LANG", "UID", "EUID",
                    "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_RUNTIME_DIR",
                    "XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE", "WAYLAND_DISPLAY", "DISPLAY",
                    "HYPRLAND_INSTANCE_SIGNATURE"];

// One command line as bash -c reads it: parts between ; && || | & and newlines, each with its words (quotes removed),
// redirections and its place in a pipeline. ok is false for anything not modelled here: command and process
// substitution, here-docs (a here-string <<< is modelled), ( ) and { } groups, $'..' quoting, ${..} beyond a plain name, control characters,
// unbalanced quotes, a trailing backslash, an operator with no command next to it
function scanCommand(cmd) {
    const fail = { ok: false, parts: [] };
    if (typeof cmd !== "string") return fail;
    const s = cmd, n = s.length;
    if (/[\x00-\x08\x0B-\x1F\x7F]/.test(s)) return fail;
    const parts = [];
    const newPart = () => ({ text: "", words: [], redirs: [], pipeIn: false, pipeOut: false });
    let part = newPart(), word = null, redir = null, wantCommand = false, i = 0, bad = false, kept = 0;
    // A part's text is the line from kept to here, less what bash drops (continued lines, comments, operators)
    const take = k => { i += k; };
    const drop = k => { part.text += s.slice(kept, i); i += k; kept = i; };
    const inWord = () => word || (word = { v: "", qpos: -1, exp: false });
    const quoted = () => { const w = inWord(); if (w.qpos < 0) w.qpos = w.v.length; return w; };
    const endWord = () => {
        if (!word) return;
        if (redir) { redir.target = word; part.redirs.push(redir); redir = null; }
        else part.words.push(word);
        word = null;
    };
    const empty = () => part.words.length === 0 && part.redirs.length === 0;
    // Ends the part at an operator. An operator with nothing before it is not modelled
    const endPart = () => {
        endWord();
        if (redir || empty()) return false;
        part.text = (part.text + s.slice(kept, i)).trim();
        kept = i;
        parts.push(part);
        part = newPart();
        return true;
    };
    // $ at s[i]: a plain $NAME or ${NAME} stays in the word as $NAME; anything that runs or hides text fails
    const dollar = inDouble => {
        const next = s[i + 1];
        if (next === "(" || next === "[") return false;
        if (!inDouble && (next === "'" || next === "\"")) return false;
        let name = "", len = 0;
        if (next === "{") {
            const close = s.indexOf("}", i);
            if (close < 0) return false;
            name = s.slice(i + 2, close);
            if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(name)) return false;
            len = close - i + 1;
        } else {
            const m = /^[A-Za-z_][A-Za-z0-9_]*/.exec(s.substr(i + 1, 256));
            if (m) { name = m[0]; len = name.length + 1; }
        }
        const w = inWord();
        if (name) {
            if (KNOWN_VARS.indexOf(name) < 0) w.exp = true;
            w.v += "$" + name;
            take(len);
        } else if (next !== undefined && /[0-9?$!#@*_-]/.test(next)) {
            w.exp = true;
            w.v += "$" + next;
            take(2);
        } else {
            w.v += "$";
            take(1);
        }
        return true;
    };
    while (i < n && !bad) {
        const c = s[i], d = s[i + 1];
        if (c === "\\") {
            if (i + 1 >= n) bad = true;
            else if (d === "\n") drop(2);           // a continued line: bash drops both characters
            else { const w = quoted(); w.v += d; w.lit = true; take(2); }      // lit: a $ or ~ here may be plain text
        } else if (c === "'") {
            const close = s.indexOf("'", i + 1);
            if (close < 0) bad = true;
            else { const w = quoted(); w.v += s.slice(i + 1, close); w.lit = true; take(close - i + 1); }
        } else if (c === "\"") {
            quoted();
            take(1);
            let closed = false;
            while (i < n && !bad) {
                const q = s[i], e = s[i + 1];
                if (q === "\"") { take(1); closed = true; break; }
                if (q === "`") bad = true;
                else if (q === "$") { if (!dollar(true)) bad = true; }
                else if (q === "\\" && e === "\n") drop(2);
                else if (q === "\\" && e !== undefined && "$`\"\\".indexOf(e) >= 0) { word.v += e; word.lit = true; take(2); }
                else { word.v += q; take(1); }
            }
            if (!closed) bad = true;
        } else if (c === "`" || c === "(" || c === ")" || c === "}") {
            bad = true;
        } else if (c === "{") {
            // only find's {} placeholder, as a word of its own
            if (!word && d === "}" && (i + 2 >= n || /[\s;&|]/.test(s[i + 2]))) { inWord().v += "{}"; take(2); }
            else bad = true;
        } else if (c === "$") {
            if (!dollar(false)) bad = true;
        } else if (c === " " || c === "\t") {
            endWord();
            take(1);
        } else if (c === "\n") {
            endWord();
            if (redir) bad = true;
            else if (empty()) drop(1);              // an empty line, or the line after && || |
            else { endPart(); drop(1); wantCommand = false; }
        } else if (c === "#" && !word) {
            const end = s.indexOf("\n", i);         // a comment
            drop((end < 0 ? n : end) - i);
        } else if (c === ";") {
            if (d === ";" || d === "&" || !endPart()) bad = true;
            drop(1);
            wantCommand = false;
        } else if (c === "&" && d === ">") {
            endWord();
            if (redir) bad = true;
            const len = s[i + 2] === ">" ? 3 : 2;
            redir = { op: s.substr(i, len), fd: "", target: null };
            take(len);
        } else if (c === "&") {
            const and = d === "&";
            if (!endPart()) bad = true;
            drop(and ? 2 : 1);
            wantCommand = and;
        } else if (c === "|") {
            const len = (d === "|" || d === "&") ? 2 : 1;
            const pipe = d !== "|";
            part.pipeOut = pipe;
            if (!endPart()) bad = true;
            part.pipeIn = pipe;
            drop(len);
            wantCommand = true;
        } else if (c === "<" || c === ">") {
            let fd = "";
            if (word && word.qpos < 0 && /^[0-9]+$/.test(word.v)) { fd = word.v; word = null; }
            else endWord();
            if (redir) bad = true;
            let len = 1;
            if (c === "<" && d === "<" && s[i + 2] === "<") len = 3;       // a here-string: text on stdin, no file
            else if (d === "(" || (c === "<" && d === "<")) bad = true;
            else if (d === "&" || (c === "<" && d === ">") || (c === ">" && (d === ">" || d === "|"))) len = 2;
            redir = { op: s.substr(i, len), fd: fd, target: null };
            take(len);
        } else {
            // a run of characters that mean nothing to the shell
            let end = i + 1;
            while (end < n && " \t\n\\'\"`$(){}<>|&;".indexOf(s[end]) < 0) end += 1;
            const w = inWord(), run = s.slice(i, end);
            w.v += run;
            if (/[*?\[]/.test(run)) w.glob = true;       // a glob outside quotes
            take(end - i);
        }
    }
    if (bad) return fail;
    endWord();
    if (redir) return fail;
    if (!empty()) endPart();
    else if (wantCommand) return fail;
    return { ok: true, parts: parts };
}

// ---- What one part does

function isAssignment(w) {
    const m = /^([A-Za-z_][A-Za-z0-9_]*)\+?=/.exec(w.v);
    return m && (w.qpos < 0 || w.qpos >= m[0].length) ? m[1] : "";
}

function own(table, key) {
    return Object.prototype.hasOwnProperty.call(table, key) ? table[key] : undefined;   // "constructor" is no entry
}

const BIN_DIRS = ["/usr/bin/", "/bin/", "/usr/sbin/", "/sbin/", "/usr/local/bin/"];
// This desktop's own scripts, read-only for some subcommands (run as a file or through python). Only where the
// shell is installed: a folder that is merely named caelestia4 can hold anything
const OWN_SCRIPT = /^(~|\$HOME|\/home\/[^\/*?\[$]+)\/\.config\/quickshell\/ii\/scripts\/caelestia4\/(settings\.py|machine-map\.py|agent-setup\.py)$/;
// ("~" in quotes is a folder named ~, and '$HOME' or \$HOME is that text: such a word is not taken)
function isOwnScript(w) {
    const m = !w.lit && (w.qpos < 0 || w.v[0] !== "~") ? OWN_SCRIPT.exec(w.v) : null;
    return m ? m[2] : "";
}
// The program a first word names: a path into a system bin directory is that program, any other path is a file
// that gets run
function program(v) {
    const slash = v.lastIndexOf("/");
    if (slash < 0 || v.indexOf("$") >= 0) return { name: v, odd: slash >= 0 };      // a name with a variable in it is no known name
    return { name: v.slice(slash + 1), odd: BIN_DIRS.indexOf(v.slice(0, slash + 1)) < 0 };
}

// A path as written, with the ways to say "home" made one
function homePath(v) {
    // //home/u is /home/u to bash, so a slash before $HOME, $PWD or an XDG folder changes nothing either
    let p = String(v).replace(/\/+/g, "/").replace(/(\/\.)+(?=\/|$)/g, "")
        .replace(/^\/(?=\$(HOME|PWD|OLDPWD|XDG_[A-Z_]+)(\/|$))/, "")
        .replace(/^\$HOME(?=\/|$)/, "~").replace(/^\$XDG_CONFIG_HOME(?=\/|$)/, "~/.config")
        .replace(/^\$XDG_DATA_HOME(?=\/|$)/, "~/.local/share").replace(/^\$XDG_STATE_HOME(?=\/|$)/, "~/.local/state")
        .replace(/^\$XDG_CACHE_HOME(?=\/|$)/, "~/.cache")
        .replace(/\/+/g, "/").replace(/(\/\.)+(?=\/|$)/g, "");
    // after the /./ steps go, so that /./home/u is a home too
    p = p.replace(/^\/home\/[^\/]+(?=\/|$)/, "~").replace(/^\/root(?=\/|$)/, "~");
    if (p.length > 1) p = p.replace(/\/+$/, "");
    return p === "" ? "/" : p;
}

// A target that is the root, the home, the current directory, a whole top-level directory, a glob over one of them, or
// (deep) a folder directly in the home; a path with .. or an unseen variable counts, as nobody can tell where it ends
function isTopLevel(w, deep) {
    if (w.exp) return true;
    const p = homePath(w.v);
    if (/(^|\/)\.\.(\/|$)/.test(p)) return true;
    if (p === "/" || p === "~" || p === "." || p === "$PWD" || p === "$OLDPWD") return true;
    if (/^(\.\/|~\/|\/)?[^\/]*[*?\[][^\/]*$/.test(p)) return true;
    if (/^\/[^\/]+(\/[^\/]*[*?\[][^\/]*)?$/.test(p)) return true;
    return deep && /^~\/[^\/]+$/.test(p);
}

// * and ? as in a file name glob, over the whole text
function globMatch(glob, text) {
    const g = String(glob), t = String(text);
    let gi = 0, ti = 0, star = -1, mark = 0;
    while (ti < t.length) {
        if (gi < g.length && g[gi] === "*") { star = gi; mark = ti; gi += 1; }
        else if (gi < g.length && (g[gi] === "?" || g[gi] === t[ti])) { gi += 1; ti += 1; }
        else if (star >= 0) { gi = star + 1; mark += 1; ti = mark; }
        else return false;
    }
    while (gi < g.length && g[gi] === "*") gi += 1;
    return gi === g.length;
}

// Children of ~/.config that hold logins, profiles or this shell's private files, beyond the ones SECRET_PLACES names:
// emptied inside the sandbox, and a secret place outside it too (SECRET_PLACES takes them in). Apps whose folder holds
// a login, a key or a token: encryption keys (sops, age, borg), mail and its passwords (aerc, himalaya, msmtp, neomutt,
// evolution, geary), pairing and sync keys (kdeconnect, syncthing, Nextcloud), stream keys (obs-studio), registry and
// cloud logins (containers, hcloud, doctl, glab-cli, configstore), saved connections (remmina, filezilla), IDE logins
// (JetBrains)
const SANDBOX_CONFIG_PRIVATE = ["google-chrome-beta", "google-chrome-unstable", "vivaldi-snapshot", "microsoft-edge-beta",
    "microsoft-edge-dev", "opera-beta", "Code", "Code - OSS", "VSCodium", "Cursor", "vesktop", "Element", "KeePassXC",
    "Bitwarden CLI", "Proton Pass", "teams-for-linux", "obsidian", "spotify", "github-copilot", "rustdesk",
    "sops", "age", "borg", "rbw", "gopass", "kdeconnect", "syncthing", "Nextcloud", "obs-studio", "aerc", "himalaya",
    "msmtp", "neomutt", "mutt", "evolution", "geary", "goa-1.0", "containers", "hcloud", "doctl", "glab-cli", "tea",
    "configstore", "remmina", "filezilla", "transmission", "qBittorrent", "JetBrains", "Postman", "Insomnia",
    "keybase", "Claude"];

// Folders and files that hold keys, saved passwords, tokens, browser and mail profiles, shell histories or this
// shell's private files, as the path components that name them (found at any depth: a copy of a home, another user)
const SECRET_PLACES = [[".ssh"], [".gnupg"], [".local", "share", "keyrings"], [".config", "caelestia4"],
                       [".password-store"], [".netrc"], [".aws"], [".kube"], [".docker"], [".azure"], [".config", "gcloud"],
                       [".mozilla"], [".config", "mozilla"], [".zen"], [".config", "zen"], [".thunderbird"],
                       [".config", "chromium"], [".config", "google-chrome"], [".config", "BraveSoftware"],
                       [".config", "thorium"], [".config", "vivaldi"], [".config", "microsoft-edge"], [".config", "opera"],
                       [".var", "app"], [".config", "discord"], [".config", "Slack"], [".config", "Signal"],
                       [".config", "gh"], [".config", "hub"], [".git-credentials"], [".config", "git", "credentials"],
                       [".config", "rclone"], [".config", "Bitwarden"], [".config", "keepassxc"], [".config", "1Password"],
                       [".config", "op"], [".npmrc"], [".pypirc"], [".pgpass"], [".my.cnf"], [".cargo", "credentials"],
                       [".cargo", "credentials.toml"],
                       [".bash_history"], [".zsh_history"], [".histfile"], [".python_history"], [".lesshst"],
                       [".local", "share", "fish", "fish_history"],
                       // other assistants' logins and chats, and what the AUR helper runs next time
                       [".codex"], [".config", "yay"], [".config", "paru"], [".local", "share", "zed"],
                       // the assistant's own rules and prompts, and its notes and chats: a command that writes
                       // there changes what later commands may do, or what every later chat is told
                       [".config", "illogical-impulse", "ai"], [".local", "state", "quickshell", "user", "ai"]]
    // caelestia4: every child of ~/.config the sandbox empties is a secret outside it as well (sops and age keys,
    // mail passwords, cloud logins): one list, so the two can't drift apart
    .concat(SANDBOX_CONFIG_PRIVATE.map(c => [".config", c]));
// Only directly in the home (projects have a folder of this name too)
const SECRET_HOME_PLACES = [[".claude"], [".claude.json"]];
// Key and keyring files by name, wherever they are
const SECRET_NAMES = /^id_(rsa|ed25519|ecdsa|dsa)|\.(keyring|kdbx)$/;
// One path component, possibly a glob, against a name: [..] counts as any one character; as in bash, a * or ? at
// the start does not take a leading dot
function componentMatches(pattern, name) {
    const g = pattern.replace(/\[[^\]]*\]/g, "?");
    if (name[0] === "." && (g[0] === "*" || g[0] === "?")) return false;
    return globMatch(g, name);
}
// The components of a path under the home (a relative path counts as one: commands start there), else null
function homeComponents(p) {
    let q = p.replace(/^(\.\/)+/, "");
    if (q === "." || q === "") q = "~";
    else if (q[0] !== "/" && q[0] !== "~") q = "~/" + q;
    const comps = q.split("/");
    return comps[0] === "~" ? comps.slice(1).filter(c => c.length > 0) : null;
}
// A process's open files, folders and memory in /proc (its fd, cwd and root reach any file it holds or sits in, under
// names with no secret in them; environ holds the tokens it was started with). Same-user processes are readable
const PROC_PLACES = ["fd", "fdinfo", "cwd", "root", "map_files", "environ", "mem"];
function procSecret(comps) {
    const place = c => PROC_PLACES.some(name => componentMatches(c, name));
    for (let at = 0; at + 2 < comps.length; at++) {
        if (!componentMatches(comps[at], "proc")) continue;
        // /proc/<pid>/<place>, a thread's /proc/<pid>/task/<tid>/<place>, and the same with .. steps that move the
        // place along the path (/proc/self/../<pid>/environ, /proc/<pid>/net/../fd): so a place anywhere past the
        // <pid>, and any .. at all, since where it leads in /proc is not worth working out
        const rest = comps.slice(at + 1);
        if (rest.indexOf("..") >= 0 || rest.slice(1).some(place)) return true;
    }
    // /dev/fd is /proc/self/fd: /dev/fd/N is the command's own stream, but /dev/fd/.. is /proc/self
    for (let at = 0; at + 1 < comps.length; at++)
        if (comps[at] === "dev" && /^(fd|stdin|stdout|stderr)$/.test(comps[at + 1])
            && comps.length > at + (comps[at + 1] === "fd" && /^[0-9]+$/.test(comps[at + 2] ?? "") ? 3 : 2)) return true;
    return false;
}
// Spellings of a folder whose place on disk this file cannot tell (a .. step can follow a link, ~+ and $PWD are the
// current folder, ~user another home, a variable past the start is a folder that moves): a home place like .claude
// anywhere after one counts
const UNSURE_PATH = /(^|\/)\.\.(\/|$)|^~[^\/]|^\$(PWD|OLDPWD)(\/|$)|.\/\$/;
// The folders the XDG variables stand for, as home components, for one found past the start of a path
const XDG_COMPONENTS = new Map([["$XDG_CONFIG_HOME", [".config"]], ["$XDG_DATA_HOME", [".local", "share"]],
                                ["$XDG_STATE_HOME", [".local", "state"]], ["$XDG_CACHE_HOME", [".cache"]]]);
// A path's components with its .. steps taken by text (a leading .. stays)
function dropDotDots(comps) {
    const out = [];
    for (const c of comps) {
        if (c === ".." && out.length > 0 && out[out.length - 1] !== "..") out.pop();
        else out.push(c);
    }
    return out;
}
// A secret place made of several parts, as written or with the .. steps taken. With a .. and the first part of such a
// place in the path, it counts too: a .. after a link leads somewhere else than the text says
function inSecretPlace(comps) {
    const has = cs => SECRET_PLACES.some(place => {
        for (let at = 0; at + place.length <= cs.length; at++)
            if (place.every((name, k) => componentMatches(cs[at + k], name))) return true;
        return false;
    });
    if (has(comps)) return true;
    if (comps.indexOf("..") < 0) return false;
    if (has(dropDotDots(comps))) return true;
    return comps.some(c => SECRET_PLACES.some(place => place.length > 1 && componentMatches(c, place[0])));
}
function touchesSecrets(v) {
    // every such place has a dot, is in /proc, or is reached by a glob or a variable
    if (!/[.*?\[$]|id_|proc|\/fd\//.test(v)) return false;
    const texts = [v];
    const eq = v.indexOf("=");
    if (eq >= 0) texts.push(v.slice(eq + 1));       // --file=PATH, of=PATH
    // a path inside a program's text (jq's {search: "~/.docker"}) or a list of them
    const pieces = v.split(/["'{};\s]+/);
    if (pieces.length > 1) for (const piece of pieces) if (piece.length > 0) texts.push(piece);
    for (const text of texts) {
        const p = homePath(text.replace(/^[@<>]+/, ""));       // curl's @file
        const comps = [].concat(...p.split("/").filter(c => c.length > 0).map(c => XDG_COMPONENTS.get(c) || [c]));
        if (comps.some(c => SECRET_NAMES.test(c))) return true;
        if (procSecret(comps)) return true;
        if (UNSURE_PATH.test(p) && comps.some(c => SECRET_HOME_PLACES.some(place => componentMatches(c, place[0])))) return true;
        if (inSecretPlace(comps)) return true;
        const inHome = homeComponents(p);
        if (inHome)
            for (const place of SECRET_HOME_PLACES)
                if (place.length <= inHome.length && place.every((name, k) => componentMatches(inHome[k], name))) return true;
    }
    return false;
}

// Top-level folders that hold homes, other disks, sockets or every process's files
const WALK_ROOTS = ["home", "root", "proc", "run", "mnt", "media", "sys"];
// A folder a tree-walking read must not start in: the home (so the current folder too), "/", what holds homes, and
// every folder that holds a secret place. What can't be judged (.., a variable, ~user) counts
function walkRisky(v) {
    const p = homePath(v);
    if (p.indexOf("$") >= 0 || /(^|\/)\.\.(\/|$)/.test(p)) return true;
    if (p[0] === "~" && p !== "~" && p[1] !== "/") return true;
    const comps = homeComponents(p);
    if (comps === null) {
        const first = p.split("/").filter(c => c.length > 0)[0];
        return first === undefined || WALK_ROOTS.some(r => componentMatches(first, r));
    }
    if (comps.length === 0) return true;
    return SECRET_PLACES.concat(SECRET_HOME_PLACES)
        .some(place => comps.length < place.length && comps.every((c, k) => componentMatches(c, place[k])));
}
// An operand whose glob goes through folders (a/*/b), starting in such a folder
function globWalk(v) {
    if (!/[*?\[]/.test(v)) return false;
    const comps = v.split("/");
    let at = 0;
    while (!/[*?\[]/.test(comps[at])) at += 1;
    if (at === comps.length - 1) return false;
    return walkRisky(comps.slice(0, at).join("/") || (v[0] === "/" ? "/" : "."));
}

const SYSTEM_DIRS = /^\/(etc|boot|usr|dev|sys|proc|bin|sbin|lib|lib64|efi|var|opt|srv)(\/|$)/;
const HARMLESS_DEVICES = /^\/dev\/(null|stdout|stderr|tty|fd\/[0-9]+)$/;
// bash opens a connection for these, in either direction
const NET_DEVICES = /^\/dev\/(tcp|udp)(\/|$)/;
// An absolute path that ends up in a system directory, with its .. steps taken
function isSystemPath(v) {
    const comps = homePath(v).split("/");
    if (comps[0] !== "" && comps[0] !== "~") return false;
    const at = comps[0] === "~" ? ["home", "~"] : [];
    for (const c of comps.slice(1)) {
        if (c === "..") at.pop();
        else if (c !== "" && c !== ".") at.push(c);
    }
    const p = "/" + at.join("/");
    return SYSTEM_DIRS.test(p) && !HARMLESS_DEVICES.test(p);
}

// Flags and operands of a command's arguments: short letters together, long names without their value (a loose
// reading, used to find what makes a command worse; what makes it "read" goes through parseOpts)
function splitArgs(args) {
    const out = { short: "", long: [], ops: [] };
    let onlyOps = false;
    for (const a of args) {
        if (onlyOps || a === "-" || a[0] !== "-") out.ops.push(a);
        else if (a === "--") onlyOps = true;
        else if (a[1] === "-") out.long.push(a.split("=")[0]);
        else out.short += a.slice(1);
    }
    return out;
}
// One of these long options is given, in full or cut short (getopt takes --outp for --output)
function hasLong(parsed, names) {
    return parsed.long.some(l => names.some(n => n.indexOf(l) === 0));
}

// ---- The read-only list. A command is "read" only when it is on this list and every option on the line is one its
// entry names: flags is the short letters that take no value, valued the short letters that take one (the rest of
// the bundle, or the next argument), longs the long options ("name", "name=" with a value, "name=?" with a value
// only after =, "name=2" with two values). Anything else on the line (an unknown or shortened option, a value that
// looks like an option) makes it "write": an option nobody listed can write a file or run a program
function grammar(flags, valued, longs, extra) {
    const g = { flags: flags, valued: valued || "", long: {}, numeric: false, noEnd: false, safeGlob: false };
    for (const l of (longs ? longs.split(" ") : [])) {
        const eq = l.indexOf("="), kind = eq < 0 ? 0 : l.slice(eq) === "=" ? 1 : l.slice(eq) === "=?" ? 2 : 3;
        g.long["=" + (eq < 0 ? l : l.slice(0, eq))] = kind;
    }
    if (extra) for (const k in extra) g[k] = extra[k];
    return g;
}
const NUMBER_FLAG = /^-[0-9]+(\.[0-9]+)?$/;
// args read with a grammar: ok is false for anything the grammar does not name. has holds the options given ("-x",
// "--name"), ops the operands. Options count wherever they are on the line, bundles letter by letter
function parseOpts(args, g) {
    const out = { ok: true, has: {}, ops: [] }, bad = { ok: false, has: {}, ops: [] };
    // a separate value that looks like an option may be one to the program (when it takes its value optionally)
    const value = v => v !== undefined && !(v.length > 1 && v[0] === "-" && !NUMBER_FLAG.test(v));
    let only = false;
    for (let i = 0; i < args.length; i++) {
        const a = args[i];
        if (only || a === "-" || a === "" || a[0] !== "-") {
            // a glob can turn into a file name that starts with "-"
            if (!only && !g.safeGlob && /^[*?\[]/.test(a)) return bad;
            out.ops.push(a);
        } else if (a === "--") {
            if (g.noEnd) return bad;
            only = true;
        } else if (g.numeric && NUMBER_FLAG.test(a)) {
            out.has["-0"] = true;
        } else if (a[1] === "-") {
            const eq = a.indexOf("="), name = eq < 0 ? a.slice(2) : a.slice(2, eq), kind = g.long["=" + name];
            if (kind === undefined || (eq >= 0 && kind === 0)) return bad;
            if (eq < 0 && kind === 1) { if (!value(args[i + 1])) return bad; i += 1; }
            if (eq < 0 && kind === 3) { if (!value(args[i + 1]) || !value(args[i + 2])) return bad; i += 2; }
            out.has["--" + name] = true;
        } else {
            for (let k = 1; k < a.length; k++) {
                const c = a[k];
                if (g.valued.indexOf(c) >= 0) {
                    if (k + 1 >= a.length) { if (!value(args[i + 1])) return bad; i += 1; }
                    out.has["-" + c] = true;
                    break;
                }
                if (g.flags.indexOf(c) < 0) return bad;
                out.has["-" + c] = true;
            }
        }
    }
    return out;
}
function hasAny(o, names) {
    return names.some(n => o.has[n] === true);
}

// Programs that run the command given to them: looked through, and never "read"
const WRAPPERS = {
    command: [], builtin: [], nohup: [], time: ["-o", "-f"], nice: ["-n"], ionice: ["-c", "-n", "-p"], setsid: [],
    stdbuf: ["-i", "-o", "-e"], timeout: ["-s", "-k"], env: ["-u", "-C"], xargs: ["-I", "-n", "-P", "-d", "-L", "-s", "-a", "-E"],
    busybox: [], toybox: [], chronic: [], unbuffer: [],
    // caelestia4: more that run the rest of the line with its stdin (curl ... | strace bash is a shell fed a download)
    strace: ["-o", "-e", "-p", "-s", "-u", "-E", "-a", "-b", "-I", "-O", "-P", "-S", "-X", "-U"],
    ltrace: ["-o", "-e", "-p", "-s", "-u", "-a", "-n", "-l", "-F", "-w", "-x", "-A", "-D", "-E", "-L"], catchsegv: [],
    fakeroot: ["-l", "-s", "-i", "-b"], torsocks: ["-u", "-p", "-a", "-P"], proxychains: ["-f"], proxychains4: ["-f"],
    "dbus-run-session": ["--config-file", "--dbus-daemon"], "systemd-inhibit": ["--what", "--who", "--why", "--mode"], firejail: [],
    // caelestia4: scheduling, namespace and limit wrappers (curl ... | taskset 1 bash is a shell fed a download too)
    taskset: [], chrt: ["-T", "-P", "-D", "--sched-runtime", "--sched-period", "--sched-deadline"],
    unshare: ["-S", "-G", "-R", "-w", "--setuid", "--setgid", "--root", "--wd", "--propagation", "--setgroups",
              "--map-user", "--map-group", "--map-users", "--map-groups"],
    setpriv: ["--reuid", "--regid", "--ruid", "--euid", "--rgid", "--egid", "--groups", "--inh-caps", "--ambient-caps",
              "--bounding-set", "--securebits", "--pdeathsig", "--selinux-label", "--apparmor-profile", "--landlock-access",
              "--landlock-rule", "--seccomp-filter"],
    prlimit: ["-p", "--pid", "-o", "--output"], flock: ["-w", "--wait", "--timeout", "-E", "--conflict-exit-code"],
};
// caelestia4: wrappers that take this many plain words before the command (taskset's mask, chrt's priority, flock's
// lock file); for these, a number is such a word and not skipped as one (taskset 1 bash runs bash)
const WRAPPER_OPERANDS = { taskset: 1, chrt: 1, flock: 1, unshare: 0, setpriv: 0, prlimit: 0 };
// caelestia4: a script operand that is the program's own stdin (bash /dev/stdin reads its program from the pipe)
function stdinScript(ops) {
    const first = ops.filter(o => o !== "-")[0];
    return first !== undefined && /^\/(dev\/(stdin|fd\/0)|proc\/(self|thread-self)\/fd\/0)$/.test(first.replace(/\/+/g, "/"));
}
// Where the command a wrapper runs starts among its words (the length when there is none)
function wrappedAt(ws, valued, operands) {
    let j = 1;
    if (operands !== undefined) {
        for (; j < ws.length; j++) {
            const a = ws[j].v;
            if (valued.indexOf(a) >= 0) j += 1;
            else if (a[0] === "-") continue;
            else if (operands > 0) operands -= 1;
            else break;
        }
        return Math.min(j, ws.length);
    }
    for (; j < ws.length; j++) {
        const a = ws[j].v;
        if (valued.indexOf(a) >= 0) j += 1;
        else if (!(a[0] === "-" || isAssignment(ws[j]) || /^[0-9.]+[smhd]?$/.test(a))) break;
    }
    return Math.min(j, ws.length);
}
const SHELLS = ["bash", "sh", "zsh", "fish", "dash", "ksh", "csh", "tcsh", "ash"];
const INTERPRETERS = ["python", "python2", "python3", "pypy", "pypy3", "node", "nodejs", "deno", "bun", "perl", "ruby",
                      "lua", "luajit", "php", "Rscript", "tclsh", "osascript"];
const KEYWORDS = ["if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac", "select",
                  "function", "coproc", "[[", "!", "{", "}"];
const DOWNLOADERS = ["curl", "wget", "aria2c", "http", "https", "xh", "nc", "ncat", "netcat", "socat", "fetch"];
// Programs that open a connection (a name looked up is one: it carries text out): never "read"
const NETWORK_TOOLS = DOWNLOADERS.concat(["ssh", "scp", "sftp", "telnet", "ftp", "ping", "dig", "host", "nslookup", "drill",
                                          "resolvectl", "getent", "traceroute", "tracepath", "mtr", "whois", "nmap",
                                          "checkupdates"]);

function isInterpreter(name) {
    return INTERPRETERS.indexOf(name) >= 0 || /^python[0-9.]+$/.test(name);
}

const LS_LONG = "all almost-all human-readable si recursive reverse directory classify=? file-type inode numeric-uid-gid"
    + " no-group size dereference literal escape quote-name group-directories-first full-time author kibibytes zero"
    + " context color=? sort= time= time-style= block-size= format= indicator-style= quoting-style= hide= ignore="
    + " width= tabsize= hyperlink=?";
const GREP_LONG = "extended-regexp fixed-strings basic-regexp perl-regexp ignore-case no-ignore-case word-regexp"
    + " line-regexp invert-match count files-with-matches files-without-match quiet silent no-messages with-filename"
    + " no-filename line-number only-matching byte-offset text recursive dereference-recursive null null-data"
    + " initial-tab line-buffered color=? colour=? regexp= file= max-count= after-context= before-context= context="
    + " include= exclude= exclude-dir= label= binary-files=";
const RG_LONG = "line-number no-line-number ignore-case smart-case case-sensitive fixed-strings word-regexp line-regexp"
    + " invert-match count count-matches files-with-matches files-without-match with-filename no-filename only-matching"
    + " hidden no-ignore no-ignore-vcs follow text files json no-heading heading column vimgrep multiline trim null"
    + " stats pretty no-messages color= colors= glob= iglob= type= type-not= max-count= max-depth= max-columns="
    + " regexp= file= after-context= before-context= context= sort= sortr= threads= replace= encoding= max-filesize=";
const HASH = grammar("bctwz", "", "binary check text quiet status warn strict zero ignore-missing tag", { safeGlob: true });
const NONE = grammar("", "", "");
const recursive = o => hasAny(o, ["-r", "-R", "--recursive", "--dereference-recursive"]);
// ops less the pattern, which is the first one unless an option gave it
const searchPaths = o => hasAny(o, ["-e", "-f", "--regexp", "--file", "--files"]) ? o.ops : o.ops.slice(1);
const GREP = grammar("EFGPiywxvcLlqsHhnobaIrRzUTZ", "efmABC", GREP_LONG,
                     { numeric: true, safeGlob: true, walk: o => recursive(o) ? searchPaths(o) : null });
// walk gives where a command that goes through folders starts (none: the current folder), check a result that
// replaces "read"
const READ = {
    ls: grammar("aAbBcCdfFgGhHiklLmnNopqQrRsStuUvxXZ1", "IwT", LS_LONG, { safeGlob: true, walk: o => recursive(o) ? o.ops : null }),
    cat: grammar("AbeEnstTuv", "", "show-all number-nonblank show-ends number squeeze-blank show-tabs show-nonprinting", { safeGlob: true }),
    head: grammar("qvz", "nc", "lines= bytes= quiet silent verbose zero-terminated", { numeric: true, safeGlob: true }),
    tail: grammar("qvzfF", "ncs", "lines= bytes= follow=? quiet silent verbose zero-terminated retry pid= sleep-interval=", { numeric: true, safeGlob: true }),
    wc: grammar("clmwL", "", "bytes chars lines words max-line-length", { safeGlob: true }),
    grep: GREP, egrep: GREP, fgrep: GREP,
    rg: grammar("nNiSsFwxvclHIoUuaLp", "eABCgtTmMjdfrE", RG_LONG, { walk: searchPaths }),
    stat: grammar("LftZ", "c", "dereference file-system terse format= printf=", { safeGlob: true }),
    file: grammar("bLhikNnrs0", "", "brief dereference no-dereference mime mime-type mime-encoding keep-going"),
    df: grammar("ahHiklPT", "Btx", "all human-readable si inodes local portability print-type total block-size= type= exclude-type= output=?"),
    du: grammar("0aAbcDhHklLmPsSx", "Bdt", "all apparent-size bytes total dereference-args human-readable si summarize separate-dirs"
                + " one-file-system null count-links dereference no-dereference max-depth= block-size= threshold= exclude= time=? time-style=",
                { safeGlob: true, walk: o => o.ops }),
    tree: grammar("adfiplsugDFhCnNqQrtUvxJX", "LPI", "dirsfirst noreport gitignore prune du si inodes device filelimit= charset=", { walk: o => o.ops }),
    diff: grammar("abBdEeiNnpqrstTuwyZc", "UCIxLW", "brief recursive unified=? context=? ignore-case ignore-all-space ignore-space-change"
                  + " ignore-blank-lines side-by-side new-file text report-identical-files minimal strip-trailing-cr"
                  + " suppress-common-lines no-dereference color=? exclude= label= width=",
                  // -N prints whole files found on one side only, and two folders without it compare same-named files
                  { numeric: true, safeGlob: true, walk: o => o.ops }),
    cmp: grammar("bls", "in", "print-bytes verbose quiet silent ignore-initial= bytes=", { safeGlob: true }),
    free: grammar("bkmghwtlLv", "", "bytes kibi mebi gibi kilo mega giga human wide total lohi si"),
    uptime: grammar("ps", "", "pretty since"),
    uname: grammar("asnrvmpio", "", "all kernel-name nodename kernel-release kernel-version machine processor hardware-platform operating-system"),
    whoami: NONE, groups: NONE, lsmod: NONE, rev: NONE,
    id: grammar("agGnruzZ", "", "group groups name real user zero context"),
    // BSD letters without a dash: e (and E) would add every process's environment
    ps: grammar("AaedfFlLjHTwxyZMc", "opuUgGCtq", "forest no-headers headers sort= pid= ppid= user= format= cols= columns= width= lines= rows=",
                { check: o => o.ops.every(x => /^[aAxufwlhjvrTcnmS]+$/.test(x)) ? null : result("write", WHY.option) }),
    pgrep: grammar("lafxnovic", "duUgGPts", "list-name list-full full exact newest oldest inverse count ignore-case delimiter= euid= uid= parent= pgroup= group= session= terminal="),
    pidof: grammar("scqwxz", "oS", ""),
    printenv: grammar("0", "", "null"),
    pwd: grammar("LP", "", "logical physical"),
    which: grammar("a", "", "all skip-alias skip-dot skip-tilde show-dot show-tilde"),
    whereis: grammar("bmsul", "", ""),
    type: grammar("aftpP", "", ""),
    jq: grammar("rcesnSMCjaR", "", "raw-output compact-output exit-status slurp null-input sort-keys monochrome-output color-output"
                + " join-output ascii-output raw-input tab seq stream args jsonargs indent= arg=2 argjson=2",
                // a program can load a file as data or code: import "f" as $x {search: "DIR"}, include
                { check: o => o.ops.some(x => /\b(import|include|modulemeta|get_search_list)\b/.test(x)) ? result("write", WHY.code) : null }),
    sort: grammar("bdfghiMnRrVcCmsuz", "ktS", "ignore-leading-blanks dictionary-order ignore-case general-numeric-sort human-numeric-sort"
                  + " ignore-nonprinting month-sort numeric-sort random-sort reverse version-sort check=? merge stable unique"
                  + " zero-terminated key= field-separator= buffer-size= sort= parallel="),
    // a second operand is the file it writes
    uniq: grammar("cdDiuz", "fsw", "count repeated all-repeated=? ignore-case unique zero-terminated skip-fields= skip-chars= check-chars= group=?",
                  { check: o => o.ops.length >= 2 ? result("write", WHY.files) : null }),
    cut: grammar("nsz", "bcfd", "bytes= characters= fields= delimiter= complement only-delimited output-delimiter= zero-terminated", { safeGlob: true }),
    tr: grammar("cCdst", "", "complement delete squeeze-repeats truncate-set1", { safeGlob: true }),
    tac: grammar("br", "s", "before regex separator=", { safeGlob: true }),
    nl: grammar("p", "bdfhilnsvw", "", { safeGlob: true }),
    column: grammar("txLJ", "socN", "table json fillrows separator= output-separator= columns= table-columns="),
    fold: grammar("bs", "w", "bytes spaces width=", { numeric: true, safeGlob: true }),
    seq: grammar("w", "fs", "equal-width format= separator=", { numeric: true }),
    basename: grammar("az", "s", "multiple zero suffix=", { safeGlob: true }),
    dirname: grammar("z", "", "zero", { safeGlob: true }),
    realpath: grammar("eLmPqsz", "", "canonicalize-existing canonicalize-missing logical physical quiet strip no-symlinks zero relative-to= relative-base=", { safeGlob: true }),
    readlink: grammar("fnemqsvz", "", "canonicalize canonicalize-existing canonicalize-missing no-newline quiet silent verbose zero", { safeGlob: true }),
    nproc: grammar("", "", "all ignore="),
    lscpu: grammar("abcJxyB", "", "all online offline json hex physical bytes extended=? parse=? caches=?"),
    lsblk: grammar("abdDfiJlmnOpPrStz", "oxeIw", "all bytes nodeps discard fs ascii json list perms noheadings output-all paths pairs raw scsi topology tree=? output= sort= exclude= include="),
    lsusb: grammar("vt", "sd", "verbose tree"),
    lspci: grammar("vkxbnmtD", "sd", ""),                   // -q asks a server on the network
    findmnt: grammar("AaDfiJklmnPrsuvy", "oOStTM", "all ascii df json list noheadings pairs raw fstab mtab kernel real output= types= source= target= mountpoint="),
    md5sum: HASH, sha1sum: HASH, sha224sum: HASH, sha256sum: HASH, sha384sum: HASH, sha512sum: HASH,
    b3sum: grammar("c", "", "check no-names raw quiet num-threads= length=", { safeGlob: true }),
    locale: grammar("amkcv", "", "all-locales charmaps keyword-name category-name verbose"),
    who: grammar("abdHlmpqrsTtuw", "", "all boot dead heading login count runlevel short time mesg users"),
    w: grammar("hsufoi", "", "no-header short from old-style ip-addr"),
    tty: grammar("s", "", "silent quiet"),
    sensors: grammar("Afuj", "", "no-adapter fahrenheit json"),
    "fc-list": grammar("vbq", "f", "verbose brief quiet format="),
    "fc-match": grammar("savb", "f", "sort all verbose brief format="),
    od: grammar("bcdfilosxv", "AjNStw", "output-duplicates address-radix= skip-bytes= read-bytes= format= width=?", { safeGlob: true }),
    hexdump: grammar("bcCdovx", "nse", "canonical no-squeezing length= skip=", { safeGlob: true }),
    strings: grammar("af", "nte", "all print-file-name bytes= radix= encoding=", { numeric: true, safeGlob: true }),
    sleep: grammar("", "", "", { check: o => o.ops.every(x => /^[0-9.]+[smhd]?$/.test(x)) ? null : result("write", WHY.option) }),
    // a page given as a file is formatted from that file
    man: grammar("", "", "", { noEnd: true, check: o => o.ops.some(x => x.indexOf("/") >= 0) ? result("write", WHY.code) : null }),
    whatis: grammar("", "", "", { noEnd: true }),
    apropos: grammar("", "", "", { noEnd: true }),
};
// Their arguments are text or tests: nothing on the line is an option that writes or runs
const READ_ANY = ["echo", "printf", "true", "false", "test", "["];
const WRITE_FILES = ["tee", "cp", "mv", "mkdir", "touch", "ln", "install", "rmdir", "unlink", "truncate", "patch",
                     "unzip", "zip", "gzip", "gunzip", "xz", "zstd", "bzip2", "rsync", "chgrp", "chattr", "setfacl",
                     "notify-send", "xdg-open", "wl-copy"];
// Readers that are kept off the read list: each has options that write a file or run a program, in more spellings
// than a list can hold (zstdcat -o, tar --to-command, a remote archive name)
const OFF_LIST = ["zcat", "xzcat", "bzcat", "zstdcat", "lz4cat", "lzcat", "gzcat", "zgrep", "xzgrep", "zstdgrep", "bzgrep",
                  "zipinfo", "zless", "zmore", "xzless", "zdiff", "tar", "bsdtar", "7z", "7za", "unrar", "cpio", "ar", "less", "more"];
const DISK_TOOLS = ["mke2fs", "mkswap", "wipefs", "shred", "fdisk", "sfdisk", "cfdisk", "gdisk", "sgdisk", "parted",
                    "blkdiscard", "cryptsetup", "badblocks", "mkinitcpio"];
const SECRET_TOOLS = ["gpg", "gpg2", "gpgconf", "gpg-agent", "gpg-connect-agent", "gpgsm", "ssh-keygen", "ssh-add",
                      "ssh-agent", "ssh-copy-id", "secret-tool", "keyring", "gnome-keyring", "gnome-keyring-daemon",
                      "seahorse", "kwallet-query", "kwalletcli", "pass", "gopass", "keyctl", "age", "openssl"];
const ROOT_TOOLS = ["sudo", "doas", "pkexec", "su", "run0", "sudoedit", "visudo"];
// caelestia4: the options of these that take a value (the next word), so the command they run is found
const ROOT_VALUED = { sudo: ["-u", "-g", "-C", "-D", "-h", "-p", "-r", "-t", "-T", "-U", "-R", "--user", "--group",
    "--close-from", "--chdir", "--host", "--prompt", "--role", "--type", "--command-timeout", "--other-user", "--chroot"],
    doas: ["-u", "-C"], pkexec: ["--user"], run0: ["-u", "--user", "-g", "--group", "-D", "--chdir", "--setenv",
    "--unit", "--property", "--description", "--slice", "--nice", "--machine", "--background"] };
const POWER_TOOLS = ["shutdown", "reboot", "poweroff", "halt", "init", "telinit", "kexec"];
const SYSTEM_TOOLS = ["umount", "modprobe", "rmmod", "insmod", "swapon", "swapoff", "useradd", "userdel", "usermod",
                      "groupadd", "groupdel", "passwd", "chsh", "chpasswd", "ufw", "iptables", "nft", "localectl",
                      "grub-install", "grub-mkconfig", "bootctl", "efibootmgr", "pacman-key", "makepkg", "dkms",
                      "crontab", "systemd-run", "udevadm", "rfkill", "setcap"];
// Programs that type, click or move the pointer in the running session (ydotoold has uinput access on this desktop,
// so any of them can drive the user's own keyboard and mouse)
const INPUT_TOOLS = ["ydotool", "wtype", "dotool", "dotoolc", "wlrctl", "xdotool"];

const SYSTEMCTL_POWER = ["poweroff", "reboot", "suspend", "hibernate", "halt", "kexec", "hybrid-sleep",
                         "suspend-then-hibernate", "soft-reboot", "emergency", "rescue", "exit", "default", "isolate",
                         "switch-root"];
const SYSTEMCTL_READ = ["status", "show", "is-active", "is-enabled", "is-failed", "is-system-running", "cat",
                        "get-default", "show-environment"];
// The options of systemctl, loginctl, timedatectl and hostnamectl that only choose what is shown. -H and -M are
// named so that the verb is still found; they reach another machine, so the line is not "read"
const SYSTEMD = grammar("alqr", "tpPnoHM", "user system no-pager no-legend all full value quiet plain failed recursive reverse after"
                        + " before show-types with-dependencies no-ask-password legend= type= property= lines= output= state="
                        + " host= machine=", { noEnd: true });
const REMOTE = ["-H", "-M", "--host", "--machine"];
const HYPRCTL_READ = ["monitors", "workspaces", "activeworkspace", "workspacerules", "clients", "devices", "decorations",
                      "binds", "activewindow", "layers", "version", "splash", "getoption", "cursorpos", "animations",
                      "instances", "layouts", "configerrors", "rollinglog", "locked", "descriptions", "submap",
                      "systeminfo", "globalshortcuts", "getprop", "status"];
const HYPRCTL_CHANGES = ["dispatch", "keyword", "reload", "kill", "setcursor", "seterror", "setprop", "notify",
                         "dismissnotify", "output", "plugin", "switchxkblayout", "hyprpaper", "hyprsunset", "eval", "repl"];

// Programs that can be "system" or "danger" (looked for among the arguments of a wrapper or an unknown program)
const BAD_NAMES = ["rm", "dd", "chmod", "chown", "systemctl", "loginctl", "hyprctl", "kill", "pkill", "killall", "skill",
                   "killall5", "git", "pacman", "yay", "paru", "pamac", "pikaur", "mount", "sysctl", "timedatectl",
                   "hostnamectl", "hostname", "date", "nmcli", "ip", "bluetoothctl", "flatpak", "pip", "pip3", "pipx",
                   "npm", "pnpm", "yarn", "cargo", "gem", "go", "uv", "qs", "quickshell", "journalctl", "find", "tee"]
    .concat(ROOT_TOOLS, SHELLS, DISK_TOOLS, SECRET_TOOLS, POWER_TOOLS, SYSTEM_TOOLS, INPUT_TOOLS,
            Object.keys(WRAPPERS));
const BAD_SET = {};
for (const bad of BAD_NAMES) BAD_SET["=" + bad] = true;
function canBeBad(name) {
    return BAD_SET["=" + name] === true || /^(mkfs|kwallet)/.test(name);
}

function result(tier, reason, extra) {
    const r = { tier: tier, reasons: reason ? [reason] : [], known: true, opaque: false, name: "", stdinCode: false, download: false };
    if (extra) for (const k in extra) r[k] = extra[k];
    return r;
}

// A command on the read list, by its grammar; null for any other
function readTier(name, args) {
    if (READ_ANY.indexOf(name) >= 0) return result("read");
    const g = own(READ, name);
    if (g === undefined) return null;
    const o = parseOpts(args, g);
    if (!o.ok) return result("write", WHY.option);
    const other = g.check ? g.check(o) : null;
    if (other) return other;
    const starts = g.walk ? g.walk(o) : null;
    if (starts && (starts.length === 0 ? ["."] : starts).some(walkRisky)) return result("write", WHY.walk);
    return result("read");
}

// caelestia4: bash evaluates the array subscript of a variable name these builtins are given, and a subscript runs
// code: test -v 'x[$(cmd)]' and [ -v 'x[$(cmd)]' ] run cmd (-R too, through a nameref). printf -v assigns any
// variable, PATH too, and its name takes a subscript as well. True when the words (after the command) do so or could:
// printf with -v; test or [ with -v or -R and any other word that holds [, $ or a backquote or is a variable's value
// (whose value can name x[y], and y's value is evaluated in turn); and test or [ with a variable's value (which can be
// -v) next to a word that holds [, $( or a backquote
// An unquoted glob is the file names it matches, before test runs: a file named x[$(cmd)] (no slash needed) is such a
// subscript, and a glob that can match -v or -R (or expand to several words) can be the operator too
function varOperand(name, ws) {
    if (name === "printf") return ws.length > 0 && (/^-v/.test(ws[0].v) || ws[0].exp || ws[0].glob);
    // a glob that can be -v or -R is the operator and, with the other names it matches, an operand at once
    if (ws.some(w => w.glob && (globMayMatch(w.v, "-v") || globMayMatch(w.v, "-R")))) return true;
    const opAt = ws.findIndex(w => !w.exp && !w.glob && (w.v === "-v" || w.v === "-R"));
    if (opAt >= 0) return ws.some((w, k) => k !== opAt && (w.exp || w.glob || /[\[$`]/.test(w.v)));
    const expAt = ws.findIndex(w => w.exp);
    return expAt >= 0 && ws.some((w, k) => k !== expAt && (w.glob || /[\[`]|\$\(/.test(w.v)));
}

// Whether a file name glob (*, ?, [...] with ! or ^) can match text; one that can't be read is taken as matching
function globMayMatch(glob, text) {
    if (glob.includes("[:") || glob.includes("[=") || glob.includes("[.")) return true;   // classes: taken as matching
    let re = "";
    for (let i = 0; i < glob.length; i++) {
        const c = glob[i];
        if (c === "*") re += "[^]*";
        else if (c === "?") re += "[^]";
        else if (c === "[") {
            let j = i + 1;
            if (glob[j] === "!" || glob[j] === "^") j += 1;
            if (glob[j] === "]") j += 1;
            while (j < glob.length && glob[j] !== "]") j += 1;
            if (j >= glob.length) { re += "\\["; continue; }
            let body = glob.slice(i + 1, j);
            const neg = body[0] === "!" || body[0] === "^";
            if (neg) body = body.slice(1);
            re += "[" + (neg ? "^" : "") + body.replace(/[\\\]\[^]/g, "\\$&") + "]";
            i = j;
        } else re += c.replace(/[.*+?^${}()|[\]\\\/]/g, "\\$&");
    }
    try { return new RegExp("^" + re + "$").test(text); } catch (e) { return true; }
}

// git is never "read": status, log and diff run the programs a repository's own config names (fsmonitor, textconv,
// a pager), so a look into a folder someone else prepared runs their code
function gitTier(args) {
    let i = 0;
    for (; i < args.length && args[i][0] === "-"; i++)
        if (["-C", "--git-dir", "--work-tree", "-c", "--config-env", "--exec-path"].indexOf(args[i]) >= 0) i += 1;
    const sub = args[i] ?? "";
    // an option before the subcommand may take a value this does not know of: then any "push" counts
    const at = sub === "push" ? i : i > 0 ? args.indexOf("push") : -1;
    if (at >= 0) {
        const p = splitArgs(args.slice(at + 1));
        const forced = /[fd]/.test(p.short) || hasLong(p, ["--force", "--force-with-lease", "--force-if-includes", "--mirror", "--delete", "--prune"])
            || p.ops.some(o => o[0] === "+" || o[0] === ":");
        return forced ? result("danger", WHY.forcePush) : result("write", WHY.network);
    }
    const looks = ["", "status", "log", "diff", "show", "describe", "blame", "ls-files", "rev-parse", "shortlog", "grep",
                   "cat-file", "ls-tree", "rev-list", "help", "version"].indexOf(sub) >= 0;
    return result("write", looks ? WHY.gitRuns : WHY.git);
}

// systemctl and its family: the verb is the first operand of a line whose every option is known. With an option that
// is not, any word may be the verb
function systemdTier(args, power, reads, why) {
    const o = parseOpts(args, SYSTEMD);
    if (!o.ok) return args.some(power) ? result("danger", WHY.power) : result("system", WHY.option);
    const verb = o.ops[0] ?? "";
    if (power(verb)) return result("danger", /^(lock-|unlock-|terminate-|kill-)/.test(verb) ? WHY.session : WHY.power);
    if (!reads(verb)) return result("system", why);
    return hasAny(o, REMOTE) ? result("write", WHY.network) : result("read");
}

function hyprctlTier(given) {
    // hyprctl takes its flags anywhere on the line and sends the rest as one request: "dispatch exec x" in one
    // argument is the same request, and with --batch the request is several, split at ";"
    let batch = false, odd = false, free = false;
    const words = [];
    for (let i = 0; i < given.length; i++) {
        const a = given[i];
        const flag = !free && a[0] === "-" && !NUMBER_FLAG.test(a);
        if (flag && a === "--") { free = true; continue; }
        if (flag && a === "--batch") { batch = true; continue; }
        if (flag && (a === "-i" || a === "--instance")) { i += 1; continue; }
        if (flag && ["-j", "-q", "--quiet", "-h", "--help"].indexOf(a) >= 0) continue;
        if (flag) odd = true;                           // its words are still looked at
        for (const w of a.split(/\s+/)) if (w.length > 0) words.push(w);
    }
    // "j/monitors": what is before the first slash is flags to Hyprland, whatever it holds
    const bare = w => w.slice(w.indexOf("/") + 1);
    let worst = odd ? result("system", WHY.option) : result("read");
    const raise = (tier, why) => { if (TIERS.indexOf(tier) > TIERS.indexOf(worst.tier)) worst = result(tier, why); };
    for (const request of (batch ? words.join(" ").split(";") : [words.join(" ")])) {
        const ws = request.split(/\s+/).filter(w => w.length > 0);
        if (ws.length > 0 && HYPRCTL_READ.indexOf(ws[0].replace(/^[a-z]*\//, "")) < 0) raise("system", WHY.desktop);
        // a word that changes something, wherever it is: nobody here knows how Hyprland reads the words after a verb
        for (let k = 0; k < ws.length; k++) {
            const w = bare(ws[k]), next = bare(ws[k + 1] ?? "");
            const runs = (w === "dispatch" && /^(exit|dpms|exec|execr)$/.test(next))
                || (w === "keyword" && /exec/.test(ws.slice(k + 1).join(" "))) || w === "eval" || w === "repl";   // Lua, run by Hyprland
            if (runs) raise("danger", WHY.hyprExec);
            else if (HYPRCTL_CHANGES.indexOf(w) >= 0 || HYPRCTL_CHANGES.indexOf(ws[k]) >= 0) raise("system", WHY.desktop);
        }
    }
    return worst;
}

const PACMAN_QUERY = grammar("QcdegiklmnopqstuvT", "", "query changelog deps explicit groups info check list foreign native owns file"
                             + " quiet search unrequired upgrades verbose deptest color=", { noEnd: true });
const PACMAN_SEARCH = grammar("Ssilgq", "", "sync search info list groups quiet color=", { noEnd: true });
const PACMAN_FILES = grammar("Flxq", "", "files list regex quiet machinereadable color=", { noEnd: true });
function pacmanTier(name, args) {
    const p = splitArgs(args);
    const op = (/[QSRUDFTVh]/.exec(p.short) ?? [""])[0];
    const longOp = { "--query": "Q", "--sync": "S", "--remove": "R", "--upgrade": "U", "--database": "D", "--files": "F",
                     "--deptest": "T", "--version": "V", "--help": "h" };
    let o = op;
    for (const l of p.long) if (own(longOp, l)) o = longOp[l];
    // yay, paru and the like are never "read": --save keeps the options of the line (the makepkg, sudo or editor
    // program of the next run) in their config
    if (name !== "pacman") return o === "Q" || o === "T" || o === "V" || o === "h" ? result("write", WHY.notListed) : result("system", WHY.packages);
    if (args.length === 1 && ["-V", "--version", "-h", "--help"].indexOf(args[0]) >= 0) return result("read");
    if ((o === "Q" || o === "T") && parseOpts(args, PACMAN_QUERY).ok) return result("read");
    // searching and showing the sync or file database, without refreshing or downloading anything
    const shows = /[silg]/.test(p.short) || ["--search", "--info", "--list", "--groups"].some(l => p.long.indexOf(l) >= 0);
    if (o === "S" && shows && parseOpts(args, PACMAN_SEARCH).ok) return result("read");
    if (o === "F" && parseOpts(args, PACMAN_FILES).ok) return result("read");
    return result("system", o === "Q" || o === "T" || o === "F" ? WHY.option : WHY.packages);
}

// A verb somewhere in the arguments that changes something (for tools whose reading forms are many)
function hasWord(args, words) {
    return args.some(a => words.indexOf(a) >= 0);
}

// The options before a tool's object or verb: every one in none, or in valued (with the next argument). at is where
// they end; ok is false for any other, and for an option after that point (but for the ones in later)
function leadingOptions(args, none, valued, later) {
    let at = 0, ok = true;
    for (; at < args.length && args[at][0] === "-"; at++) {
        if (valued.indexOf(args[at]) >= 0) at += 1;
        else if (none.indexOf(args[at]) < 0) ok = false;
    }
    at = Math.min(at, args.length);
    if (args.slice(at).some(a => a[0] === "-" && !(later && later.indexOf(a) >= 0))) ok = false;
    return { ok: ok, rest: args.slice(at).filter(a => a[0] !== "-") };
}

function ownScriptTier(name, args) {
    const only = (list, flags) => list.every(a => a[0] !== "-" || flags.indexOf(a) >= 0);
    if (name === "machine-map.py") return only(args, ["--json", "--help", "-h"]) && args.every(a => a[0] === "-") ? result("read") : result("write", WHY.option);
    const sub = args[0] ?? "", rest = args.slice(1);
    if (name === "settings.py")
        return ["list", "get", "describe"].indexOf(sub) >= 0 && only(rest, ["--json", "--changed", "--help", "-h"]) ? result("read") : result("write", WHY.settings);
    return sub === "status" && rest.every(a => a[0] !== "-" || a === "--only" || /^--only=/.test(a) || a === "--help" || a === "-h")
        ? result("read") : result("write", WHY.settings);
}

const FIND_PLAIN = ["-print", "-print0", "-ls", "-prune", "-depth", "-mount", "-xdev", "-follow", "-daystart", "-empty", "-readable",
                    "-writable", "-executable", "-nouser", "-nogroup", "-true", "-false", "-noleaf", "-quit", "-a", "-and",
                    "-o", "-or", "-not", "!", "(", ")", ","];
const FIND_VALUED = ["-name", "-iname", "-path", "-ipath", "-wholename", "-iwholename", "-regex", "-iregex", "-regextype",
                     "-type", "-xtype", "-newer", "-anewer", "-cnewer", "-size", "-mtime", "-atime", "-ctime", "-mmin",
                     "-amin", "-cmin", "-maxdepth", "-mindepth", "-user", "-group", "-uid", "-gid", "-perm", "-links",
                     "-inum", "-samefile", "-lname", "-ilname", "-fstype", "-printf"];
// find with tests and printing only (what runs or writes is judged by the caller); always a walk from its starts
function findReads(args) {
    let k = 0;
    while (k < args.length && /^-[HLP]$/.test(args[k])) k += 1;
    const starts = [];
    for (; k < args.length && args[k][0] !== "-" && ["(", "!", ","].indexOf(args[k]) < 0; k++) starts.push(args[k]);
    for (; k < args.length; k++) {
        if (FIND_VALUED.indexOf(args[k]) >= 0 || /^-newer[aBcmt][aBcmt]$/.test(args[k])) { k += 1; if (k >= args.length) return result("write", WHY.option); }
        else if (FIND_PLAIN.indexOf(args[k]) < 0) return result("write", WHY.option);
    }
    return (starts.length === 0 ? ["."] : starts).some(walkRisky) ? result("write", WHY.walk) : result("read");
}

// The tier of one command: its words after the assignments. scan is false inside another command's arguments, and
// depth counts the wrappers around it (nohup nohup ... is given up on)
function wordsTier(ws, scan, depth) {
    if (ws.length === 0) return result("read");
    if (depth > 16) return result("danger", WHY.incomplete, { opaque: true });
    const first = ws[0].v;
    if (KEYWORDS.indexOf(first) >= 0) return result("danger", WHY.incomplete, { opaque: true });
    const script = isOwnScript(ws[0]);
    const prog = script ? { name: script, odd: false } : program(first), name = prog.name;
    let r = null;

    // The command inside another command's arguments, when it is worse than what is known so far: the word at
    // from, and any later word that names a program (a shell's own eval, exec, source can't be run by a program)
    const inner = (from, base) => {
        let worst = base, looked = 0, stdinCode = false, download = false;
        for (let j = from; j < ws.length; j++) {
            if (j > from && !scan) break;
            if (j > from && !canBeBad(program(ws[j].v).name)) continue;
            // a line with this many programs named in one command's arguments is not judged word by word
            if (++looked > 16) return result("danger", WHY.incomplete, { opaque: true });
            const sub = wordsTier(ws.slice(j), false, depth + 1);
            // caelestia4: the command a wrapper runs keeps its stdin and its name: curl ... | env bash is a shell fed a
            // download, as curl ... | bash is
            if (j === from) { stdinCode = sub.stdinCode; download = sub.download; }
            if (j > from && (!sub.known || TIERS.indexOf(sub.tier) < 2)) continue;   // deeper words: only what is known and bad
            if (TIERS.indexOf(sub.tier) > TIERS.indexOf(worst.tier)) worst = result(sub.tier, sub.reasons[0], { opaque: sub.opaque });
            else if (sub.opaque) worst.opaque = true;
        }
        if (stdinCode) worst.stdinCode = true;
        if (download) worst.download = true;
        return worst;
    };

    // (these come before the arguments are looked at as a whole: a long line of wrappers is judged word by word)
    const second = ws.length > 1 ? ws[1].v : "";
    if (ROOT_TOOLS.indexOf(name) >= 0) {
        // caelestia4: still a shell fed what comes on stdin (curl ... | sudo bash runs a download as root), and the
        // downloader it runs is still one: what it runs is looked at for that, as a wrapper's is
        const at = wrappedAt(ws, own(ROOT_VALUED, name) || []);
        let stdinCode = false, download = false;
        if (at < ws.length && name !== "su") {
            const sub = wordsTier(ws.slice(at), false, depth + 1);
            stdinCode = sub.stdinCode;
            download = sub.download;
        } else {
            // sudo -s and -i with no command, and su with no -c, start a shell that reads its program from stdin
            const opts = ws.slice(1).map(w => w.v);
            stdinCode = name === "su" ? !opts.some(a => /^-[A-Za-z]*c|^--command|^--session-command/.test(a))
                : (name === "sudo" || name === "doas") && at >= ws.length && opts.some(a => /^-[A-Za-z]*[si]|^--(shell|login)$/.test(a));
        }
        return result("danger", WHY.root, { name: name, stdinCode: stdinCode, download: download });
    }
    if (name === "eval" || name === "exec" || name === "source" || name === ".") return result("danger", WHY.incomplete, { opaque: true, name: name });
    const wrapper = own(WRAPPERS, name);
    if (wrapper !== undefined && !(name === "command" && (second === "-v" || second === "-V"))) {
        // env -S splits a string into a command
        for (let j = 1; j < ws.length && name === "env"; j++) {
            if (/^(-[A-Za-z]*S|--split-string)/.test(ws[j].v)) return result("danger", WHY.incomplete, { opaque: true, name: name });
            if (ws[j].v[0] !== "-" && !isAssignment(ws[j])) break;
        }
        // flock -c runs its string with sh -c
        if (name === "flock" && ws.slice(1, wrappedAt(ws, wrapper, 1) + 1).some(w => /^-[A-Za-z]*c|^--com/.test(w.v)))
            return result("danger", WHY.incomplete, { opaque: true, name: name });
        const j = wrappedAt(ws, wrapper, own(WRAPPER_OPERANDS, name));
        if (j >= ws.length) r = name === "env" && ws.length === 1 ? result("read") : result("write", WHY.wrapper);   // env alone prints
        else {
            r = inner(j, result("write", WHY.wrapper));
            // rm, shred and the like fed by xargs: the targets are not in the command
            if (name === "xargs" && r.tier !== "danger" && ["rm", "shred", "dd"].indexOf(program(ws[j].v).name) >= 0) r = result("danger", WHY.deleteTop);
        }
        r.name = name;
        return r;
    }

    const args = ws.slice(1).map(w => w.v);
    const p = splitArgs(args);
    if (SHELLS.indexOf(name) >= 0) {
        const code = args.some(a => /^-[A-Za-z]*c/.test(a) || /^--(command|init-command)/.test(a) || a === "-C");
        if (code) r = result("danger", WHY.incomplete, { opaque: true });
        else r = result("write", WHY.code, { stdinCode: p.ops.filter(o => o !== "-").length === 0 || /s/.test(p.short) || stdinScript(p.ops) });
    } else if (script) r = ownScriptTier(name, args);
    else if (isInterpreter(name)) {
        // python running one of this desktop's scripts is that script
        let k = 0;
        while (k < args.length && ["-I", "-B", "-u", "-s", "-S", "-E", "-O", "-q"].indexOf(args[k]) >= 0) k += 1;
        const run = /^python/.test(name) && k < args.length ? isOwnScript(ws[k + 1]) : "";
        if (run) r = ownScriptTier(run, args.slice(k + 1));
        else r = result("write", WHY.code, { stdinCode: (p.ops.filter(o => o !== "-").length === 0 || stdinScript(p.ops)) && !/[cem]/.test(p.short) && p.long.length === 0 });
    } else if (name === "cd" || name === "pushd" || name === "popd") r = result("write", WHY.folder);
    else if (name === "rm") {
        const deep = /[rR]/.test(p.short) || hasLong(p, ["--recursive"]);
        const forced = deep || /f/.test(p.short) || hasLong(p, ["--force"]);
        const top = hasLong(p, ["--no-preserve-root"]) || (forced && ws.slice(1).some(w => (w.v[0] !== "-" || w.exp) && isTopLevel(w, deep)));
        r = top ? result("danger", WHY.deleteTop) : result("write", WHY.files);
    } else if (name === "dd") r = args.some(a => /^of=/.test(a)) ? result("danger", WHY.disk) : result("write", WHY.files);
    else if (/^mkfs/.test(name) || DISK_TOOLS.indexOf(name) >= 0) r = result("danger", WHY.disk);
    else if (name === "chmod" || name === "chown") {
        const deep = /R/.test(p.short) || hasLong(p, ["--recursive"]);
        r = deep && ws.slice(1).some(w => (w.v[0] !== "-" || w.exp) && isTopLevel(w, true)) ? result("danger", WHY.permissionsTop) : result("write", WHY.files);
    } else if (SECRET_TOOLS.indexOf(name) >= 0 || /^kwallet/.test(name)) r = result("danger", WHY.secretTool);
    else if (POWER_TOOLS.indexOf(name) >= 0) r = result("danger", WHY.power);
    else if (name === "systemctl") {
        r = systemdTier(args, v => SYSTEMCTL_POWER.indexOf(v) >= 0,
                        v => v === "" || SYSTEMCTL_READ.indexOf(v) >= 0 || /^list-/.test(v), WHY.services);
    } else if (name === "loginctl") {
        r = systemdTier(args, v => /^(lock-|unlock-|terminate-|kill-)/.test(v) || SYSTEMCTL_POWER.indexOf(v) >= 0,
                        v => v === "" || v === "show" || /^(list-|show-|session-status$|user-status$|seat-status$)/.test(v), WHY.system);
    } else if (name === "timedatectl") {
        r = systemdTier(args, v => false, v => ["", "status", "show", "list-timezones", "timesync-status", "show-timesync"].indexOf(v) >= 0, WHY.system);
    } else if (name === "hostnamectl") {
        const o = parseOpts(args, SYSTEMD);
        // "hostnamectl hostname" shows the name, with one more word it sets it
        r = o.ok && (o.ops.length === 0 || (o.ops.length === 1 && o.ops[0] === "status"))
            ? (hasAny(o, REMOTE) ? result("write", WHY.network) : result("read")) : result("system", o.ok ? WHY.system : WHY.option);
    } else if (name === "hyprctl") r = hyprctlTier(args);
    else if (name === "kill") {
        if (args.length > 0 && args.every(a => a === "-l" || a === "-L")) r = result("read");
        else r = args.slice(1).indexOf("-1") >= 0 ? result("danger", WHY.killAll) : result("system", WHY.kill);
    } else if (name === "pkill" || name === "killall" || name === "skill" || name === "killall5") {
        const all = /[uU]/.test(p.short) || hasLong(p, ["--euid", "--uid", "--user"]) || name === "killall5"
            || p.ops.some(o => o === "." || o === ".*" || o === "");
        r = all ? result("danger", WHY.killAll) : result("system", WHY.kill);
    } else if (name === "git") r = gitTier(args);
    else if (name === "pacman" || name === "yay" || name === "paru" || name === "pamac" || name === "pikaur") r = pacmanTier(name, args);
    else if (name === "mount") r = args.length === 0 || args.every(a => a === "-l") ? result("read") : result("system", WHY.system);
    else if (SYSTEM_TOOLS.indexOf(name) >= 0) r = result("system", WHY.system);
    else if (INPUT_TOOLS.indexOf(name) >= 0) r = result("system", WHY.input);
    else if (name === "sysctl") {
        if (/[wp]/.test(p.short) || hasLong(p, ["--write", "--load", "--system"]) || args.some(a => a.indexOf("=") >= 0)) r = result("system", WHY.system);
        else r = parseOpts(args, grammar("aAeNnX", "", "all names values")).ok ? result("read") : result("write", WHY.option);
    } else if (name === "hostname") {
        if (p.ops.length > 0 || /[bF]/.test(p.short) || hasLong(p, ["--file", "--boot"])) r = result("system", WHY.system);
        else r = parseOpts(args, grammar("fsidIAy", "", "fqdn long short ip-address domain all-ip-addresses all-fqdns yp nis")).ok
            ? result("read") : result("write", WHY.option);
    } else if (name === "date") {
        // -I takes its unit in the same word (-Is is a format, not -s); an operand without + is the time to set
        const o = parseOpts(args.map(a => /^-I[a-z]*$/.test(a) ? "-u" : a),
                            grammar("uR", "dr", "utc universal rfc-email debug iso-8601=? rfc-3339= date= reference="));
        if (args.some(a => /^-[^-I]*s/.test(a)) || hasLong(p, ["--set"]) || (o.ok && o.ops.some(x => x[0] !== "+"))) r = result("system", WHY.system);
        else r = o.ok ? result("read") : result("write", WHY.option);
    } else if (name === "nmcli") {
        if (/s/.test(p.short) || hasLong(p, ["--show-secrets"]) || hasWord(args, ["show-password"])) r = result("danger", WHY.secretTool);
        else {
            // only the forms that show something, written out (nmcli and ip take their words cut short: "c u" is "connection up")
            const l = leadingOptions(args, ["-t", "--terse", "-p", "--pretty", "-o", "--overview", "-v", "--version", "-h", "--help"],
                                     ["-c", "--colors", "-e", "--escape", "-f", "--fields", "-g", "--get-values", "-m", "--mode", "-w", "--wait"],
                                     ["--active"]);
            const o = l.rest, obj = o[0] ?? "", verb = o[1] ?? "";
            const shows = o.length === 0
                || (/^(general|gen|g)$/.test(obj) && (verb === "" || (verb === "status" && o.length === 2)))
                || (/^(networking|net|n)$/.test(obj) && (verb === "" || (verb === "connectivity" && o.length === 2)))
                || (/^(radio|r)$/.test(obj) && (verb === "" || (/^(all|wifi|wwan)$/.test(verb) && o.length === 2)))
                || (/^(connection|conn|con|c)$/.test(obj) && (verb === "" || verb === "show"))
                || (/^(device|dev|d)$/.test(obj) && (verb === "" || verb === "status" || verb === "show"
                                                     || (verb === "wifi" && (o.length === 2 || o[2] === "list"))));
            r = shows && l.ok ? result("read") : result("system", shows ? WHY.option : WHY.system);
        }
    } else if (name === "ip") {
        const l = leadingOptions(args, ["-4", "-6", "-br", "-brief", "-j", "-json", "-p", "-pretty", "-s", "-stats", "-statistics",
                                        "-d", "-details", "-o", "-oneline", "-c", "-color", "-h", "-human", "-human-readable",
                                        "-iec", "-N", "-Numeric", "-t", "-timestamp", "-ts", "-tshort"], ["-f", "-family"]);
        const o = l.rest;
        const shows = o.length === 0 || (/^(a|addr|address|l|link|r|ro|route|ru|rule|n|neigh|neighbor|neighbour|maddr|maddress|netconf)$/.test(o[0])
                                         && (o.length === 1 || /^(show|list|ls|get|help)$/.test(o[1])));
        r = shows && l.ok ? result("read") : result("system", shows ? WHY.option : WHY.system);
    } else if (name === "bluetoothctl") {
        const l = leadingOptions(args, [], ["--timeout", "-t"]);
        r = l.ok && l.rest.length <= 2 && ["show", "list", "devices", "paired-devices", "info", "version", "help"].indexOf(l.rest[0] ?? "") >= 0
            ? result("read") : result("system", WHY.system);
    } else if (name === "flatpak") {
        const o = parseOpts(args, grammar("ad", "", "user system app runtime all show-details show-permissions show-metadata show-ref"
                                          + " show-commit show-origin show-size show-location show-runtime show-sdk columns= installation= arch=", { noEnd: true }));
        const verb = o.ok ? (o.ops[0] ?? "") : (args.filter(a => a[0] !== "-")[0] ?? "");
        const shows = ["list", "info", "search", "remotes", "history", "ps", ""].indexOf(verb) >= 0;
        r = shows && o.ok ? result("read") : shows ? result("write", WHY.option) : result("system", WHY.packages);
    } else if (/^(pip|pip3|pipx|npm|pnpm|yarn|cargo|gem|go|uv)$/.test(name)) {
        const verb = args.filter(a => a[0] !== "-")[0] ?? "";
        if (/^(install|i|add|uninstall|remove|rm|update|upgrade|link|unlink|global|get|ci|inject|tool)$/.test(verb)) r = result("system", WHY.packages);
        else r = result("write", WHY.code);
    } else if (name === "qs" || name === "quickshell") {
        const o = parseOpts(args, grammar("nVhja", "cpi", "newest any-display all json show-dead version help config= path= id= pid=", { noEnd: true }));
        const v = o.ops.join(" ");
        const shows = o.ok && (v === "ipc show" || v === "list" || (o.ops.length === 5 && /^ipc prop get /.test(v))
                               || (v === "" && hasAny(o, ["-V", "-h", "--version", "--help"])));
        r = shows ? result("read") : result("system", WHY.desktop);
    } else if (name === "journalctl") {
        const o = parseOpts(args, grammar("abefkmqrxlN", "utpgSUonM", "all boot dmesg merge quiet reverse catalog full no-pager no-tail no-hostname"
                                          + " utc user system fields list-boots disk-usage pager-end follow unit= user-unit= identifier="
                                          + " priority= grep= since= until= output= lines= output-fields= facility= case-sensitive= machine=",
                                          { numeric: true, noEnd: true }));
        if (hasLong(p, ["--vacuum-size", "--vacuum-time", "--vacuum-files", "--rotate", "--flush", "--sync", "--setup-keys",
                        "--update-catalog", "--relinquish-var", "--smart-relinquish-var", "--cursor-file"])) r = result("system", WHY.system);
        else if (!o.ok) r = result("write", WHY.option);
        else r = hasAny(o, ["-M", "--machine"]) ? result("write", WHY.network) : result("read");
    } else if (name === "find") {
        const at = args.findIndex(a => /^-(exec|execdir|ok|okdir)$/.test(a));
        const writes = args.some(a => /^-(delete|fprint|fprint0|fprintf|fls)$/.test(a));
        const roots = [];
        for (let k = 1; k < ws.length && (ws[k].v[0] !== "-" || ws[k].exp) && ws[k].v !== "(" && ws[k].v !== "!"; k++) roots.push(ws[k]);
        if (args.indexOf("-delete") >= 0 && roots.some(w => w.v !== "." && w.v !== "./" && isTopLevel(w, true))) r = result("danger", WHY.deleteTop);
        else if (at >= 0) r = inner(at + 2, result("write", WHY.wrapper));
        else r = writes ? result("write", WHY.files) : findReads(args);
    } else if (name === "sed") {
        // never "read": e, w and r in a script, -f, -i and their bundles (-ee, -nie) run programs and write files
        r = result("write", args.some(a => /^-[A-Za-z]*i/.test(a) || /^--in-place/.test(a)) ? WHY.files : WHY.notListed);
    } else if (name === "awk" || name === "gawk" || name === "mawk" || name === "nawk") r = result("write", WHY.code);
    else if (NETWORK_TOOLS.indexOf(name) >= 0) {
        r = result("write", WHY.network);
        if (scan) r = inner(0, r);
    } else if (name === "ollama") {
        const verb = args[0] ?? "", rest = args.slice(1);
        const shows = ((verb === "list" || verb === "ls" || verb === "ps" || verb === "--version" || verb === "-v") && rest.length === 0)
            || (verb === "show" && rest.every(a => a[0] !== "-" || ["--modelfile", "--parameters", "--system", "--template", "--license"].indexOf(a) >= 0));
        r = shows ? result("read") : result("write", WHY.network);
    } else if (name === "wpctl") r = ["status", "get-volume", "inspect"].indexOf(args[0] ?? "") >= 0 && args.every(a => a[0] !== "-") ? result("read") : result("write", WHY.desktop);
    else if (name === "pactl") {
        const o = parseOpts(args, grammar("", "fn", "version format= client-name=", { noEnd: true }));
        if (args.some(a => /^(-s|--server)/.test(a))) r = result("write", WHY.network);
        else r = o.ok && /^(list|info|stat|get-[a-z-]+)$/.test(o.ops[0] ?? "") ? result("read") : result("write", o.ok ? WHY.desktop : WHY.option);
    } else if (name === "playerctl") {
        const o = parseOpts(args, grammar("alFs", "pif", "list-all all-players follow no-messages player= ignore-player= format=", { noEnd: true }));
        const verb = o.ops[0] ?? "";
        r = o.ok && (verb === "status" || verb === "metadata" || (verb === "" && hasAny(o, ["-l", "--list-all"])))
            ? result("read") : result("write", WHY.desktop);
    } else if (name === "brightnessctl") {
        const o = parseOpts(args, grammar("lmpP", "dc", "list machine-readable pretty percentage device= class=", { noEnd: true }));
        r = o.ok && ["", "get", "g", "max", "m", "info", "i"].indexOf(o.ops[0] ?? "") >= 0 && o.ops.length <= 1 ? result("read") : result("write", WHY.desktop);
    } else if (name === "command") r = args.slice(1).every(a => a[0] !== "-") ? result("read") : result("write", WHY.option);   // command -v looks a name up
    else if ((name === "test" || name === "[" || name === "printf") && varOperand(name, ws.slice(1))) r = result("danger", WHY.incomplete, { opaque: true });
    else if (OFF_LIST.indexOf(name) >= 0) r = result("write", WHY.notListed);
    else if (WRITE_FILES.indexOf(name) >= 0) r = result("write", WHY.files);
    else {
        r = readTier(name, args);
        if (r === null) {
            r = result("write", prog.odd ? WHY.path : WHY.unknown, { known: false });
            if (scan) { r = inner(0, r); r.known = false; }       // from 0: every later word is only looked at as a program's name
        }
    }
    // tee and the copy tools into a system directory are a write there, like a redirection
    if (name === "tee" && p.ops.some(isSystemPath)) r = result("danger", WHY.redirectSystem);
    if (prog.odd && r.tier === "read") r = result("write", WHY.path);
    if (DOWNLOADERS.indexOf(name) >= 0) r.download = true;
    r.name = name;
    return r;
}

const QUIET_VARS = /^(LANG|LANGUAGE|LC_[A-Z]+|TZ|NO_COLOR|COLUMNS|LINES|TERM)$/;
const LOADER_VARS = /^(PATH|IFS|BASH_ENV|ENV|HOME|CDPATH|SHELLOPTS|BASHOPTS|PROMPT_COMMAND|PS4|GLOBIGNORE|PYTHONPATH|PYTHONSTARTUP|NODE_OPTIONS|PERL5LIB|PERL5OPT|RUBYOPT|RUBYLIB|XDG_[A-Z_]+|GIT_[A-Z_]+|LD_[A-Z_]+|EDITOR|VISUAL|PAGER|LESSOPEN|LESSCLOSE|BROWSER)$/;

// One part: assignments, the command, redirections, and the paths it names
function partTier(part) {
    let at = 0, tier = "read";
    const reasons = [];
    const raise = (t, why) => {
        tier = higherTier(tier, t);
        if (why && reasons.indexOf(why) < 0) reasons.push(why);
    };
    for (; at < part.words.length; at++) {
        const name = isAssignment(part.words[at]);
        if (!name) break;
        if (LOADER_VARS.test(name)) raise("write", WHY.environment);
        else if (!QUIET_VARS.test(name)) raise("write", WHY.assignment);
    }
    const r = wordsTier(part.words.slice(at), true, 0);
    if (r.tier !== "read" || r.reasons.length > 0) raise(r.tier, r.reasons[0]);
    let hereCode = false;
    for (const rd of part.redirs) {
        const t = rd.target, dup = (rd.op === ">&" || rd.op === "<&") && /^([0-9]+|-)$/.test(t.v);
        if (rd.op === "<<<") { hereCode = hereCode || r.stdinCode; continue; }      // a here-string is text, not a file
        // every redirection is judged, the ones that read too: bash opens a connection for these names
        if (NET_DEVICES.test(homePath(t.v))) raise("danger", WHY.network);
        else if (rd.op[0] !== "<" || rd.op === "<>") {
            if (isSystemPath(t.v)) raise("danger", WHY.redirectSystem);
            else if (!dup && !HARMLESS_DEVICES.test(t.v)) raise("write", WHY.redirect);
        }
    }
    if (hereCode) raise("danger", WHY.pipeShell);
    const named = part.words.concat(part.redirs.map(rd => rd.target));
    if (named.some(w => w.exp)) raise("write", WHY.variable);
    if (tier === "read" && part.words.some(w => w.glob && globWalk(w.v))) raise("write", WHY.walk);
    if (named.some(w => touchesSecrets(w.v))) raise("danger", WHY.secretPath);
    return { tier: tier, reasons: reasons, opaque: r.opaque, name: r.name, stdinCode: r.stdinCode, download: r.download, at: at };
}

// The whole line: every part judged, and what a pipeline adds (a shell that reads its program from a pipe)
function judgeScanned(cmd) {
    const scanned = scanCommand(cmd);
    if (!scanned.ok) {
        const text = typeof cmd === "string" ? cmd.trim() : "";
        return { complete: false, parts: [{ text: text, tier: "danger", reasons: [WHY.incomplete] }] };
    }
    let complete = true, download = false;
    const parts = [];
    for (const part of scanned.parts) {
        const j = partTier(part);
        if (!part.pipeIn) download = false;
        if (j.opaque) complete = false;
        if (part.pipeIn && j.stdinCode) {
            j.tier = "danger";
            j.reasons.unshift(download ? WHY.downloadShell : WHY.pipeShell);
        }
        if (part.pipeOut && j.download) download = true;
        parts.push({ text: part.text, tier: j.tier, reasons: j.reasons, words: part.words.slice(j.at), redirs: part.redirs });
    }
    return { complete: complete, parts: parts };
}
function judgeCommand(cmd) {
    try {
        return judgeScanned(cmd);
    } catch (e) {
        // nothing here should throw; if something does, the line was not judged
        return { complete: false, parts: [{ text: typeof cmd === "string" ? cmd.trim() : "", tier: "danger", reasons: [WHY.incomplete] }] };
    }
}

// The parts of a bash command line between ; && || | & and newlines, outside quotes. complete is false when the line
// holds anything this file does not model (then parts is the whole line, or the parts with the one that hides code:
// eval, exec, source, a shell's -c)
function splitCommand(cmd) {
    const j = judgeCommand(cmd);
    return { parts: j.parts.map(p => p.text), complete: j.complete };
}

// How much a command can do: "read" (looks only), "write" (changes files, runs code, or is unknown), "system"
// (software, services, the running desktop), "danger". The highest tier over its parts; parts gives each one's own
function tierOf(j) {
    let tier = "read";
    const reasons = [];
    if (!j.complete) { tier = "danger"; reasons.push(WHY.incomplete); }
    if (j.complete && j.parts.length === 0) { tier = "write"; reasons.push(WHY.empty); }
    for (const p of j.parts) {
        tier = higherTier(tier, p.tier);
        for (const why of p.reasons) if (reasons.indexOf(why) < 0) reasons.push(why);
    }
    return { tier: tier, reasons: reasons, parts: j.parts.map(p => ({ text: p.text, tier: p.tier, reasons: p.reasons })) };
}
function commandTier(cmd) {
    return tierOf(judgeCommand(cmd));
}

// ---- The user's rules

// One word of an allow glob against one word of the command: * and ? stay inside the word. An option (-x) and an
// input redirection (<file) are only matched by a glob word that starts the same way, and a path with .. only by
// itself written out: "ls *" names one thing to list, not "ls -R" and not "ls a/../.."
function ruleWordMatches(g, t) {
    if (!/[*?]/.test(g)) return g === t;
    if ((t[0] === "-" || t[0] === "<") && g[0] !== t[0]) return false;
    if (/(^|[\/=])\.\.(\/|$)/.test(t)) return false;
    return globMatch(g, t);
}
// An allow glob against a part's words (assignments stripped, quotes removed), word by word; "**" is the rest of the
// line, whatever it holds
function allowMatches(gw, tokens) {
    for (let k = 0; k < gw.length; k++) {
        if (gw[k] === "**") return true;
        if (k >= tokens.length || !ruleWordMatches(gw[k], tokens[k])) return false;
    }
    return gw.length === tokens.length;
}
// The words an allow glob must cover: the command's, and a file it reads through < (what goes to /dev/null, a
// here-string and fd copies name nothing; a line that writes through > is not "read" and asks anyway)
function allowTokens(part) {
    const tokens = part.words.map(w => w.v);
    for (const rd of part.redirs)
        if (rd.op === "<" && rd.target.v !== "/dev/null") tokens.push("<" + rd.target.v);
    return tokens;
}
// A part the ways a deny glob is tried on it: as written, without its assignments, and normalised (quotes and
// backslashes gone, one space between words, the home written ~, the program without its folder, wrappers such as
// command or nohup taken off)
function denyTexts(part) {
    const texts = [part.text, part.text.replace(/^([A-Za-z_][A-Za-z0-9_]*\+?=\S*\s+)+/, "")];
    if (!part.words) return texts.concat([part.text.replace(/['"\\]/g, "").replace(/\s+/g, " ").trim()]);
    const norm = ws => ws.map((w, k) => {
        const v = k === 0 && w.v.indexOf("$") < 0 ? w.v.slice(w.v.lastIndexOf("/") + 1) : w.v;
        return /^(~|\$HOME|\/)/.test(v) ? homePath(v) : v;
    }).concat(part.redirs.map(rd => rd.fd + rd.op + " " + homePath(rd.target.v))).join(" ");
    texts.push(norm(part.words));
    let ws = part.words;
    for (let k = 0; k < 8 && ws.length > 0; k++) {
        const wrapper = own(WRAPPERS, program(ws[0].v).name);
        if (wrapper === undefined) break;
        ws = ws.slice(wrappedAt(ws, wrapper));
        if (ws.length > 0) texts.push(norm(ws));
    }
    return texts;
}

// The user's rules for a command: { deny: [glob], allow: [glob] }, * for any characters and ? for one.
// A deny glob is tried on each part as text (see denyTexts) and on the whole line; any match refuses. Deny rules
// are a convenience, not a boundary: a command can be respelled in more ways than these (a glob in a path, a
// script), and what a deny rule misses still asks unless an allow rule covers it.
// An allow glob is matched word by word (see allowMatches). "allow" needs all of: a line read fully, every part
// under an allow glob, the "read" tier, and a chat with nothing from outside in it (tainted must be exactly false).
// Everything else asks; there are no built-in rules
function ruleDecision(cmd, rules, tainted) {
    const globs = list => Array.isArray(list) ? list.filter(g => typeof g === "string" && g.trim().length > 0).map(g => g.trim()) : [];
    const deny = globs(rules?.deny), allow = globs(rules?.allow);
    const judged = judgeCommand(cmd), j = tierOf(judged);
    const whole = typeof cmd === "string" ? cmd.trim() : "";
    try {
        const texts = [whole, whole.replace(/['"\\]/g, "").replace(/\s+/g, " ").trim()];
        for (const p of judged.parts) for (const t of denyTexts(p)) texts.push(t);
        for (const text of texts)
            for (const g of deny)
                if (globMatch(g, text)) return { decision: "deny", why: "deny rule: " + g, rule: g };
    } catch (e) {
        return { decision: "ask", why: WHY.incomplete };
    }
    if (j.reasons.indexOf(WHY.incomplete) >= 0) return { decision: "ask", why: WHY.incomplete };
    if (judged.parts.length === 0) return { decision: "ask", why: WHY.empty };
    const used = [], allowWords = allow.map(a => a.split(/\s+/).filter(x => x.length > 0));
    for (const p of judged.parts) {
        const tokens = allowTokens(p);
        const g = allow.find((a, k) => allowMatches(allowWords[k], tokens));
        if (g === undefined) return { decision: "ask", why: allow.length === 0 ? "no allow rules" : "no allow rule for: " + p.text };
        if (used.indexOf(g) < 0) used.push(g);
    }
    if (j.tier !== "read") return { decision: "ask", why: "not read-only: " + (j.reasons[0] ?? j.tier) };
    if (tainted !== false) return { decision: "ask", why: "this chat has read content from outside" };
    return { decision: "allow", why: "allow rule: " + used.join(", "), rule: used.join(", ") };
}

// ---- Output, the sandbox, the window class

function cutLine(cutText, left) {
    return (typeof cutText === "string" && cutText !== "" ? cutText : "[... %1 characters left out ...]").replace("%1", String(left));
}

// Tool output for the model and the chat: unchanged up to limit characters, else its first 60% and last 40% around a
// line that says how much is gone. limit <= 0 (or not a number) is no cap. cutText: that line for the chat, %1 the
// number (default: the English one, which the model gets)
function capOutput(text, limit, cutText) {
    const s = String(text ?? ""), max = Math.floor(Number(limit));
    if (!(max > 0) || s.length <= max) return s;
    const low = k => { const c = s.charCodeAt(k); return c >= 0xDC00 && c <= 0xDFFF; };
    const high = k => { const c = s.charCodeAt(k); return c >= 0xD800 && c <= 0xDBFF; };
    let head = Math.floor(max * 0.6), tail = s.length - (max - head);
    if (head > 0 && high(head - 1) && low(head)) head -= 1;         // never half of a surrogate pair
    if (tail < s.length && tail > 0 && low(tail) && high(tail - 1)) tail += 1;
    let left = 0;
    for (let k = head; k < tail; k++) if (!(low(k) && k > head && high(k - 1))) left += 1;
    return s.slice(0, head) + "\n" + cutLine(cutText, left) + "\n" + s.slice(tail);
}

// A running command's output, kept within the cap while it comes in (a command can print without end): the first
// 60% of limit as it came, the latest 40%, and a count of what went between. outputText gives what capOutput would
// give for everything added so far. limit <= 0 keeps everything
function outputBuffer(limit) {
    const max = Math.floor(Number(limit));
    const headMax = max > 0 ? Math.floor(max * 0.6) : 0;
    return { limit: max > 0 ? max : 0, headMax: headMax, tailMax: max > 0 ? max - headMax : 0,
             head: "", tail: "", left: 0, mid: 0, midHigh: false, midFirst: "", midLast: "" };
}

function outputAdd(buf, text) {
    let rest = String(text ?? "");
    if (buf.limit <= 0) { buf.head += rest; return buf; }
    const room = buf.headMax - buf.head.length;
    if (room > 0) { buf.head += rest.slice(0, room); rest = rest.slice(room); }
    if (rest.length === 0) return buf;
    buf.tail += rest;
    const over = buf.tail.length - buf.tailMax;
    if (over <= 0) return buf;
    for (let k = 0; k < over; k++) {                 // counted in code points, as capOutput counts
        const c = buf.tail.charCodeAt(k);
        if (!(c >= 0xDC00 && c <= 0xDFFF && buf.mid > 0 && buf.midHigh)) buf.left += 1;
        buf.midHigh = c >= 0xD800 && c <= 0xDBFF;
        buf.mid += 1;
    }
    if (buf.midFirst === "") buf.midFirst = buf.tail[0];
    buf.midLast = buf.tail[over - 1];
    buf.tail = buf.tail.slice(over);
    return buf;
}

function outputText(buf, cutText) {
    if (buf.mid === 0) return buf.head + buf.tail;
    const low = ch => { const c = ch.charCodeAt(0); return c >= 0xDC00 && c <= 0xDFFF; };
    const high = ch => { const c = ch.charCodeAt(0); return c >= 0xD800 && c <= 0xDBFF; };
    let head = buf.head, tail = buf.tail;
    if (head.length > 0 && high(head[head.length - 1]) && low(buf.midFirst)) head = head.slice(0, -1); // no half pair
    if (tail.length > 0 && low(tail[0]) && high(buf.midLast)) tail = tail.slice(1);
    return head + "\n" + cutLine(cutText, buf.left) + "\n" + tail;
}

// The user's command rules file: { "deny": [glob], "allow": [glob] }. What can't be read gives no allow rules (so
// every command asks) and an error to show; a deny list that is fine is kept even when the allow list is not
function parseRules(text) {
    const none = { deny: [], allow: [] };
    if (typeof text !== "string" || text.trim().length === 0) return { rules: none, error: "" };
    let data;
    try {
        data = JSON.parse(text);
    } catch (e) {
        return { rules: none, error: "not valid JSON" };
    }
    if (data === null || typeof data !== "object" || Array.isArray(data)) return { rules: none, error: "not a JSON object" };
    const globs = v => v === undefined ? [] : (Array.isArray(v) && v.every(g => typeof g === "string") ? v.slice() : null);
    const deny = globs(data.deny), allow = globs(data.allow);
    for (const key of Object.keys(data))
        if (key !== "deny" && key !== "allow") return { rules: { deny: deny ?? [], allow: [] }, error: "unknown key: " + key.slice(0, 40) };
    if (deny === null) return { rules: none, error: "deny is not a list of texts" };
    if (allow === null) return { rules: { deny: deny, allow: [] }, error: "allow is not a list of texts" };
    return { rules: { deny: deny, allow: allow }, error: "" };
}

// A note the model asks to keep (save_note), as the one line that is saved and later sent with every chat: control
// characters and line breaks become spaces, at most 500 characters. "" when there is nothing to save
function noteLine(text) {
    if (typeof text !== "string") return "";
    let line = text.replace(/[\u0000-\u001F\u007F-\u009F\u2028\u2029]+/g, " ").replace(/ {2,}/g, " ").trim();
    if (line.length > 500) {
        const c = line.charCodeAt(499);
        line = line.slice(0, c >= 0xD800 && c <= 0xDBFF ? 499 : 500).trim();
    }
    return line;
}

function isPlainAbsolutePath(p) {
    return typeof p === "string" && p.length > 1 && p[0] === "/" && p.indexOf("\0") < 0 && p.indexOf("\n") < 0
        && !/(^|\/)\.\.?(\/|$)/.test(p);
}

// ---- The sandbox. The home is an empty tmpfs; only its top-level entries whose name does not start with a dot, and
// ~/.config with its private children emptied, come back, read-only. So .ssh, .gnupg, .local, .cache, .mozilla, the
// other assistants' folders and every socket under them are simply not there: a list of names to hide would always
// miss one (the reviews found browser profiles, tokens and live sockets it missed).

// The places the sandbox probe resolves (relative to the home). A dot entry of the home is never bound, so these
// matter where they are, or point into, something that is bound: a child of ~/.config, or a symlink into a visible
// folder (dotfile managers link ~/.ssh or ~/.netrc so)
function sandboxPrivate() {
    // the assistant's own state folder holds the scratch folder: it is a dot entry, so it is not there anyway
    // (SECRET_PLACES already holds SANDBOX_CONFIG_PRIVATE's children of ~/.config)
    return SECRET_PLACES.concat(SECRET_HOME_PLACES).map(p => p.join("/"))
        .filter(p => p !== ".local/state/quickshell/user/ai");
}

// Run as `bash -c SANDBOX_PROBE probe HOME SCRATCH PLACE...` (the paths are arguments, never part of the script).
// Prints what sandboxArgv needs, every path resolved (bwrap can't mount on a symlink, and a link must be hidden where
// it points), and "ok" last: parseSandboxProbe takes nothing without that line and exit code 0. A name or path with a
// line break or a tab is never bound; a private place with one fails the probe
const SANDBOX_PROBE = [
    "command -v bwrap > /dev/null || { echo '!bwrap'; exit 0; }",
    "home=$1 scratch=$2; shift 2",
    "h=$(realpath -e -- \"$home\") && [ -d \"$h\" ] || exit 1",
    "case $h in /|*[$'\\n\\t']*) exit 1 ;; esac",
    "mkdir -p -m 700 -- \"$scratch\" || exit 1",
    "s=$(realpath -e -- \"$scratch\") || exit 1",
    "case $s in *[$'\\n\\t']*) exit 1 ;; esac",
    "printf 'home %s\\nscratch %s\\n' \"$h\" \"$s\"",
    "shopt -u dotglob; shopt -s nullglob",
    "for p in \"$h\"/*; do",
    "  n=${p##*/}",
    "  r=$(realpath -e -- \"$p\" 2> /dev/null) || continue",
    "  case $n$r in *[$'\\n\\t']*) continue ;; esac",
    "  [ -d \"$r\" ] || [ -f \"$r\" ] || continue",
    "  case $r in \"$h\"/.*) continue ;; \"$h\"/?*) ;; *) continue ;; esac",
    "  printf 'visible %s\\t%s\\n' \"$n\" \"$r\"",
    "done",
    "if [ -d \"$h/.config\" ]; then",
    "  c=$(realpath -e -- \"$h/.config\") || exit 1",
    "  case $c in *[$'\\n\\t']*) exit 1 ;; esac",
    "  printf 'config %s\\n' \"$c\"",
    "fi",
    "for p in \"$@\"; do",
    "  r=$(realpath -e -- \"$p\" 2> /dev/null) || continue",
    "  case $r in *[$'\\n\\t']*) exit 1 ;; esac",
    "  [ -e \"$r\" ] || exit 1",
    "  if [ -d \"$r\" ]; then printf 'dir %s\\n' \"$r\"; else printf 'file %s\\n' \"$r\"; fi",
    "done",
    "echo ok"
].join("\n");

function sandboxProbeScript() {
    return SANDBOX_PROBE;
}

// The probe's output as sandboxArgv's options, or { ok: false } for anything that is not a whole, clean run: no
// "ok" line, an exit code other than 0, a line it never prints. { ok: true, bwrap: false } when bubblewrap is missing
function parseSandboxProbe(text, exitCode) {
    const bad = { ok: false, bwrap: false };
    if (exitCode !== 0 || typeof text !== "string") return bad;
    const lines = text.split("\n");
    if (lines[lines.length - 1] === "") lines.pop();
    if (lines.length === 1 && lines[0] === "!bwrap") return { ok: true, bwrap: false };
    if (lines.length < 3 || lines[lines.length - 1] !== "ok") return bad;
    const r = { ok: true, bwrap: true, home: "", scratch: "", config: "", visible: [], hide: [], hideFiles: [] };
    for (let k = 0; k < lines.length - 1; k++) {
        const line = lines[k], sp = line.indexOf(" ");
        const kind = sp > 0 ? line.slice(0, sp) : "", rest = sp > 0 ? line.slice(sp + 1) : "";
        if (kind === "visible") {
            const tab = rest.indexOf("\t"), name = rest.slice(0, tab), real = rest.slice(tab + 1);
            if (tab <= 0 || name.indexOf("/") >= 0 || name[0] === "." || name.indexOf("\0") >= 0 || !isPlainAbsolutePath(real))
                return bad;
            r.visible.push({ name: name, real: real });
            continue;
        }
        if (!isPlainAbsolutePath(rest)) return bad;
        if (kind === "home" && k === 0) r.home = rest;
        else if (kind === "scratch" && k === 1) r.scratch = rest;
        else if (kind === "config" && r.config === "") r.config = rest;
        else if (kind === "dir") r.hide.push(rest);
        else if (kind === "file") r.hideFiles.push(rest);
        else return bad;
    }
    return r.home !== "" && r.scratch !== "" ? r : bad;
}

// What a sandboxed command can write is in memory and bounded: /tmp and its own folder (each emptied for every run),
// and /dev/shm. Everything else it sees is read-only
const SANDBOX_TMP_BYTES = 256 * 1024 * 1024;
const SANDBOX_SHM_BYTES = 64 * 1024 * 1024;

// The bubblewrap command line that runs a command with no network, no other process in sight, a read-only file
// system, no desktop or D-Bus socket (/run, /tmp and the runtime directory are empty), the home empty but for its
// visible entries and ~/.config (read-only, opts.hide / opts.hideFiles emptied wherever they show), a clean
// environment, and one writable folder inside the home, opts.scratchDir (also where it starts): an empty tmpfs at
// that path, so nothing a command leaves there reaches the disk or the next command.
// bubblewrap itself starts under `env -i`: --clearenv only clears the command's environment, and bubblewrap's own
// process, which is PID 1 inside, would otherwise keep the shell's (tokens among it) in /proc/1/environ.
// opts: home (as $HOME says), homeReal (resolved; defaults to home), runtimeDir, scratchDir (resolved), visible
// [{ name, real }], config (the resolved ~/.config, or ""), hide / hideFiles (resolved private dirs / files): what
// parseSandboxProbe gives. null when it can't be built as asked: the caller then refuses to run, never runs outside
function sandboxArgv(command, opts) {
    if (typeof command !== "string" || command.length === 0 || command.indexOf("\0") >= 0) return null;
    if (!opts || typeof opts !== "object") return null;
    const shell = opts.shell === undefined ? "bash" : opts.shell;
    if (shell !== "bash") return null;
    const home = opts.home, runtimeDir = opts.runtimeDir, scratchDir = opts.scratchDir;
    const homeReal = opts.homeReal === undefined ? home : opts.homeReal;
    const list = v => v === undefined ? [] : v;
    const hide = list(opts.hide), hideFiles = list(opts.hideFiles), visible = list(opts.visible);
    const config = opts.config === undefined ? "" : opts.config;
    if (!Array.isArray(hide) || !Array.isArray(hideFiles) || !Array.isArray(visible) || typeof config !== "string") return null;
    if (!visible.every(v => v !== null && typeof v === "object" && typeof v.name === "string" && v.name.length > 0
                       && v.name[0] !== "." && !/[\/\0\n\t]/.test(v.name) && isPlainAbsolutePath(v.real))) return null;
    if (![home, homeReal, runtimeDir, scratchDir].concat(hide, hideFiles).every(isPlainAbsolutePath)) return null;
    if (config !== "" && !isPlainAbsolutePath(config)) return null;
    const clean = p => p.replace(/\/+/g, "/").replace(/\/$/, "");
    const within = (p, dir) => p === dir || p.startsWith(dir + "/");
    const H = clean(homeReal), scratch = clean(scratchDir);
    // the writable folder is a folder inside the home, and not a place that is hidden, or one that holds such a place
    if (scratch === H || !within(scratch, H)) return null;
    // /tmp and /run are empty in the sandbox: a home under one of them would be an empty folder that can be written
    if ([clean(home), H].some(h => ["/tmp", "/run"].some(t => within(h, t)))) return null;
    const hidden = hide.concat(hideFiles).map(clean);
    if ([clean(runtimeDir)].concat(hidden).some(h => within(scratch, h) || within(h, scratch))) return null;
    // What comes back into the empty home: a visible entry only when it resolves to a non-dot entry inside the home,
    // ~/.config unless it is the home or holds it; neither when it lies inside a hidden place
    const binds = [];
    for (const v of visible) {
        const src = clean(v.real);
        if (!within(src, H) || src === H || src.slice(H.length + 1)[0] === ".") continue;
        binds.push({ src: src, dest: H + "/" + v.name });
    }
    if (config !== "" && !within(H, clean(config))) binds.push({ src: clean(config), dest: H + "/.config" });
    const shown = binds.filter(b => !hidden.some(h => within(b.src, h)));
    // Each private place is emptied wherever it shows: under every bind that holds it, and at its own path when that
    // is outside the home (the root is bound whole)
    const where = real => {
        const out = [];
        for (const b of shown) if (within(real, b.src)) out.push(b.dest + real.slice(b.src.length));
        if (!within(real, H) && !["/tmp", "/run"].some(t => within(real, t))) out.push(real);
        return out;
    };
    const PATH = "/usr/local/bin:/usr/bin:/bin";
    const argv = ["env", "-i", "PATH=" + PATH, "bwrap", "--die-with-parent", "--new-session", "--unshare-all",
                  "--ro-bind", "/", "/", "--dev", "/dev", "--size", String(SANDBOX_SHM_BYTES), "--tmpfs", "/dev/shm",
                  "--proc", "/proc", "--size", String(SANDBOX_TMP_BYTES), "--tmpfs", "/tmp", "--tmpfs", "/run",
                  "--tmpfs", clean(runtimeDir), "--tmpfs", H];
    for (const b of shown) argv.push("--ro-bind", b.src, b.dest);
    const done = {}, emptied = [];
    for (const h of hide.map(clean)) for (const d of where(h)) if (!done[d]) { done[d] = true; emptied.push(d); argv.push("--tmpfs", d); }
    // --ro-bind would make it unreadable (nodev)
    for (const f of hideFiles.map(clean)) for (const d of where(f)) if (!done[d]) { done[d] = true; argv.push("--dev-bind", "/dev/null", d); }
    // Read-only once everything is mounted in them (a tmpfs is writable, and has no size of its own): the home, /dev,
    // /run, the runtime directory and the emptied places. The scratch folder is its own mount, so it stays writable
    argv.push("--size", String(SANDBOX_TMP_BYTES), "--tmpfs", scratch);
    // (none of them holds the scratch folder but the home: checked above)
    const ro = {};
    for (const d of [H, "/dev", "/run", clean(runtimeDir)].concat(emptied)) if (!ro[d]) { ro[d] = true; argv.push("--remount-ro", d); }
    argv.push("--chdir", scratch,
              "--clearenv", "--setenv", "PATH", PATH, "--setenv", "HOME", clean(home),
              "--setenv", "LANG", "C.UTF-8", "--setenv", "TERM", "dumb",
              "--", "bash", "-c", command);
    return argv;
}

// ---- What a command prints, bounded before the shell reads it: a line with no line break would otherwise be kept
// whole in the shell's memory (SplitParser waits for the break), and `cat /dev/zero` is a read-only command
const OUTPUT_BYTE_CAP = 1048576;
// The command's stdout and stderr go to a pipe that the reaper below reads and passes on to its own stdout at once
// (what came before a Stop or the time limit is not lost in a buffer), up to the cap. One byte more means the cap was
// reached: the reaper says so on its own stderr (the command's stderr is in the pipe, so it can't say it) and ends
// everything the command started, as on a Stop: a command that ignores SIGPIPE, or goes on with no more output, would
// otherwise outlive the cap until the time limit. The exit code is the command's
const OUTPUT_CUT_MARK = "caelestia4-output-cut";
// The reaper: a child subreaper (PR_SET_CHILD_SUBREAPER), so what the command leaves behind comes back to it and not
// to init: a child started with setsid (a new session and process group, out of reach of a TERM to the group) or a
// double fork. On a TERM (Stop, the time limit, the cap) it ends every process below it: a TERM, a second for those
// still there, then a KILL until none is left, within the 3 s before `timeout` kills it. A command that exits on its
// own leaves what it started in the background running, as it would from a terminal. A program started through
// another process (systemd-run, a D-Bus service, the compositor) is not below it, and is not ended.
// caelestia4: the command is done when the command itself exits, not when its output ends: a child left in the
// background (`nohup app &`, `app & disown`) holds the pipe open, and waiting for the pipe's end kept the chat busy
// until the time limit, which then ended the app. So the reaper reads the pipe while the command runs, takes what is
// in it once the command has exited, and exits with the command's code; what is still running then is not ended, and
// a `cat` to /dev/null goes on reading the pipe for it (a write to a pipe no one reads would end it with SIGPIPE).
// SIGPIPE and SIGXFSZ are set back to their defaults for the command (Python ignores them, and exec keeps that)
const REAPER_SCRIPT = [
    "import ctypes, os, select, signal, sys, time",
    "ctypes.CDLL(None).prctl(36, 1, 0, 0, 0)",
    "me = os.getpid()",
    "cap, sent, cut, eof = int(sys.argv[1]), 0, False, False",
    "def below():",
    "    kids = {}",
    "    for d in os.listdir('/proc'):",
    "        if not d.isdigit(): continue",
    "        try:",
    "            with open('/proc/' + d + '/stat', 'rb') as f: st = f.read()",
    "            st = st[st.rindex(b')') + 2:].split()",
    "            if st[0] != b'Z': kids.setdefault(int(st[1]), []).append(int(d))",
    "        except (OSError, ValueError, IndexError): pass",
    "    out, todo = [], [me]",
    "    while todo:",
    "        for k in kids.get(todo.pop(), []): out.append(k); todo.append(k)",
    "    return out",
    "def reap():",
    "    try:",
    "        while os.waitpid(-1, os.WNOHANG)[0] > 0: pass",
    "    except ChildProcessError: pass",
    "def stop(signum, frame):",
    "    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP): signal.signal(s, signal.SIG_IGN)",
    "    end = time.monotonic() + 2.5",
    "    for sig, until in ((signal.SIGTERM, time.monotonic() + 1), (signal.SIGKILL, end)):",
    "        while time.monotonic() < until:",
    "            pids = below()",
    "            if not pids: os._exit(128 + signum)",
    "            for p in pids:",
    "                try: os.kill(p, sig)",
    "                except OSError: pass",
    "            time.sleep(0.05); reap()",
    "    os._exit(128 + signum)",
    "def put(fd, data):",
    "    while data:",
    "        try: data = data[os.write(fd, data):]",
    "        except OSError: return",
    // what is in the pipe now, within the cap (r is non-blocking); eof once no process holds it open
    "def pump():",
    "    global sent, cut, eof",
    "    while not cut and not eof:",
    "        try: data = os.read(r, 65536)",
    "        except BlockingIOError: return",
    "        except OSError: data = b''",
    "        if not data: eof = True; return",
    "        room = cap - sent",
    "        put(1, data[:room]); sent += min(room, len(data))",
    "        if len(data) > room: cut = True; put(2, b'" + OUTPUT_CUT_MARK + "\\n')",
    "for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP): signal.signal(s, stop)",
    "r, w = os.pipe()",
    "child = os.fork()",
    "if child == 0:",
    "    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP, signal.SIGPIPE, signal.SIGXFSZ): signal.signal(s, signal.SIG_DFL)",
    "    try:",
    "        os.dup2(w, 1); os.dup2(w, 2)",
    "        os.execvp(sys.argv[2], sys.argv[2:])",
    "    finally: os._exit(127)",
    "os.close(w)",
    "os.set_blocking(r, False)",
    "status = None",
    "while status is None:",
    "    if eof: time.sleep(0.1)",
    "    else: select.select([r], [], [], 0.1); pump()",
    "    if cut: stop(signal.SIGTERM, None)",
    "    try:",
    "        while status is None:",
    "            pid, st = os.waitpid(-1, os.WNOHANG)",
    "            if pid == 0: break",
    "            if pid == child: status = st",
    "    except ChildProcessError: sys.exit(127)",
    // the command has exited: what it left in the pipe, then a reader for what is left running (nothing is ended)
    "pump()",
    "if not eof and os.fork() == 0:",
    "    try:",
    "        for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP): signal.signal(s, signal.SIG_DFL)",
    "        n = os.open('/dev/null', os.O_RDWR)",
    "        os.set_blocking(r, True); os.dup2(r, 0); os.dup2(n, 1); os.dup2(n, 2)",
    "        os.execvp('cat', ['cat'])",
    "    finally: os._exit(0)",
    "code = os.waitstatus_to_exitcode(status)",
    "sys.exit(128 - code if code < 0 else code)"
].join("\n");
// The argv a command runs as: under `timeout` with a limit it never reaches (it gives the command its own process
// group and passes a TERM on to all of it), the reaper, the byte cap. inner: the command's own argv (bash -c, or
// bubblewrap's)
function outputCutMark() {
    return OUTPUT_CUT_MARK;
}

function outputByteCap() {
    return OUTPUT_BYTE_CAP;
}

// The UTF-8 length of text the shell read (a line break it took off not counted): the cut mark counts only when the
// command's output really reached the cap, as a command without the sandbox can write the mark itself (it can reach
// the wrapper's own stderr through /proc). An invalid byte read as U+FFFD counts 3
function utf8Length(text) {
    const s = String(text ?? "");
    let n = 0;
    for (let k = 0; k < s.length; k++) {
        const c = s.charCodeAt(k);
        n += c < 0x80 ? 1 : c < 0x800 || (c >= 0xD800 && c <= 0xDFFF) ? 2 : 3;
    }
    return n;
}

// (`timeout` with a limit never reached, 365d: the shell's own timer sends the TERM. Not 0: uutils' timeout before
// 0.13, the one in Ubuntu 26.04, holds back every signal when the limit is 0, and Stop would end nothing)
function cappedArgv(inner) {
    return ["timeout", "--kill-after=3", "365d", "python3", "-I", "-S", "-c", REAPER_SCRIPT,
            String(OUTPUT_BYTE_CAP)].concat(inner);
}

// The focused window's app id for the prompt's {WINDOWCLASS}: only letters, digits, . _ -, at most 64 of them (a
// window names itself, so its class is text from outside)
function safeAppId(text) {
    if (typeof text !== "string") return "";
    return text.replace(/[^A-Za-z0-9._-]/g, "").slice(0, 64);
}
