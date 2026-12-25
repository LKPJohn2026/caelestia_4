#!/usr/bin/env python3
"""caelestia4: the expression of caelestia4-clip-persist.service on the formats programs offer (run.sh). wl-clip-persist
takes a copy when every format in it matches; the expression means the same in its Rust engine and in Python's re."""
import re
import shlex
import sys

TEXT = ["text/plain", "text/plain;charset=utf-8", "UTF8_STRING", "STRING", "TEXT"]
TAKEN = {
    "wl-copy": TEXT,
    "kitty": TEXT + ["application/glfw+clipboard-4711"],
    "Chromium, Electron": TEXT + ["text/html", "chromium/x-internal-source-rfh-token", "chromium/x-source-url",
                                  "chromium/x-web-custom-data"],
    "Firefox": TEXT + ["text/html", "text/_moz_htmlcontext", "text/_moz_htmlinfo", "text/x-moz-url-priv", "COMPOUND_TEXT",
                       "SAVE_TARGETS"],
    "a GTK 3 text field": TEXT + ["GTK_TEXT_BUFFER_CONTENTS"],
    "an X11 program": ["TIMESTAMP", "TARGETS", "MULTIPLE", "UTF8_STRING", "STRING", "TEXT"],
    "a screenshot": ["image/png"],
    "a picture from a page": ["text/html", "image/png", "chromium/x-source-url"],
    "a drawing as text": ["image/svg+xml", "text/plain"],
}
LEFT = {
    "KeePassXC": TEXT + ["x-kde-passwordManagerHint"],
    "a secret alone": ["x-kde-passwordManagerHint"],
    "LibreOffice Writer": TEXT + ["text/html", "text/rtf", "application/x-openoffice-embed-source-xml;windows_formatname=\"x\"",
                                  "application/x-openoffice-link;windows_formatname=\"Link\""],
    "rich text": TEXT + ["application/rtf"],
    "files cut in Dolphin": ["text/uri-list", "text/plain", "application/x-kde-cutselection"],
    "files copied in Nautilus or Thunar": ["x-special/gnome-copied-files", "text/uri-list", "UTF8_STRING"],
    "files from a sandboxed app": ["text/uri-list", "application/vnd.portal.filetransfer"],
    "Inkscape": ["image/x-inkscape-svg", "image/svg+xml", "image/png"],
    "a name that only starts like text": ["text/plain", "STRINGS"],
    "a name that only ends like text": ["x-text/plain"],
}


def main(unit):
    lines = [line.rstrip("\n") for line in open(unit, encoding="utf-8")]
    raw = [line.split("=", 1)[1] for line in lines if line.startswith("ExecStart=")]
    fails = []

    def check(ok, what):
        print(("ok: " if ok else "FAIL: ") + what)
        if not ok:
            fails.append(what)

    check(len(raw) == 1, "one command")
    # What systemd would read as something else: a % specifier, a backslash, a $ that isn't doubled
    check(not re.search(r"[%\\]", raw[0]) and "$" not in raw[0].replace("$$", ""), "nothing in it is systemd's to replace")
    argv = shlex.split(raw[0].replace("$$", "$"))
    options = dict(zip(argv[1:], argv[2:]))
    check(options.get("--clipboard") == "regular", "the primary selection is not touched")
    check(options.get("--selection-size-limit") == str(32 * 1024 * 1024), "at most 32 MiB")
    regex = re.compile(options["--all-mime-type-regex"])
    for want, cases in ((True, TAKEN), (False, LEFT)):
        for name, formats in cases.items():
            check(all(regex.search(f) for f in formats) is want, f"{'stays' if want else 'left to its app'}: {name}")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
