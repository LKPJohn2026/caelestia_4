.pragma library

// caelestia4: the terminal lists of xdg-terminal-exec (xdg-terminals.list), for Nexus > Apps > Terminal (AppsPage.qml).
// Read as uwsm reads them: the terminal is the first line that is an entry, `name.desktop` or `name.desktop:action`.
// Comments, `-name.desktop` and `+name.desktop` (the fallback search) and `/execarg_default:...` are not entries.

function isEntry(line) {
    return /^[A-Za-z_][A-Za-z0-9_.-]*\.desktop(:[A-Za-z0-9-]*)?$/.test(line.trim());
}

// The first entry of a list's text, or ""
function first(text) {
    const lines = text.split("\n");
    for (let i = 0; i < lines.length; i++)
        if (isEntry(lines[i]))
            return lines[i].trim();
    return "";
}

// The text with `entry` as its first entry. Every other line stays as it is, in its order; only the same entry further
// down goes, as it moved up. The same text when it is the first one already
function withFirst(text, entry) {
    if (text === "")
        return `# caelestia4: default terminal (uwsm -T / xdg-terminal-exec). Settings > Apps > Terminal\n${entry}\n`;
    if (first(text) === entry)
        return text;
    const eol = text.indexOf("\r\n") >= 0 ? "\r" : "";
    const lines = text.split("\n");
    const out = [];
    let placed = false;
    for (let i = 0; i < lines.length; i++) {
        if (!placed && isEntry(lines[i])) {
            out.push(entry + eol);
            placed = true;
        }
        if (lines[i].trim() !== entry)
            out.push(lines[i]);
    }
    if (placed)
        return out.join("\n");
    // No entry yet: at the end, on a line of its own
    return text + (text.endsWith("\n") ? "" : eol + "\n") + entry + eol + "\n";
}
