#!/usr/bin/env python3
"""caelestia4: runs the shared redaction vectors (vectors.json, next to this file) through both redactions.

  python3 -I tools/tests/nexus-redaction/vectors.py      (run.sh in this folder calls it)

Runner "sed": the redact() function of scripts/caelestia4/nexus-diagnostics.sh, cut out of the script and run by
bash with the C locale. Runner "py": scripts/caelestia4/redact.py run as a command under `python3 -I` (with
--replace when a vector has a replace list), and once more loaded by path and called as a function, as
crash-report.py does. Each vector names the runners it holds for; a vector for both pins that they agree. Every run
gets a made-up HOME and a minimal environment (env -i style), so nothing of the real home is read.
"""
import importlib.util
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
S4 = REPO / "dots/.config/quickshell/ii/scripts/caelestia4"
MARK = "QZXmark"

fails = 0


def ok(msg):
    print(f"ok: {msg}")


def bad(msg):
    global fails
    fails += 1
    print(f"FAIL: {msg}")


def sed_function():
    text = (S4 / "nexus-diagnostics.sh").read_text()
    m = re.search(r"^redact\(\) \{\n.*?^\}\n", text, re.S | re.M)
    if not m:
        raise SystemExit("FAIL: no redact() function in nexus-diagnostics.sh")
    return m.group(0)


def main():
    data = json.loads((HERE / "vectors.json").read_text())
    vectors = data["vectors"]
    func = sed_function()
    with tempfile.TemporaryDirectory() as tmp:
        home = str(Path(tmp) / "home" / "vecuser")
        env = {"HOME": home, "LC_ALL": "C", "PATH": "/usr/bin:/bin"}
        spec = importlib.util.spec_from_file_location("c4redact", S4 / "redact.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        def fill(text):
            return text.replace("{}", "").replace("{HOME}", home)

        both = 0
        for v in vectors:
            name, runners = v["name"], v["runners"]
            src, want = fill(v["in"]), fill(v["out"])
            if MARK in want:
                bad(f"{name}: its expected output holds the planted marker")
            if "sed" in runners:
                if "replace" in v:
                    bad(f"{name}: the sed has no replace list")
                got = subprocess.run(["bash", "-c", 'eval "$1"; redact', "_", func], input=src.encode(),
                                     capture_output=True, env=env, check=False).stdout.decode()
                if got == want:
                    ok(f"sed: {name}")
                else:
                    bad(f"sed: {name}: {got!r} != {want!r}")
            if "py" in runners:
                argv = [sys.executable, "-I", str(S4 / "redact.py")]
                stdin = src
                if "replace" in v:
                    argv.append("--replace")
                    stdin = json.dumps({"text": src, "replace": v["replace"]})
                res = subprocess.run(argv, input=stdin.encode(), capture_output=True, env=env, check=False)
                got = res.stdout.decode()
                if res.returncode == 0 and got == want:
                    ok(f"py: {name}")
                else:
                    bad(f"py: {name}: exit {res.returncode}, {got!r} != {want!r}")
                fn = mod.redact(src, v.get("replace"), home=home)
                if fn != want:
                    bad(f"py function: {name}: {fn!r} != {want!r}")
            both += runners == ["sed", "py"]
        if both >= 20:
            ok(f"{both} vectors shared by both runners")
        else:
            bad(f"only {both} vectors are shared by both runners")
        # Bad usage of the command
        for argv, stdin in ((["--nope"], ""), (["--replace"], "not json"), (["--replace"], '{"text": 1}')):
            res = subprocess.run([sys.executable, "-I", str(S4 / "redact.py"), *argv], input=stdin.encode(),
                                 capture_output=True, env=env, check=False)
            if res.returncode == 2 and not res.stdout:
                ok(f"redact.py {' '.join(argv)} with {stdin!r}: exit 2")
            else:
                bad(f"redact.py {' '.join(argv)} with {stdin!r}: exit {res.returncode}")
    print(f"redaction vectors: {len(vectors)} vectors, " + ("OK" if not fails else f"{fails} FAILED"))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
