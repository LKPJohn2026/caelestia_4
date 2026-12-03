#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/acp-install.py and the pin it installs from
(agents/acp/claude/package.json and package-lock.json).

  python3 -I tools/tests/acp-install/run.py

Never runs the real npm and never touches the real home: each run has a fake HOME in a temporary directory, an
environment made from scratch, and a stub npm first on PATH that records its argv. Checked: the lock pins
@agentclientprotocol/claude-agent-acp 0.114.0 (and the sdk 2.12.0, claude-agent-sdk 0.3.333 the live test used),
is lockfileVersion 3, every package has a sha512 integrity and comes from the npm registry; the script's own lock
check finds a changed version, a missing hash, another registry and a linked package; npm runs with
--ignore-scripts (and the env switch), so no package's install script runs, which matters for the ones marked
hasInstallScript; a dry run prints the size and the command and writes nothing; an install copies the two files byte
for byte into ~/.local/share/caelestia4/acp/claude (0700), runs exactly `npm ci --ignore-scripts --no-audit
--no-fund` there, and checks the bin and the installed version; npm failing, no bin, a wrong version or no npm are
failures; remove deletes that folder only (a symlink there is unlinked, never followed); usage errors; root refused.
"""
import contextlib
import importlib.util
import io
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[3]
II = REPO / "dots/.config/quickshell/ii"
SCRIPT = II / "scripts/caelestia4/acp-install.py"
PIN = II / "agents/acp/claude"
PACKAGE = "@agentclientprotocol/claude-agent-acp"
failures = []


def check(ok, what, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what + (f": {str(detail)[:600]}" if detail else ""))


# A stub npm: records argv, cwd and the ignore-scripts switch, then lays out what `npm ci` would. STUB_NPM_MODE picks
# a failure.
STUB_NPM = r'''#!/usr/bin/env python3
import json, os, sys
mode = os.environ.get("STUB_NPM_MODE", "ok")
with open(os.environ["STUB_NPM_LOG"], "a") as f:
    f.write(json.dumps({"argv": sys.argv[1:], "cwd": os.getcwd(),
                        "ignore": os.environ.get("npm_config_ignore_scripts")}) + "\n")
if mode == "fail":
    sys.exit(1)
lock = json.load(open("package-lock.json"))
pkg = "node_modules/@agentclientprotocol/claude-agent-acp"
os.makedirs(pkg, exist_ok=True)
version = lock["packages"][pkg]["version"] if mode != "wrong-version" else "0.0.1"
json.dump({"name": "@agentclientprotocol/claude-agent-acp", "version": version}, open(pkg + "/package.json", "w"))
if mode != "no-bin":
    os.makedirs("node_modules/.bin", exist_ok=True)
    if not os.path.lexists("node_modules/.bin/claude-agent-acp"):
        os.symlink("../@agentclientprotocol/claude-agent-acp/package.json", "node_modules/.bin/claude-agent-acp")
'''


def load():
    spec = importlib.util.spec_from_file_location("c4_acp_install", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def lock_checks():
    print("the pinned lock file")
    pkg = json.loads((PIN / "package.json").read_text())
    lock = json.loads((PIN / "package-lock.json").read_text())
    packages = lock["packages"]
    check(pkg == {"private": True, "dependencies": {PACKAGE: "0.114.0"}}, "package.json pins 0.114.0 and nothing else",
          pkg)
    check(lock["lockfileVersion"] == 3 and packages[""]["dependencies"] == {PACKAGE: "0.114.0"},
          "lockfileVersion 3, made from that package.json")
    check(packages["node_modules/" + PACKAGE]["version"] == "0.114.0", "the lock holds the adapter 0.114.0")
    check(packages.get("node_modules/@agentclientprotocol/sdk", {}).get("version") == "2.12.0"
          and packages.get("node_modules/@anthropic-ai/claude-agent-sdk", {}).get("version") == "0.3.333",
          "and the sdk 2.12.0 and claude-agent-sdk 0.3.333 the live test ran")
    entries = {k: v for k, v in packages.items() if k}
    missing = [k for k, v in entries.items() if not str(v.get("integrity", "")).startswith("sha512-")]
    check(len(entries) > 50 and not missing, "every package has a sha512 integrity", missing[:5])
    other = [k for k, v in entries.items() if not str(v.get("resolved", "")).startswith("https://registry.npmjs.org/")]
    check(not other, "every package comes from registry.npmjs.org", other[:5])
    scripts = [k for k, v in entries.items() if v.get("hasInstallScript")]
    print(f"  note: {len(scripts)} package(s) marked hasInstallScript; none runs (--ignore-scripts)")

    mod = load()
    check(mod.lock_problems(mod.AGENTS["claude"]) == [], "the script's own check passes on the committed lock")
    with tempfile.TemporaryDirectory(prefix="acp-lock-") as tmp:
        def problems(change):
            d = Path(tmp) / "pin"
            shutil.rmtree(d, ignore_errors=True)
            shutil.copytree(PIN, d)
            data = json.loads((d / "package-lock.json").read_text())
            change(data["packages"])
            (d / "package-lock.json").write_text(json.dumps(data))
            return mod.lock_problems({**mod.AGENTS["claude"], "source": d})

        any_dep = next(k for k in entries if k != "node_modules/" + PACKAGE)
        for change, needle, what in (
                (lambda p: p["node_modules/" + PACKAGE].update(version="0.115.0"), "0.115.0", "another version"),
                (lambda p: p[any_dep].pop("integrity"), "integrity", "a missing hash"),
                (lambda p: p[any_dep].update(resolved="https://evil.example/x.tgz"), "not from", "another registry"),
                (lambda p: p.update({"node_modules/x": {"link": True, "resolved": "../x"}}), "linked", "a link")):
            found = problems(change)
            check(any(needle in f for f in found), f"the script's check finds {what}", found)


class Home:
    def __init__(self, root, name):
        self.root = root / name
        self.home = self.root / "home"
        self.bin = self.root / "bin"
        self.home.mkdir(parents=True)
        self.bin.mkdir()
        npm = self.bin / "npm"
        npm.write_text(STUB_NPM)
        npm.chmod(0o755)
        self.log = self.root / "npm.log"
        self.dest = self.home / ".local/share/caelestia4/acp/claude"
        self.env = {"HOME": str(self.home), "PATH": f"{self.bin}:/usr/bin:/bin", "LC_ALL": "C.UTF-8",
                    "STUB_NPM_LOG": str(self.log)}

    def run(self, *args, **extra):
        p = subprocess.run([sys.executable, "-I", str(SCRIPT), *args], env={**self.env, **extra}, text=True,
                           capture_output=True, timeout=60, stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout, p.stderr

    def calls(self):
        if not self.log.exists():
            return []
        return [json.loads(x) for x in self.log.read_text().splitlines()]


def files_under(path):
    return sorted(str(p.relative_to(path)) for p in path.rglob("*")) if path.exists() else []


def install_checks(root):
    print("dry run")
    h = Home(root, "dry")
    rc, out, err = h.run("claude", "--dry-run")
    check(rc == 0 and "474 MB" in out and "ci --ignore-scripts --no-audit --no-fund" in out and "0.114.0" in out,
          "prints the version, the size and the npm command", out + err)
    check(files_under(h.home) == [] and h.calls() == [], "writes nothing and runs no npm", files_under(h.home))

    print("install with a stub npm")
    h = Home(root, "install")
    rc, out, err = h.run("claude")
    calls = h.calls()
    check(rc == 0 and "474 MB" in out, "exit 0, the size printed before it starts", out + err)
    check(len(calls) == 1 and calls[0]["argv"] == ["ci", "--ignore-scripts", "--no-audit", "--no-fund"],
          "npm runs exactly: ci --ignore-scripts --no-audit --no-fund", calls)
    check(calls and calls[0]["cwd"] == str(h.dest) and calls[0]["ignore"] == "true",
          "in the agent's folder, with npm_config_ignore_scripts=true as well", calls)
    check(all((h.dest / f).read_bytes() == (PIN / f).read_bytes() for f in ("package.json", "package-lock.json")),
          "the two pinned files are copied byte for byte")
    check(stat.S_IMODE(h.dest.stat().st_mode) == 0o700, "the folder is 0700")
    check(not [p for p in h.dest.iterdir() if p.name.startswith(".")], "no temporary file left")
    rc, out, err = h.run("claude")
    check(rc == 0 and len(h.calls()) == 2, "running it again works (npm ci starts over)", err)

    for mode, needle, what in (("fail", "npm ci failed", "npm failing"), ("no-bin", "is not there", "no bin after npm"),
                               ("wrong-version", "not 0.114.0", "a wrong version installed")):
        h = Home(root, "bad-" + mode)
        rc, out, err = h.run("claude", STUB_NPM_MODE=mode)
        check(rc == 1 and needle in err, f"{what}: exit 1 with a reason", err)
    h = Home(root, "no-npm")
    (h.bin / "npm").unlink()
    rc, out, err = h.run("claude", PATH=str(h.bin))
    check(rc == 1 and "npm is not installed" in err and files_under(h.home) == [], "no npm: exit 1, nothing written",
          err)
    h = Home(root, "blocked")
    h.dest.parent.mkdir(parents=True)
    h.dest.write_text("x")
    rc, out, err = h.run("claude")
    check(rc == 1 and "not a folder" in err and h.calls() == [], "a file in the way: refused before npm", err)

    print("remove")
    h = Home(root, "remove")
    h.run("claude")
    other = h.dest.parent / "other"
    other.mkdir()
    keep = h.home / ".local/share/caelestia4/keep.txt"
    keep.write_text("keep")
    rc, out, err = h.run("remove", "claude", "--dry-run")
    check(rc == 0 and h.dest.is_dir(), "remove --dry-run removes nothing", out + err)
    rc, out, err = h.run("remove", "claude")
    check(rc == 0 and not h.dest.exists() and other.is_dir() and keep.exists(), "remove deletes that folder only",
          out + err)
    rc, out, err = h.run("remove", "claude")
    check(rc == 0 and "Nothing to remove" in out, "remove when it is not there: exit 0", out + err)
    outside = h.root / "outside"
    outside.mkdir()
    (outside / "precious").write_text("x")
    h.dest.symlink_to(outside)
    rc, out, err = h.run("remove", "claude")
    check(rc == 0 and not h.dest.is_symlink() and (outside / "precious").exists(),
          "a symlink in its place is unlinked, what it points to is kept", out + err)
    h.dest.symlink_to(outside)
    before = len(h.calls())
    rc, out, err = h.run("claude")
    check(rc == 1 and len(h.calls()) == before and not (outside / "package.json").exists(),
          "install refuses a symlink in its place", err)

    print("usage")
    h = Home(root, "usage")
    for args, what in (((), "no arguments"), (("opencode",), "an unknown agent"), (("claude", "--yes"), "an unknown "
                       "option"), (("remove",), "remove with no agent"), (("remove", "all"), "remove all")):
        rc, out, err = h.run(*args)
        check(rc == 2 and "usage" in err, f"exit 2 for {what}", err)
    rc, out, err = h.run("claude", HOME="relative")
    check(rc == 1 and "HOME" in err, "a HOME that is no absolute path: refused", err)
    mod = load()
    real = os.geteuid
    os.geteuid = lambda: 0          # the script reads the os module's function: pretend to be root, then put it back
    said = io.StringIO()
    try:
        with contextlib.redirect_stderr(said):
            mod.main(["claude", "--dry-run"])
        code = 0
    except SystemExit as e:
        code = e.code
    finally:
        os.geteuid = real
    check(code == 1 and "not as root" in said.getvalue(), "refused as root", code)


def main():
    lock_checks()
    with tempfile.TemporaryDirectory(prefix="acp-install-") as tmp:
        install_checks(Path(tmp))
    if failures:
        print(f"\n{len(failures)} failed:")
        for f in failures:
            print(f"  - {f}")
        sys.exit(1)
    print("acp-install tests: OK")


if __name__ == "__main__":
    main()
