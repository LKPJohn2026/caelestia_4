#!/usr/bin/env python3
"""caelestia4: checks subject-cut.py, which finds the subject of a wallpaper for the clock to stand behind: everything but
the model itself, which isn't in this repo and which CI has no OpenCV for (MODEL.md beside this says how to try it).

  python3 -I tools/tests/subject-cut/run.py

1. The model. A stand-in for curl writes a file of the test's making, and the script knows that file's hash instead of
   the real one: the right file is installed; one with another hash, another size, a cut-off one and a failed download
   leave no model and no .part, and don't touch a model that is there. The real address and hash are what they should be.
2. Nothing is downloaded behind anyone's back: a picture without a model ends in exit 4 and curl was never started.
3. The gate, on made-up numbers: one for each reason, and both sides of each limit.
4. The index, with a stand-in for the model that counts: a picture is done once, again when it changed or its mask is
   gone, a refusal and a failure are remembered, a video and moving pictures never get to the model, the last 40 stay,
   a picture that's gone takes its mask along, and what a killed run left is cleared. When the model can't be run at all
   nothing is remembered.
5. subject-cut-venv.sh starts it in the shell's environment, with its arguments as they are and its exit status.

Never touches the desktop, the real HOME or the network.
"""
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

HERE = Path(__file__).resolve().parent
SCRIPTS = HERE.parents[2] / "dots/.config/quickshell/ii/scripts/caelestia4"
SCRIPT = SCRIPTS / "subject-cut.py"
PNG = b"\x89PNG\r\n\x1a\n"
failures = []


def check(ok, what, got=None):
    print(f"{'ok' if ok else 'FAIL'}: {what}" + ("" if ok or got is None else f": {got!r}"))
    if not ok:
        failures.append(what)


root = Path(tempfile.mkdtemp(prefix="c4subject."))
home, stubs, walls = root / "home", root / "stubs", root / "walls"
for d in (home, stubs, walls):
    d.mkdir()
curl_log, served = root / "curl.log", root / "served"
curl_log.touch()
# Writes what is in `served` to the -o file (nothing without it) and ends with the number in `served.exit`
(stubs / "curl").write_text(f'''#!/bin/bash
printf '%s\\n' "$*" >>"{curl_log}"
while [[ $# -gt 0 ]]; do [[ $1 == -o ]] && out=$2; shift; done
[[ -e "{served}" ]] && cp "{served}" "$out"
exit "$(cat "{served}.exit" 2>/dev/null || echo 0)"
''')
(stubs / "curl").chmod(0o755)
env = {"HOME": str(home), "XDG_DATA_HOME": str(home / "data"), "XDG_CACHE_HOME": str(home / "cache"), "LANG": "C.UTF-8",
       "PATH": f"{stubs}:/usr/bin:/bin"}
os.environ.clear()
os.environ.update(env, C4_SANDBOX="1")
sys.dont_write_bytecode = True  # no __pycache__ in the dots
spec = importlib.util.spec_from_file_location("subject_cut", SCRIPT)
cut = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cut)
MODELS, CACHE = home / "data/caelestia4/models", home / "cache/caelestia4/subject"
MODEL = MODELS / "u2netp.onnx"


def asked():
    """curl's command lines so far"""
    return curl_log.read_text().splitlines()


def files(d):
    return sorted(p.name for p in d.iterdir()) if d.is_dir() else []


def index():
    return json.loads((CACHE / "index.json").read_text())["walls"]


try:
    # 1. the constants, before the test puts its own in
    check(cut.MODEL_URL == "https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx", "the model's address", cut.MODEL_URL)
    check(re.fullmatch(r"[0-9a-f]{64}", cut.MODEL_SHA256) and cut.MODEL_BYTES == 4_574_861, "a whole sha256 and the release's size")
    check(Path(cut.MODEL) == MODEL and Path(cut.CACHE) == CACHE, "where the files go", (cut.MODEL, cut.CACHE))

    # 2. as the shell starts it, with the real constants
    picture = walls / "a b.jpg"
    picture.write_bytes(b"a picture")
    MODELS.mkdir(parents=True)
    for what, content in (("no model", None), ("another file in its place", b"not it")):
        if content:
            MODEL.write_bytes(content)
        for args in ([str(picture)], ["--check-model"]):
            r = subprocess.run([sys.executable, "-I", str(SCRIPT), *args], env=env, capture_output=True, text=True)
            check(r.returncode == 4, f"{what}: {'a picture' if args[0][0] == '/' else args[0]} ends with 4", (r.returncode, r.stderr))
    MODEL.unlink()
    for args in ([], ["--get-model", "x"], ["--other"]):
        r = subprocess.run([sys.executable, "-I", str(SCRIPT), *args], env=env, capture_output=True, text=True)
        check(r.returncode == 2, f"wrong usage {args} ends with 2", r.returncode)
    check(asked() == [], "and nothing of that started a download", asked())

    # 1. the download
    good = b"the model" * 1000
    cut.MODEL_BYTES, cut.MODEL_SHA256 = len(good), hashlib.sha256(good).hexdigest()

    def serve(content, status=0):
        served.unlink(missing_ok=True)
        if content is not None:
            served.write_bytes(content)
        Path(f"{served}.exit").write_text(str(status))
        return cut.main(["--get-model"])

    bad = (("another file of the same size", b"X" + good[1:], 0, 3), ("one byte more", good + b"!", 0, 3),
           ("cut off", good[:500], 0, 3), ("cut off, and curl says so", good[:500], 28, 5), ("no file", None, 0, 5),
           ("no network", None, 6, 5))
    for what, content, status, code in bad:
        got = serve(content, status)
        check(got == code and files(MODELS) == [], f"{what}: ends with {code} and leaves nothing", (got, files(MODELS)))
    check(cut.main(["--check-model"]) == 4, "still no model")
    (MODELS / "u2netp.onnx.part").write_bytes(b"of a killed run")
    check(serve(good) == 0 and files(MODELS) == ["u2netp.onnx"] and MODEL.read_bytes() == good, "the right file is installed", files(MODELS))
    line = asked()[-1]
    check(line.startswith("-q ") and "--proto =https --proto-redir =https" in line and "--max-time" in line and line.endswith(cut.MODEL_URL),
          "curl: https only, also after a redirect, with a limit, from that address", line)
    n = len(asked())
    check(serve(b"") == 0 and len(asked()) == n and cut.main(["--check-model"]) == 0, "it is there: not fetched again")
    MODEL.write_bytes(b"spoilt")
    check(serve(None, 6) == 5 and MODEL.read_bytes() == b"spoilt" and serve(good) == 0 and MODEL.read_bytes() == good,
          "a spoilt one is replaced, once the right one is there")

    # 3. the gate
    fine = {"highest": 0.99, "area": 0.2, "unsure": 0.1, "largest": 0.95}
    nan = float("nan")
    for want, change in (("", {}), ("none", {"highest": 0.79}), ("", {"highest": 0.8}), ("none", {"highest": nan}),
                         ("none", {"area": 0.0}), ("small", {"area": 0.029}), ("", {"area": 0.03}), ("", {"area": 0.6}),
                         ("large", {"area": 0.61}), ("", {"unsure": 0.22}), ("busy", {"unsure": 0.23}),
                         ("", {"largest": 0.75}), ("busy", {"largest": 0.74}), ("busy", {"unsure": nan})):
        got = cut.judge({**fine, **change})
        check(got == want, f"the gate: {change or 'a clear subject'} is {want or 'taken'}", got)

    # 4. the index
    class Picture:
        shape = (90, 160, 3)

    runs, answers = [], {}

    def run_model(path):
        runs.append(os.path.basename(path))
        answer = answers.get(os.path.basename(path), {})
        if isinstance(answer, Exception):
            raise answer
        return Picture, None, {**fine, **answer}

    def save_mask(_picture, _sure, dst):
        Path(dst).write_bytes(PNG)
        return [0, 100, 50, 0]

    real_net = cut.load_net
    cut.run_model, cut.save_mask, cut.load_net = run_model, save_mask, lambda: None

    def run(*paths):
        runs.clear()
        return cut.main([str(p) for p in paths])

    odd = walls / "ký \"tự\" $(x).png"
    odd.write_bytes(PNG + b"a still IDAT acTL")
    check(run(picture, odd, picture) == 0 and runs == [picture.name, odd.name], "each picture once", runs)
    entry = index()[str(picture)]
    check(entry["ok"] is True and entry["reason"] == "" and entry["cover"] == [0, 100, 50, 0] and entry["cells"] == cut.COVER_CELLS
          and (entry["width"], entry["height"]) == (160, 90) and Path(entry["mask"]).is_file(), "what the index says of a subject", entry)
    check(files(CACHE) == sorted([".lock", "index.json", *(Path(e["mask"]).name for e in index().values())]), "no other file is left", files(CACHE))
    check(run(picture, odd) == 0 and runs == [], "the second run has nothing to do", runs)
    before = entry["mask"]
    picture.write_bytes(b"another picture")
    check(run(picture) == 0 and runs == [picture.name] and index()[str(picture)]["mask"] != before and not Path(before).exists(),
          "a changed picture is done again, under a new name, and the old mask goes")
    Path(index()[str(picture)]["mask"]).unlink()
    check(run(picture) == 0 and runs == [picture.name] and Path(index()[str(picture)]["mask"]).is_file(), "a mask that's gone is made again")
    cut.VERSION += 1
    check(run(picture) == 0 and runs == [picture.name], "another version of the script does it again")

    plain, broken = walls / "plain.jpg", walls / "broken.jpg"
    answers.update({"plain.jpg": {"highest": 0.4}, "broken.jpg": ValueError("not a picture")})
    for p, reason in ((plain, "none"), (broken, "unreadable")):
        p.write_bytes(b"x")
        run(p)
        e = index()[str(p)]
        check(runs == [p.name] and e["ok"] is False and e["reason"] == reason and "mask" not in e, f"{p.name}: refused as {reason}", e)
        run(p)
        check(runs == [], "and that is remembered")

    webp = b"RIFF\0\0\0\0WEBPVP8X\x0a\0\0\0"
    for name, content, video in (("film.MP4", b"x", True), ("a.gif", b"GIF89a", True), ("gif.jpg", b"GIF89a", True),
                                 ("moving.webp", webp + b"\x02", True), ("still.webp", webp + b"\x10", False),
                                 ("moving.png", PNG + b"IHDR acTL IDAT", True), ("moving.avif", b"\0\0\0\x20ftypavis", True),
                                 ("still.avif", b"\0\0\0\x20ftypavif", False)):
        (walls / name).write_bytes(content)
        run(walls / name)
        e = index()[str(walls / name)]
        check((e["reason"] == "video" and runs == []) if video else e["ok"], f"{name} is {'moving: left out' if video else 'a still'}", (e, runs))

    # more than it keeps: the ones shown last stay. The times are the test's
    clock = [1000.0]

    class Time:
        @staticmethod
        def time():
            clock[0] += 1
            return clock[0]

    (CACHE / "index.json").unlink()
    cut.time = Time
    many = [walls / f"{i:02}.jpg" for i in range(cut.KEEP + 1)]
    for p in many:
        p.write_bytes(b"x")
    run(*many[:-1])
    run(many[0])  # shown again: now the second is the oldest
    run(many[-1])
    masks = [f for f in files(CACHE) if f.endswith(".png")]
    check(cut.KEEP == 40 and set(index()) == {str(p) for p in many if p != many[1]} and len(masks) == 40,
          "of 41 pictures the 40 shown last stay", (len(index()), len(masks)))

    gone = Path(index()[str(many[5])]["mask"])
    many[5].unlink()
    (CACHE / "0123.png.part.png").write_bytes(b"x")
    (CACHE / "x.tmp").write_bytes(b"x")
    (CACHE / "tmp-dead").mkdir()
    (CACHE / "tmp-dead/in.png").write_bytes(b"x")
    check(run(many[0], many[5]) == 0 and str(many[5]) not in index() and not gone.exists() and len(files(CACHE)) == 39 + 2,
          "a picture that's gone takes its mask along, and what a killed run left goes", len(files(CACHE)))

    for text in ("{", "[]", '{"walls": {"/x": 3}}'):
        (CACHE / "index.json").write_text(text)
        check(run(many[0]) == 0 and list(index()) == [str(many[0])], f"a spoilt index ({text}) is begun again")

    # (no OpenCV, or one that can't load the model)
    def no_net():
        raise ImportError("no cv2")

    cut.load_net = no_net
    try:
        run(many[0], many[1])
        raised = False
    except ImportError:
        raised = True
    check(raised and runs == [] and str(many[1]) not in index(), "the model can't be run: it fails, and no picture is blamed for it")
    cut.load_net = real_net

    (CACHE / "tmp-dead").mkdir()
    check(cut.main(["--remove-model"]) == 0 and files(MODELS) == [] and files(CACHE) == [".lock"], "removing it takes the masks too",
          (files(MODELS), files(CACHE)))
    check(cut.main(["--remove-model"]) == 0, "twice is fine")
    check(len(asked()) == len(bad) + 3, "curl ran for --get-model only", len(asked()))

    # 5. the wrapper, in a copy beside a script that says what it was given
    (root / "scripts").mkdir()
    shutil.copy(SCRIPTS / "subject-cut-venv.sh", root / "scripts")
    (root / "scripts/subject-cut.py").write_text("import json, os, sys\nprint(json.dumps([os.environ.get('VENV_ON'), sys.argv[1:]]))\nsys.exit(4)\n")
    (home / "venv dir/bin").mkdir(parents=True)
    (home / "venv dir/bin/activate").write_text("export VENV_ON=yes\n")
    r = subprocess.run([str(root / "scripts/subject-cut-venv.sh"), str(odd), "b"], capture_output=True, text=True,
                       env={**env, "ILLOGICAL_IMPULSE_VIRTUAL_ENV": "~/venv\\ dir"})
    check(r.returncode == 4 and json.loads(r.stdout or "0") == ["yes", [str(odd), "b"]], "the wrapper: environment, arguments and exit status", r)
    check(os.access(SCRIPTS / "subject-cut-venv.sh", os.X_OK), "it can be started")
finally:
    shutil.rmtree(root, ignore_errors=True)

print("FAILED: " + "; ".join(failures) if failures else "all passed")
sys.exit(1 if failures else 0)
