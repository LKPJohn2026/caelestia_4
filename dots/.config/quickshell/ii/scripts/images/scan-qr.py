#!/usr/bin/env python3
"""caelestia4: reads a QR code on the screen (the region selector's QR code action, Super+Shift+D).

  scan-qr.py --crop WxH+X+Y FILE     run as python3 -I. FILE is the selector's temporary picture, removed whatever happens

Text and links go to the clipboard, and a notification says what was found. This program opens, joins and runs nothing by
itself and makes no network request: a link has a button, which names the real host first. A Wi-Fi password or a sign-in
key is never shown, and copied only when its button is pressed, marked as sensitive, so that the clipboard history leaves
it out.
zbarimg reads the code: pictures come from strangers, so it runs as a short process of its own, only for QR codes (bar
codes are "found" in ordinary text), and with --nodbus, as it would tell the whole session what it read.
"""
import base64
import binascii
import importlib.util
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import unicodedata
import xml.etree.ElementTree
from pathlib import Path
from urllib.parse import urlsplit

DATA = "{http://zbar.sourceforge.net/2008/barcode}data"
LONGEST = 4096  # characters of one code; the largest there is holds 2953 bytes
SHOWN = 300  # characters in the notification
SECRET = re.compile(r"\s*(WIFI:|otpauth:|otpauth-migration:)", re.I)
NONE, FAILED = object(), object()


def _load_tr():
    spec = importlib.util.spec_from_file_location("c4_tr", Path(__file__).resolve().parent.parent / "caelestia4/tr.py")
    sys.dont_write_bytecode = True
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.tr


tr = _load_tr()


def run(argv, seconds, **more):
    """The finished process, or None when it isn't installed or takes too long"""
    try:
        return subprocess.run(argv, timeout=seconds, check=False, stdin=None if "input" in more else subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, **more)
    except (OSError, subprocess.TimeoutExpired):
        return None


# ---- Reading the picture

def codes_in(picture, raw):
    """The bytes of each code in it, NONE or FAILED. raw: as they are in the code; else as zbar converts them to UTF-8"""
    done = run(["zbarimg", "--nodbus", "--quiet", "--xml", "-Sdisable", "-Sqrcode.enable", "-Stest-inverted",
                *(["-Sqrcode.binary"] if raw else []), str(picture)], 10, stdout=subprocess.PIPE)
    if done is not None and done.returncode == 4:
        return NONE
    if done is None or done.returncode != 0:
        return FAILED
    found = []
    try:
        for data in xml.etree.ElementTree.fromstring(done.stdout).iter(DATA):
            text = data.text or ""
            # zbar uses base64 for whatever has unusual bytes, which in many languages is any text
            found.append(base64.b64decode(text) if data.get("format") == "base64" else text.encode())
    except (xml.etree.ElementTree.ParseError, binascii.Error, ValueError):
        return FAILED
    return found or NONE


def read(picture):
    """The texts in it, NONE or FAILED"""
    # As they are first: a code doesn't say which characters it has, and zbar takes short UTF-8 texts for Japanese or
    # Chinese ones of another encoding. What isn't UTF-8 is left to zbar's guess
    found = codes_in(picture, True)
    if found is NONE:
        return NONE
    try:
        texts = [data.decode() for data in found] if found is not FAILED else None
    except UnicodeDecodeError:
        texts = None
    if texts is None:
        found = codes_in(picture, False)
        if found is NONE or found is FAILED:
            return FAILED
        texts = [data.decode(errors="replace") for data in found]
    return list(dict.fromkeys(text[:LONGEST] for text in texts))  # each once, in their order


def cut_out(geometry, image, cut):
    """Whether it worked. The picture of the whole screen isn't needed any more then, and goes at once: the selector gives
    the next one the same name, so later it could be that one's"""
    try:
        done = run(["magick", image, "-crop", geometry, "+repage", f"PNG:{cut}"], 20, stdout=subprocess.DEVNULL)
    finally:
        Path(image).unlink(missing_ok=True)
    return done is not None and done.returncode == 0


def scan(geometry, cut, attempt):
    texts = read(cut)
    # Again with what makes a small or tightly selected code readable: a margin and larger points, sharp and smooth. The
    # last one is for a light code on dark, whose margin has to be dark
    larger = max(int(n) for n in re.match(r"(\d+)x(\d+)", geometry).groups()) <= 1000
    border = ["-bordercolor", "white", "-border"]
    for change in ([*border, "20", *(["-filter", "point", "-resize", "400%"] if larger else [])],
                   [*border, "40", "-resize", "300%"] if larger else [],
                   ["-negate", *border, "40", *(["-resize", "300%"] if larger else [])]):
        if texts is not NONE:
            break
        if not change:
            continue
        done = run(["magick", str(cut), *change, f"PNG:{attempt}"], 20, stdout=subprocess.DEVNULL)
        if done is None or done.returncode != 0:
            return FAILED
        texts = read(attempt)
    return texts


# ---- What it says

def host_of(text):
    """The host a browser would go to when the text is a web address, else "". Everything a browser reads differently from
    this function, or that hides something, makes it plain text"""
    hidden = any(c.isspace() or c == "\\" or unicodedata.category(c)[0] == "C" for c in text)
    if hidden or not re.match(r"https?://", text, re.I):
        return ""
    try:
        host = urlsplit(text).hostname or ""
    except ValueError:
        return ""
    # Letters outside ASCII in the form the network uses, so look-alikes show: bank.example with a Cyrillic a is
    # xn--bnk-6cd.example
    host = unicodedata.normalize("NFKC", host).lower().replace("\u3002", ".")
    if ":" not in host:
        host = ".".join(part if part.isascii() else "xn--" + part.encode("punycode").decode() for part in host.split("."))
    return host if re.fullmatch(r"[a-z0-9._-]+|[0-9a-f:.]+", host) else ""


def network_name(text):
    """S: of WIFI:T:WPA;S:name;P:password;; with its \\; \\: \\, \\\\ undone"""
    for field in re.findall(r"((?:\\.|[^\\;])*);", re.sub(r"(?i)^\s*WIFI:", "", text) + ";", re.S):
        if field[:2].upper() == "S:":
            return re.sub(r"\\(.)", r"\1", field[2:], flags=re.S)
    return ""


def shown(text):
    """For the notification: one that can't break its lines or turn its letters round"""
    text = re.sub("[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]", "", text)
    text = "".join(" " if unicodedata.category(c) in ("Cc", "Zl", "Zp") and c != "\n" else c for c in text).strip()
    return text if len(text) <= SHOWN else text[:SHOWN - 1] + "…"


def notify(summary, body="", action=""):
    """Whether its button was pressed. It leaves with its popup (-e); in Do not disturb it stays in the sidebar, and after
    an hour nothing waits for it. The hints: modules/caelestia/notifications/Notification.qml. No icon to copy the text:
    it isn't always what the code says"""
    text = shown(body).replace("\\", "\\\\")  # notify-send reads \n, \t, \101 and the like in it
    button = ["-A", f"open={action}"] if action else []
    done = run(["notify-send", "-e", "-a", "QR code", "-h", "boolean:x-caelestia4-expand:true",
                "-h", "boolean:x-caelestia4-plain:true", "-h", "boolean:x-caelestia4-no-copy:true",
                *button, "--", summary, text], 3600, stdout=subprocess.PIPE)
    return bool(action) and done is not None and done.stdout.strip() == b"open"


def copy(text, *options):
    run(["wl-copy", *options, "--type", "text/plain"], 10, input=text.encode(), stdout=subprocess.DEVNULL)


def tell(texts):
    if texts is FAILED:
        missing = shutil.which("zbarimg") is None
        notify(tr("Couldn't read the QR code"), tr("Install the package %1", "zbar") if missing else "")
        return 1
    if texts is NONE:
        notify(tr("No QR code found"), tr("Select the whole code with a little space around it"))
        return 1
    several = len(texts) > 1
    everything = "\n".join(texts)
    secret = next((t for t in texts if SECRET.match(t)), None)
    if secret is not None:
        body = ""
        if several:
            summary = tr("Several QR codes, one with a secret")
        elif secret.lstrip()[:5].upper() == "WIFI:":
            summary, body = tr("QR code with a Wi-Fi password"), network_name(secret)
        else:
            summary = tr("QR code with a sign-in key")
        if notify(summary, body, tr("Copy")):
            copy(everything, "--sensitive")
        return 0
    copy(everything)
    host = "" if several else host_of(everything)
    if not host:
        notify(tr("Several QR codes copied") if several else tr("QR code copied"), everything)
    elif notify(tr("QR code: a link to %1", host), everything, tr("Open link")):
        # uwsm-app: a browser started here is not part of the shell, which would close it when it restarts
        opener = ["uwsm-app", "--"] if shutil.which("uwsm-app") else []
        subprocess.Popen([*opener, "xdg-open", everything], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    return 0


def main(argv):
    if len(argv) != 3 or argv[0] != "--crop" or not re.fullmatch(r"[0-9]+x[0-9]+\+[0-9]+\+[0-9]+", argv[1]):
        print("scan-qr.py: --crop WxH+X+Y FILE", file=sys.stderr)
        if argv and argv[0] == "--crop" and len(argv) == 3:
            Path(argv[2]).unlink(missing_ok=True)
        return 2
    _, geometry, image = argv
    # An end from outside takes the pictures with it, too
    for number in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(number, lambda *_: sys.exit(1))
    folder = None
    try:
        with tempfile.TemporaryDirectory(prefix="caelestia4-qr.", dir=os.environ.get("XDG_RUNTIME_DIR") or None) as folder:
            cut = Path(folder, "cut.png")
            texts = scan(geometry, cut, Path(folder, "attempt.png")) if cut_out(geometry, image, cut) else FAILED
    except OSError:
        texts = FAILED
    finally:
        if folder is None:  # it didn't come to cut_out
            Path(image).unlink(missing_ok=True)
    return tell(texts)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
