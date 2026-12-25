.pragma library

// caelestia4: which parts of a reply are maths (MessageTextBlock.qml has them drawn): $$...$$, \[...\], \(...\) and
// $...$. A dollar sign is money or a shell variable far more often, so a single one counts only by Pandoc's rules,
// and a bit more:
//   - it opens with no letter, digit, $ or backslash before it (US$5, \$5) and no space after it
//   - it closes with no space before it ("$0.75 / $3.75") and no letter or digit after it ("$5-$10", "$HOME/$USER"),
//     but for an ending ("the $n$th")
//   - there is no empty line in between, nor does it start as a price in a sentence ("$5 and 10$")
// Code spans are left alone. Each part is returned whole, with its delimiters, as it stands in the text.
function mathsIn(text) {
    const s = String(text ?? "");
    const found = [];
    // What closes nothing from here on doesn't further on either: looked for once (a reply is read again as it grows)
    const missing = {};
    const find = (what, from) => {
        const at = missing[what] ? -1 : s.indexOf(what, from);
        if (at < 0) missing[what] = true;
        return at;
    };
    let i = 0;
    while (i < s.length) {
        const c = s[i];
        let end = -1; // where the maths that starts here ends
        if (c === "`") {
            let n = 1;
            while (s[i + n] === "`") n++;
            const after = missing["code" + n] ? -1 : afterCode(s, i, n);
            if (after < 0) missing["code" + n] = true;
            i = after < 0 ? i + n : after;
            continue;
        }
        if (c === "\\") {
            const close = s[i + 1] === "[" ? "\\]" : s[i + 1] === "(" ? "\\)" : "";
            const at = close === "" ? -1 : find(close, i + 2);
            if (at > i + 2) end = at + 2;
            else { i += 2; continue; } // an escaped character: "\$" is only a dollar sign
        } else if (c === "$" && s[i + 1] === "$") {
            const at = find("$$", i + 2);
            if (at > i + 2) end = at + 2;
            else { i += 2; continue; }
        } else if (c === "$") {
            end = singleDollar(s, i);
        }
        if (end < 0) { i++; continue; }
        found.push(s.substring(i, end));
        i = end;
    }
    return found;
}

// After the code span that n backticks open at i, or -1 when nothing closes them
function afterCode(s, i, n) {
    let at = i + n;
    while ((at = s.indexOf("`", at)) >= 0) {
        let m = 1;
        while (s[at + m] === "`") m++;
        if (m === n) return at + m;
        at += m;
    }
    return -1;
}

function isWord(c) {
    return c !== undefined && /[A-Za-z0-9_\u00c0-\u024f\u1e00-\u1eff]/.test(c);
}

// The end of the $...$ that opens at i, or -1 when it is only a dollar sign
function singleDollar(s, i) {
    if (isWord(s[i - 1]) || s[i + 1] === undefined || /\s/.test(s[i + 1])) return -1;
    let at = i + 1;
    while (at < s.length && s[at] !== "$") at += s[at] === "\\" ? 2 : 1;
    if (at >= s.length || /\s/.test(s[at - 1]) || s[at + 1] === "$") return -1;
    if (isWord(s[at + 1]) && !/^(?:th|st|nd|rd|s|d|D)(?![A-Za-z0-9_])/.test(s.substr(at + 1, 3))) return -1;
    const inner = s.substring(i + 1, at);
    if (/\n[ \t]*\n/.test(inner) || /^\d[\d.,]*[ \t]+[A-Za-z\u00c0-\u024f\u1e00-\u1eff]{2,}/.test(inner)) return -1;
    return at + 1;
}
