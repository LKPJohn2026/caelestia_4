#!/usr/bin/env python3
"""caelestia4: tests of scripts/images/scan-qr.py (Super+Shift+D): what is copied and said for each kind of code, that
nothing is opened without the button, that a password or a key is never shown, that nothing stays behind, and how look-alike
and misleading addresses are named.

  python3 -I tools/tests/scan-qr/run.py

Offline, with a made-up home and runtime folder. magick, zbarimg, wl-copy, notify-send, uwsm-app and xdg-open are stubs
that write down their arguments; zbarimg's answers are what a case gives it, one for each call, and the notification's
stub answers at once. The three pictures beside this file are read with the real magick and zbarimg where those are
installed (always in CI): a plain code, a light one on dark in Japanese, and one of a single pixel for each point, cut
without a margin.
"""
import base64
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
II = REPO / "dots/.config/quickshell/ii"
SCRIPT = II / "scripts/images/scan-qr.py"
CROP = "300x200+5+6"
failures = []

# Every stub adds a line of JSON to $OUT/calls: its name, arguments and what it was given
STUB = r"""#!/usr/bin/env -S python3 -I
import json, os, re, shutil, sys, time
from pathlib import Path
out, name, args = Path(os.environ["OUT"]), Path(sys.argv[0]).name, sys.argv[1:]
given = sys.stdin.buffer.read().decode() if name == "wl-copy" else ""
if name == "notify-send":  # the real one undoes backslashes in the text
    said = {"n": b"\n", "t": b"\t", "r": b"\r", "b": b"\b", "f": b"\f", "v": b"\v"}
    def undo(m):
        return bytes([int(m[1], 8) & 255]) if m[1][0] in b"01234567" else said.get(m[1].decode("latin-1"), m[1])
    args[-1] = re.sub(rb"\\([0-7]{1,3}|.)", undo, args[-1].encode(), flags=re.S).decode()
with open(out / "calls", "a") as f:
    f.write(json.dumps([name, args, given]) + "\n")
if name == "magick":
    shutil.copy(args[0], args[-1].removeprefix("PNG:"))
    if os.environ.get("HANG"):
        time.sleep(60)
    sys.exit(int(os.environ.get("MAGICK_FAILS", "0")))
if name == "zbarimg":
    answers = json.loads((out / "answers").read_text())
    status, text = answers.pop(0)
    if os.environ.get("NEXT"):  # the selector's next picture of that screen comes meanwhile
        (out / "image-TEST-7").write_text("next")
    (out / "answers").write_text(json.dumps(answers))
    sys.stdout.buffer.write(text.encode("latin-1"))
    sys.exit(status)
if name == "notify-send" and os.environ.get("PRESS"):
    print("open")
"""


def check(ok, what):
    print(f"{'ok' if ok else 'FAIL'}: {what}")
    if not ok:
        failures.append(what)


def codes(*texts):
    """What zbarimg prints for these codes: base64 for whatever isn't plain ASCII, as the real one"""
    out = "<barcodes xmlns='http://zbar.sourceforge.net/2008/barcode'>\n<source href='x'>\n<index num='0'>\n"
    for text in texts:
        data = text if isinstance(text, bytes) else text.encode()
        if all(32 <= b < 127 for b in data):
            body = f"<data><![CDATA[{data.decode()}]]></data>"
        else:
            body = f"<data format='base64' length='{len(data)}'><![CDATA[\n{base64.b64encode(data).decode()}\n]]></data>"
        out += f"<symbol type='QR-Code' quality='1' orientation='UP'>{body}</symbol>\n"
    return [0, out + "</index>\n</source>\n</barcodes>\n"]


NOTHING = [4, "<barcodes xmlns='http://zbar.sourceforge.net/2008/barcode'>\n<source href='x'>\n</source>\n</barcodes>\n"]


class Case:
    def __init__(self, root, answers, stubs=("magick", "zbarimg", "wl-copy", "notify-send", "uwsm-app", "xdg-open"),
                 picture=b"picture", crop=CROP, real=False, **env):
        self.dir = Path(tempfile.mkdtemp(dir=root))
        for d in ("bin", "run", "home/.config/illogical-impulse"):
            (self.dir / d).mkdir(parents=True)
        (self.dir / "run").chmod(0o700)
        for name in stubs:
            (self.dir / "bin" / name).write_text(STUB)
            (self.dir / "bin" / name).chmod(0o755)
        # Only what is needed besides, so that a program of this computer is never taken for a missing stub
        for name in ("env", "python3", *(("magick", "zbarimg") if real else ())):
            (self.dir / "bin" / name).symlink_to(shutil.which(name))
        (self.dir / "answers").write_text(json.dumps(answers))
        self.image = self.dir / "image-TEST-7"
        self.image.write_bytes(picture)
        self.argv = [sys.executable, "-I", str(SCRIPT), "--crop", crop, str(self.image)]
        self.env = {"PATH": str(self.dir / "bin"), "HOME": str(self.dir / "home"), "XDG_RUNTIME_DIR": str(self.dir / "run"),
                    "LANG": "C.UTF-8", "OUT": str(self.dir), **env}

    def go(self):
        done = subprocess.run(self.argv, env=self.env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, timeout=60, check=False)
        self.status, self.said = done.returncode, done.stdout.decode()
        return self

    def calls(self, name):
        try:
            lines = (self.dir / "calls").read_text().splitlines()
        except FileNotFoundError:
            return []
        return [(args, given) for n, args, given in map(json.loads, lines) if n == name]

    @property
    def clean(self):
        return not self.image.exists() and not list((self.dir / "run").iterdir())

    @property
    def copied(self):
        """What is on the clipboard, and with which options"""
        calls = self.calls("wl-copy")
        return [(given, "--sensitive" in args) for args, given in calls]

    @property
    def note(self):
        """The one notification: title, text, button"""
        (args, _), = self.calls("notify-send")
        title, text = args[args.index("--") + 1:]
        button = args[args.index("-A") + 1].partition("=")[2] if "-A" in args[:args.index("--")] else ""
        return title, text, button

    def opened(self):
        """The browser is started and left alone, so its call may come after the script's end"""
        for _ in range(400):
            if self.calls("uwsm-app") or self.calls("xdg-open"):
                break
            time.sleep(0.05)
        return [args for args, _ in self.calls("uwsm-app")]


def kinds(root):
    link = "https://example.org/a?b=1&c=%20d"
    c = Case(root, [codes(link)]).go()
    check(c.copied == [(link, False)] and c.note == ("QR code: a link to example.org", link, "Open link"),
          "a link is copied and named by its host")
    check(not c.calls("uwsm-app") and not c.calls("xdg-open"), "and not opened without its button")
    check(c.clean and c.status == 0, "nothing stays behind")
    (args, _), = c.calls("zbarimg")
    check({"--nodbus", "--quiet", "--xml", "-Sdisable", "-Sqrcode.enable"} <= set(args),
          "zbarimg looks for QR codes alone, and never tells the session")
    (args, _), = c.calls("magick")
    check(args[:4] == [str(c.image), "-crop", CROP, "+repage"], "only the selected part is read")
    (args, _), = c.calls("notify-send")
    check("-e" in args and "boolean:x-caelestia4-expand:true" in args and "boolean:x-caelestia4-plain:true" in args
          and "boolean:x-caelestia4-no-copy:true" in args and args[args.index("-a") + 1] == "QR code",
          "the notification shows its button, is plain text and has no icon to copy that")
    c = Case(root, [codes(link)], PRESS="1").go()
    check(c.opened() == [["--", "xdg-open", link]], "the button opens exactly that address, once")
    c = Case(root, [codes(link)], stubs=("magick", "zbarimg", "wl-copy", "notify-send", "xdg-open"), PRESS="1").go()
    c.opened()
    check([a for a, _ in c.calls("xdg-open")] == [[link]], "without uwsm-app, too")

    for text, host in (("https://bank.example@evil.example/", "evil.example"),
                       ("HTTPS://Example.ORG:8443/x", "example.org"),
                       ("https://b\u0430nk.example/", "xn--bnk-6cd.example"),
                       ("https://fa\u00df.example/", "xn--fa-hia.example"),
                       ("https://\u4f8b\u3048.jp/\u30d1\u30b9", "xn--r8jz45g.jp"),
                       ("https://evil\u3002example/", "evil.example"),
                       ("http://[::1]:80/", "::1")):
        c = Case(root, [codes(text)]).go()
        check(c.note[0] == f"QR code: a link to {host}" and c.note[2] == "Open link", f"{text} goes to {host}")
    for text in ("javascript:alert(1)", "file:///etc/passwd", "tel:123", "https://a.example/\nx", "https://a.example/ x",
                 "https://evil.example\\@bank.example/", "https:///x", "https://a.example/\u202egpj.exe", "https://[x/",
                 "https://%65vil.example/", "see https://a.example/", "-rf <b>bold</b>"):
        c = Case(root, [codes(text)], PRESS="1").go()
        check(c.note[0] == "QR code copied" and c.note[2] == "" and c.copied == [(text, False)]
              and not c.calls("uwsm-app") and not c.calls("xdg-open"), f"{text!r} is only text")
    check(c.note[1] == text, "text reaches the notification as it is")
    for text in (r"C:\new\table DOMAIN\user", r"\342\200\256gpj \\ \x"):
        c = Case(root, [codes(text)]).go()
        check(c.note[1] == text and c.copied == [(text, False)], f"backslashes are only backslashes: {text}")
    c = Case(root, [codes("a\tb\x07c\u202ed" + "x" * 500)]).go()
    check(c.note[1].startswith("a b cdx") and len(c.note[1]) == 300, "but for control characters and its length")


def secrets(root):
    for text, title, body in ((r"WIFI:T:WPA;S:My \;net\\;P:hun\;ter2;;", "QR code with a Wi-Fi password", "My ;net\\"),
                              ("wifi:P:hunter2;S:Caf\u00e9;;", "QR code with a Wi-Fi password", "Caf\u00e9"),
                              ("otpauth://totp/x?secret=HUNTER2", "QR code with a sign-in key", ""),
                              ("OTPAUTH-MIGRATION://offline?data=hunter2", "QR code with a sign-in key", "")):
        c = Case(root, [codes(text)]).go()
        check(c.note == (title, body, "Copy") and c.copied == [], f"{text[:12]}…: said, not copied")
        check(not re.search("hun.?;?ter2", (c.dir / "calls").read_text() + c.said, re.I), "its secret is in no command")
        c = Case(root, [codes(text)], PRESS="1").go()
        check(c.copied == [(text, True)], "Copy copies it as sensitive")
    c = Case(root, [codes("hello", "WIFI:S:a;P:hunter2;;")]).go()
    check(c.note == ("Several QR codes, one with a secret", "", "Copy") and c.copied == [], "one secret among several hides all")


def several(root):
    c = Case(root, [codes("https://a.example/", "two", "https://a.example/")]).go()
    check(c.note == ("Several QR codes copied", "https://a.example/\ntwo", "") and c.copied == [("https://a.example/\ntwo", False)],
          "several codes: a line for each, each once, no button")
    c = Case(root, [codes("same", "same")]).go()
    check(c.note[0] == "QR code copied" and c.copied == [("same", False)], "the same one twice is one")


def letters(root):
    for text in ("Xin chào, Đà Nẵng", "こんにちは世界", "안녕하세요", "繁體中文"):
        c = Case(root, [codes(text)]).go()
        check(c.copied == [(text, False)] and "-Sqrcode.binary" in c.calls("zbarimg")[0][0], f"{text} stays what it is")
    # Bytes of another encoding: zbar's own conversion is asked for
    c = Case(root, [codes("日本".encode("shift_jis")), codes("日本")]).go()
    check(c.copied == [("日本", False)] and "-Sqrcode.binary" not in c.calls("zbarimg")[1][0], "another encoding is zbar's to convert")
    c = Case(root, [[0, "<barcodes>caf\xe9"], codes("café")]).go()
    check(c.copied == [("café", False)], "also when its bytes make the answer unreadable")


def failures_of_all_kinds(root):
    c = Case(root, [NOTHING, codes("small")]).go()
    check(c.copied == [("small", False)] and "400%" in c.calls("magick")[1][0], "not found at first: again, enlarged and with a margin")
    c = Case(root, [NOTHING] * 4).go()
    check(c.note == ("No QR code found", "Select the whole code with a little space around it", "") and c.copied == []
          and c.clean and c.status != 0, "none at all: said")
    c = Case(root, [NOTHING] * 4, crop="3000x2000+0+0").go()
    check(c.note[0] == "No QR code found" and not any("%" in a for args, _ in c.calls("magick") for a in args),
          "a large part of the screen isn't made larger still")
    c = Case(root, [NOTHING, codes("late")], NEXT="1").go()
    check(c.copied == [("late", False)] and c.image.read_bytes() == b"next", "the picture of a selection made meanwhile is left alone")
    c = Case(root, [])
    c.env["XDG_RUNTIME_DIR"] = str(c.dir / "gone")
    c.go()
    check(c.note[0] == "Couldn't read the QR code" and c.clean, "no folder to work in: said, and the picture goes")
    for what, c in (("zbarimg fails", Case(root, [[1, ""], [1, ""]])), ("nonsense from zbarimg", Case(root, [[0, "x"], [0, "x"]])),
                    ("magick fails", Case(root, [], MAGICK_FAILS="1"))):
        c.go()
        check(c.note == ("Couldn't read the QR code", "", "") and c.copied == [] and c.clean and c.status != 0, f"{what}: said")
    c = Case(root, [], stubs=("magick", "wl-copy", "notify-send")).go()
    check(c.note == ("Couldn't read the QR code", "Install the package zbar", "") and c.clean, "zbar missing: says what to install")
    c = Case(root, [], crop="1x1+0+0;x").go()
    check(c.status == 2 and not (c.dir / "calls").exists() and c.clean, "a region that is none is refused")
    # Ended while it works on the picture
    c = Case(root, [], HANG="1")
    process = subprocess.Popen(c.argv, env=c.env, stdin=subprocess.DEVNULL)
    for _ in range(400):
        if c.calls("magick"):
            break
        time.sleep(0.05)
    process.send_signal(signal.SIGTERM)
    process.wait(timeout=60)
    check(c.clean and not c.calls("notify-send"), "ended early, the pictures go too")


def language(root):
    c = Case(root, [codes("https://a.example/")])
    (c.dir / "home/.config/illogical-impulse/config.json").write_text(json.dumps({"language": {"ui": "vi_VN"}}))
    c.go()
    check(c.note[0] == "Mã QR: liên kết đến a.example" and c.note[2] == "Mở liên kết", "in the shell's language")


def real(root):
    if not shutil.which("zbarimg") or not shutil.which("magick"):
        check(not os.environ.get("GITHUB_ACTIONS"), "zbarimg and magick are not installed: the real pictures are not read")
        return
    for name, text in (("link", "https://example.org/a?b=1"), ("light-on-dark", "こんにちは"), ("small-and-tight", "https://example.org/tight")):
        picture = (HERE / f"{name}.png").read_bytes()
        width, height = (int.from_bytes(picture[i:i + 4], "big") for i in (16, 20))
        c = Case(root, [], stubs=("wl-copy", "notify-send"), picture=picture, crop=f"{width}x{height}+0+0", real=True).go()
        check(c.copied == [(text, False)] and c.clean, f"{name}.png is read: {text}")


def in_the_shell():
    """The parts that name each other"""
    action = (II / "modules/common/utils/ScreenshotAction.qml").read_text()
    case = action[action.index("case ScreenshotAction.Action.ScanQr:"):]
    case = case[:case.index("break;")]
    check("scan-qr.py" in case and '"python3", "-I"' in case and "bash" not in case, "the region selector runs it with a list, not a shell script")
    enums = [re.search(r"enum (?:SnipAction|Action) \{([^}]*)\}", re.sub(r"//.*", "", (II / p).read_text()))[1].replace(",", " ").split()
             for p in ("modules/common/utils/ScreenshotAction.qml", "modules/caelestia/regionSelector/RegionSelection.qml",
                       "modules/ii/regionSelector/RegionSelection.qml")]
    # The region selector's own list goes on with what never reaches ScreenshotAction (Pin)
    check(enums[0] == enums[1][:len(enums[0])] == enums[2] and enums[0][-1] == "ScanQr", "the three lists of actions agree")
    selector = (II / "modules/caelestia/regionSelector/RegionSelector.qml").read_text()
    selection = (II / "modules/caelestia/regionSelector/RegionSelection.qml").read_text()
    keys = (REPO / "dots/.config/hypr/hyprland/keybinds.lua").read_text()
    check("actionPicked(RegionSelection.SnipAction.ScanQr)" in selection and "function qr(): void {\n            root.qr();" in selector
          and 'name: "regionQr"' in selector and '"SUPER + SHIFT + D", hl.dsp.global("quickshell:regionQr")' in keys,
          "it has a chip, an IPC call, a shortcut and a key")
    check(keys.count('"SUPER + SHIFT + D"') == 1, "the key is its own")


with tempfile.TemporaryDirectory(prefix="c4-scan-qr.") as tmp:
    for part in (kinds, secrets, several, letters, failures_of_all_kinds, language, real):
        part(Path(tmp))
in_the_shell()
print("scan-qr tests: " + ("FAILED" if failures else "OK"))
sys.exit(1 if failures else 0)
