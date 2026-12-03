#!/usr/bin/env python3
"""caelestia4: installs an ACP agent for the sidebar's agent backend, from a lock file this repo pins.

Usage: acp-install.py claude [--dry-run]
       acp-install.py remove claude [--dry-run]

claude: the Claude adapter (@agentclientprotocol/claude-agent-acp 0.114.0). agents/acp/claude/package.json and
package-lock.json (beside scripts/, every package with its npm integrity hash) are copied to
~/.local/share/caelestia4/acp/claude/, and `npm ci --ignore-scripts --no-audit --no-fund` runs there: npm installs
exactly the locked versions, checks each hash, and runs no package's install script. Then it checks that
node_modules/.bin/claude-agent-acp is there (it does not run it). About 474 MB, nearly all of it the Claude CLI the
adapter bundles (414 MB). Signing in is done in a terminal with `claude`, not here.
remove claude: deletes that folder, and nothing else.

You run this, in a terminal; the shell never does. Not as root. Needs npm (and node to run the agent).
Exit codes: 0 done, 1 failed (a line on stderr says why), 2 wrong usage.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

II = Path(__file__).resolve().parents[2]
AGENTS = {
    "claude": {
        "source": II / "agents/acp/claude",
        "package": "@agentclientprotocol/claude-agent-acp",
        "version": "0.114.0",
        "bin": "claude-agent-acp",
        "size": "about 474 MB (the bundled Claude CLI is 414 MB of it)",
    },
}
FILES = ("package.json", "package-lock.json")
# --ignore-scripts: no package's install script runs (the adapter works without them, and a script would run code
# from the registry with your rights before you ever start the agent)
NPM_ARGS = ["ci", "--ignore-scripts", "--no-audit", "--no-fund"]
REGISTRY = "https://registry.npmjs.org/"


def fail(msg):
    print(f"acp-install.py: {msg}", file=sys.stderr)
    sys.exit(1)


def usage(msg=""):
    if msg:
        print(f"acp-install.py: {msg}", file=sys.stderr)
    print("usage: acp-install.py claude [--dry-run]\n       acp-install.py remove claude [--dry-run]", file=sys.stderr)
    sys.exit(2)


def home():
    h = os.environ.get("HOME", "")
    if not h or not os.path.isabs(h):
        fail("HOME is not set to an absolute path")
    return Path(h)


def target(name):
    # Always under HOME (not XDG_DATA_HOME): the sidebar's default command names this path
    return home() / ".local/share/caelestia4/acp" / name


def lock_problems(agent):
    """What is wrong with the committed lock file, as lines; empty when it pins what it should."""
    found = []
    try:
        pkg = json.loads((agent["source"] / "package.json").read_text(encoding="utf-8"))
        lock = json.loads((agent["source"] / "package-lock.json").read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        return [f"cannot read the pinned files in {agent['source']}: {e}"]
    want = {agent["package"]: agent["version"]}
    if pkg.get("dependencies") != want or pkg.get("private") is not True:
        found.append(f"package.json must depend on {agent['package']} {agent['version']} only")
    packages = lock.get("packages") if isinstance(lock, dict) else None
    if lock.get("lockfileVersion") != 3 or not isinstance(packages, dict):
        return found + ["package-lock.json is not a lockfileVersion 3 lock"]
    if (packages.get("") or {}).get("dependencies") != want:
        found.append("package-lock.json was not made from this package.json")
    top = packages.get("node_modules/" + agent["package"]) or {}
    if top.get("version") != agent["version"]:
        found.append(f"package-lock.json holds {agent['package']} {top.get('version')}, not {agent['version']}")
    for path, entry in packages.items():
        if not path:
            continue
        if entry.get("link"):
            found.append(f"{path}: a linked package")
        elif not str(entry.get("integrity", "")).startswith("sha512-"):
            found.append(f"{path}: no sha512 integrity")
        elif not str(entry.get("resolved", "")).startswith(REGISTRY):
            found.append(f"{path}: not from {REGISTRY}")
    return found


def install(name, dry_run):
    agent = AGENTS[name]
    problems = lock_problems(agent)
    if problems:
        fail("the pinned lock file is not right:\n  " + "\n  ".join(problems[:20]))
    dest = target(name)
    npm = shutil.which("npm")
    print(f"Installs {agent['package']} {agent['version']} into {dest}")
    print(f"Size on disk: {agent['size']}.")
    print(f"Runs: {npm or 'npm'} {' '.join(NPM_ARGS)} (exact locked versions, hashes checked, no install scripts)")
    if dry_run:
        print("Dry run: nothing written, npm not run.")
        return 0
    if npm is None:
        fail("npm is not installed (on Arch: pacman -S npm)")
    if dest.is_symlink() or (dest.exists() and not dest.is_dir()):
        fail(f"{dest} is not a folder; move it away first")
    dest.mkdir(parents=True, exist_ok=True)
    dest.chmod(0o700)
    for f in FILES:
        # Written next to the old one, then renamed over it: a failed copy leaves no half file
        fd, tmp = tempfile.mkstemp(dir=dest, prefix=f".{f}.")
        with os.fdopen(fd, "wb") as out:
            out.write((agent["source"] / f).read_bytes())
        os.chmod(tmp, 0o644)
        os.replace(tmp, dest / f)
    env = dict(os.environ, npm_config_ignore_scripts="true", npm_config_audit="false", npm_config_fund="false")
    p = subprocess.run([npm, *NPM_ARGS], cwd=dest, env=env, stdin=subprocess.DEVNULL)
    if p.returncode != 0:
        fail(f"npm ci failed (exit {p.returncode}); nothing else was changed. Run it again, or remove with: "
             f"acp-install.py remove {name}")
    binary = dest / "node_modules/.bin" / agent["bin"]
    if not binary.exists():
        fail(f"npm finished, but {binary} is not there")
    installed = dest / "node_modules" / agent["package"] / "package.json"
    try:
        version = json.loads(installed.read_text(encoding="utf-8")).get("version")
    except (OSError, ValueError):
        version = None
    if version != agent["version"]:
        fail(f"npm installed {agent['package']} {version}, not {agent['version']}")
    print(f"Installed {agent['package']} {version}. The sidebar runs {binary}")
    print("Sign in once in a terminal: run claude, type /login. Then pick the agent in the sidebar: /backend acp")
    return 0


def remove(name, dry_run):
    dest = target(name)
    base = home() / ".local/share/caelestia4/acp"
    if dest.parent != base or dest.name != name:
        fail("refusing a path outside the agents folder")
    if not dest.exists() and not dest.is_symlink():
        print(f"Nothing to remove: {dest} is not there.")
        return 0
    print(f"Removes {dest}")
    if dry_run:
        print("Dry run: nothing removed.")
        return 0
    if dest.is_symlink() or not dest.is_dir():
        dest.unlink()                   # only the link or file itself, never what a link points to
    else:
        shutil.rmtree(dest)
    print("Removed.")
    return 0


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    dry_run = "--dry-run" in argv
    words = [a for a in argv if a != "--dry-run"]
    if any(a.startswith("-") for a in words):
        usage("unknown option")
    if os.geteuid() == 0:
        fail("run this as your own user, not as root")
    if len(words) == 1 and words[0] in AGENTS:
        return install(words[0], dry_run)
    if len(words) == 2 and words[0] == "remove" and words[1] in AGENTS:
        return remove(words[1], dry_run)
    usage("known agents: " + ", ".join(AGENTS))


if __name__ == "__main__":
    sys.exit(main())
