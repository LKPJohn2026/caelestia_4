#!/usr/bin/env python3
"""caelestia4: tests for scripts/caelestia4/launcher-files.py (the launcher's file names), talked to over pipes as
Files.qml does, on a made-up tree in a temporary folder. It waits for answers and for the end of the process, never for
time. Run by run.sh."""
import json
import os
import pathlib
import subprocess
import sys
import tempfile

SCRIPT = pathlib.Path(__file__).resolve().parents[3] / "dots/.config/quickshell/ii/scripts/caelestia4/launcher-files.py"
fails = 0


def check(ok, what):
    global fails
    print(("ok: " if ok else "FAIL: ") + what)
    fails += not ok


class Lister:
    def __init__(self, *args, home=None):
        self.proc = subprocess.Popen([sys.executable, "-I", str(SCRIPT), *map(str, args)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, env={"HOME": str(home or "/none"), "LANG": "C.UTF-8"})
        self.id = 0

    def send(self, raw):
        self.proc.stdin.write(raw)
        self.proc.stdin.flush()

    def ask(self, text):
        """The last answer (done) to a question, and how many came before it."""
        self.id += 1
        self.send(json.dumps({"id": self.id, "q": text}).encode() + b"\n")
        early = 0
        while True:
            line = self.proc.stdout.readline()
            if not line:
                raise SystemExit("FAIL: launcher-files.py ended: " + self.proc.stderr.read().decode())
            reply = json.loads(line)
            if reply["id"] == self.id and reply["done"]:
                return reply["rows"], early
            early += reply["id"] == self.id

    def names(self, text):
        return [row["name"] for row in self.ask(text)[0]]

    def end(self):
        self.proc.stdin.close()
        code = self.proc.wait(timeout=60)
        return code, self.proc.stdout.read(), self.proc.stderr.read().decode()


def make(path, when=1_700_000_000):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("x")
    os.utime(path, (when, when))


with tempfile.TemporaryDirectory() as tmp:
    top = pathlib.Path(tmp).resolve()
    home, docs, pics = top / "home", top / "home/Documents", top / "home/Pictures"
    for name in ["report", "report.pdf", "report 2026.odt", "Annual report.odt", "myreports.txt", "sub/deep/report.md", "Độ trong suốt.txt",
                 "写真の設定.png", 'odd "quote" $(x).txt', "line\nbreak.txt", ".hidden-report", ".git/report-in-git", "node_modules/report-in-modules",
                 "app/build/report-in-build", "app/build.txt", "app/venv/report-in-venv", "ＷＩＤＥ.txt"]:
        make(docs / name)
    make(docs / "notes-old.txt", 1_600_000_000)
    make(docs / "notes-new.txt", 1_750_000_000)
    make(docs / "sub/notes-best.txt", 1_790_000_000)
    make(pics / "report.png")
    make(top / "outside/report-outside.txt")
    os.symlink(docs, docs / "sub/loop")
    os.symlink(top / "outside", docs / "link-report")
    with open(os.fsencode(docs) + b"/report-\xff.txt", "w"):
        pass
    before = sorted(str(p) for p in top.rglob("*"))

    lister = Lister("--", "~/Documents", str(pics), str(docs / "sub"), str(top / "missing"), home=home)
    rows = lister.ask("report")[0]
    check([r["name"] for r in rows] == ["report", "report.pdf", "report.png", "report.md", "report 2026.odt", "link-report", "Annual report.odt", "myreports.txt"],
          f"the whole name, the name without its ending, its start, a word, a part; less deep first: {[r['name'] for r in rows]}")
    check(rows[0] == {"path": str(docs / "report"), "name": "report", "dir": str(docs), "folder": False}, f"a row: {rows[0]}")
    check([(r["path"], r["folder"]) for r in lister.ask("DOCUMENTS")[0]] == [(str(docs), True)], "the folders themselves are found, as folders")
    check(lister.names("report odt") == ["Annual report.odt", "report 2026.odt"], "every typed word is in the name")
    check(lister.names("notes") == ["notes-new.txt", "notes-old.txt", "notes-best.txt"], "equals: the less deep first, then the newer one")
    check(lister.names("do trong") == ["Độ trong suốt.txt"] and lister.names("設定") == ["写真の設定.png"] and lister.names("wide") == ["ＷＩＤＥ.txt"],
          "accents, Japanese and full-width letters")
    check(lister.names('"quote" $(x)') == ['odd "quote" $(x).txt'] and lister.names("break") == ["line\nbreak.txt"], "quotes and a line break in a name")
    check(lister.names("in-git") == lister.names("in-modules") == lister.names("in-build") == lister.names("in-venv") == lister.names("hidden") == [],
          "hidden names, .git, node_modules, build and venv are left out")
    check(lister.names("build.txt") == ["build.txt"], "a file may be called build")
    check(lister.names("outside") == [] and len(lister.ask("deep")[0]) == 1, "links are not followed, also not in a circle, and a folder in a folder counts once")
    check(lister.names("") == lister.names("   ") == lister.names("zzz") == [], "nothing typed, nothing found: an empty answer")
    # What isn't a question is passed over; of several at once only the last one is answered
    lister.send(b'nonsense\n{"id": "x", "q": "report"}\n{"q": 1}\n[]\n\n{"id": 900, "q": "report"}\n{"id": 901, "q": "notes"}\n')
    line = json.loads(lister.proc.stdout.readline())
    check(line["id"] == 901 and line["rows"][0]["name"] == "notes-new.txt", f"the latest question wins: {line['id']}")
    # A question that comes in two halves
    lister.send(b'{"id": 902, "q": "not')
    lister.send(b'es"}\n')
    check(json.loads(lister.proc.stdout.readline())["id"] == 902, "a question in two halves is one")
    code, out, err = lister.end()
    check(code == 0 and out == b"" and err == "", f"the end of stdin ends it quietly (exit {code}, {err!r})")
    check(sorted(str(p) for p in top.rglob("*")) == before, "nothing was written")

    # A folder inside a hidden one of another's is not covered by it
    lister = Lister("--", str(docs), str(docs / ".git"))
    check(lister.names("in-git") == ["report-in-git"], "a hidden folder that is listed itself is read")
    lister.end()

    # Many files: the cap, the shallow ones first, and an answer while it still reads
    many = top / "many"
    for d in range(4):
        (many / f"d{d}").mkdir(parents=True)
        for n in range(1500):
            (many / f"d{d}" / f"file-{d}-{n}").touch()
    (many / "zz-top").touch()
    lister = Lister("--max-entries", "2000", "--", str(many))
    check(lister.names("zz-top") == ["zz-top"], "over the cap: what isn't deep is there")
    everything = sum(len(lister.ask(f"file-{d}-{n} ")[0]) > 0 for d, n in [(0, 7), (1, 7), (2, 7), (3, 7)])
    check(1 <= everything <= 2, f"and of the rest only as many as the cap lets in: {everything} of 4 folders")
    lister.end()
    lister = Lister("--", str(many))
    rows, early = lister.ask("file-")
    check(len(rows) == 8 and early <= 1, f"at most 8 rows and at most one answer before the last one: {len(rows)}, {early}")
    check([r["name"] for r in lister.ask("file-3-1499")[0]] == ["file-3-1499"], "without the cap: every file")
    # Its reader goes away in the middle
    lister.proc.stdout.close()
    lister.send(b'{"id": 5, "q": "file"}\n')
    code = lister.proc.wait(timeout=60)
    check(code == 0 and lister.proc.stderr.read() == b"", f"nobody reads any more: it ends quietly (exit {code})")

    # No folder at all
    lister = Lister("--", str(top / "missing"))
    check(lister.names("report") == [], "no folder: an empty answer")
    lister.end()

print(f"launcher-files: {fails} failed" if fails else "launcher-files: all passed")
sys.exit(1 if fails else 0)
