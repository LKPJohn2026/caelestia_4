#!/usr/bin/env python3
"""caelestia4: removes secrets and personal data from text that may be shown to an agent or put in a bug report.

A Python port of redact() in nexus-diagnostics.sh (that script keeps its sed; both run the shared vectors in
tools/tests/nexus-redaction/vectors.json and give the same output on the ones they both cover), plus:
  - e-mail addresses            -> [email]
  - MAC addresses               -> [mac]
  - words found at run time     -> [monitor] (crash-report.py passes the screen names, makes and models it read
                                   from `hyprctl monitors -j`; nothing about the screens is in this file)
Like sed, it works line by line, so a pattern never reaches over a line break.

Usage:
  redact.py              text on stdin, the same text without secrets on stdout
  redact.py --replace    stdin is a JSON object {"text": "...", "replace": ["word", ...]}; the words are replaced
                         as well (each at least 3 characters, matched as written, ignoring case)
Exit codes: 0 done, 2 wrong usage or bad JSON.

From another script, under `python3 -I` (which leaves this folder off the import path), load it by path:
  spec = importlib.util.spec_from_file_location("c4redact", os.path.join(os.path.dirname(
      os.path.realpath(__file__)), "redact.py"))
and call redact(text, replace=[...]).
"""
import json
import os
import re
import sys

REMOVED = "<removed>"
# A replace word shorter than this would match inside too many ordinary words
MIN_WORD = 3

# The pieces of the sed patterns: an optional quote, and a value (up to a space, quote, comma, ;, } or &). In the
# C locale sed's [[:space:]] is ASCII whitespace; sed sees one line at a time, so no newline is ever in it.
_Q = r"[\"']?"
_V = r"[^\s\"',;}&]+"
_SP = r"[ \t\v\f\r]"
_F = re.ASCII
_I = re.ASCII | re.IGNORECASE

# In the order of nexus-diagnostics.sh's sed -e lines; each (pattern, replacement)
_RULES = [
    # "Authorization: Basic …" (the scheme and the value), also Proxy-Authorization and = instead of :
    (re.compile(r"((proxy-)?authori[sz]ation" + _Q + _SP + r"*[:=]" + _SP + r"*" + _Q + r")((basic|bearer|digest"
                r"|token|negotiate)" + _SP + r"+)?" + _V, _I), r"\1" + REMOVED),
    (re.compile(r"(bearer" + _SP + r"+)" + _V, _I), r"\1" + REMOVED),
    (re.compile(r"\b([Bb]asic" + _SP + r"+)[A-Za-z0-9+/]{8,}={0,2}", _F), r"\1" + REMOVED),
    # A secret-named k=v or k: v (api_key=, X_API_KEY=, x-api-key:)
    (re.compile(r"([a-z0-9_-]*(key|token|secret|passw(or)?d|pwd|passphrase|auth|cookie|credentials?)" + _Q + _SP
                + r"*[:=]" + _SP + r"*" + _Q + r")" + _V, _I), r"\1" + REMOVED),
    # "password …", "token '…'" with no colon
    (re.compile(r"\b((passw(or)?d|passphrase|token|secret)s?" + _SP + r"+(is" + _SP + r"+)?" + _Q + r")" + _V, _I),
     r"\1" + REMOVED),
    # user:pass@ in a URL
    (re.compile(r"(://[^/\s:@]+:)[^/\s@]+@", _F), r"\1" + REMOVED + "@"),
    # Key-like words
    (re.compile(r"\b(sk-|sk_|ghp_|gho_|ghs_|github_pat_|glpat-|xox[abprs]-|AIza)[A-Za-z0-9_-]+", _F), REMOVED),
]
# Not in the sed. The parts of an address stop at brackets, quotes, slashes and colons, so a URL's user:pass@host
# (already <removed> above) or the < > around an address are not taken with it; the domain needs a dot.
_EMAIL = re.compile(r"[^\s@<>()\[\]{}\"',;:/\\]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", _F)
# Not inside a longer hex word; a colon after it ("aa:…:ff: up") still counts
_MAC = re.compile(r"(?<![0-9a-f])([0-9a-f]{2}:){5}[0-9a-f]{2}(?![0-9a-f])", _I)


def _home():
    home = os.environ.get("HOME", "").rstrip("/")
    # An empty or root home would turn every path into ~
    return home if home.startswith("/") and len(home) > 1 else ""


def _words(replace):
    words = {w for w in (replace or []) if isinstance(w, str) and len(w.strip()) >= MIN_WORD}
    # The longest first, so "Maker Panel 27" goes whole before "Maker" could cut it in two
    return sorted((w.strip() for w in words), key=len, reverse=True)


def redact_line(line, words=(), home=None):
    for pattern, repl in _RULES:
        line = pattern.sub(repl, line)
    line = _EMAIL.sub("[email]", line)
    line = _MAC.sub("[mac]", line)
    for word in words:
        line = re.sub(re.escape(word), "[monitor]", line, flags=re.IGNORECASE)
    home = _home() if home is None else home
    if home:
        line = line.replace(home, "~")
    return line


def redact(text, replace=None, home=None):
    """The text without secrets, e-mail and MAC addresses, the replace words, and with $HOME as ~."""
    if not isinstance(text, str):
        text = "" if text is None else str(text)
    words = _words(replace)
    home = _home() if home is None else home
    return "".join(redact_line(line, words, home) for line in text.splitlines(keepends=True))


def main(argv):
    if argv not in ([], ["--replace"]):
        print("usage: redact.py [--replace]  (text, or with --replace a JSON object, on stdin)", file=sys.stderr)
        return 2
    data = sys.stdin.buffer.read().decode("utf-8", "replace")
    replace = None
    if argv:
        try:
            obj = json.loads(data)
        except (ValueError, RecursionError):
            print("redact.py: stdin is not JSON", file=sys.stderr)
            return 2
        if not isinstance(obj, dict) or not isinstance(obj.get("text"), str) \
                or not isinstance(obj.get("replace", []), list):
            print('redact.py: want {"text": "...", "replace": [...]}', file=sys.stderr)
            return 2
        data, replace = obj["text"], obj.get("replace", [])
    sys.stdout.write(redact(data, replace))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
