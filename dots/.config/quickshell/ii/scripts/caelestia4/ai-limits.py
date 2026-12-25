#!/usr/bin/env python3
"""caelestia4: how much of your Claude or Codex plan's limits is used, for the bar (adapters/AiLimits.qml). Asks the
command line program you installed, which uses its own sign-in and contacts Anthropic or OpenAI itself.

Usage: python3 -I ai-limits.py claude|codex [--timeout SECONDS=20]
Prints one JSON line and exits 0:
  {"service", "ok", "error", "windows": [{"key", "minutes", "label", "percent", "resetsAt"}]}
error: "" or notInstalled, notSignedIn, timeout, unsupported (it reported no limits), failed. minutes is the window's
length, null when the program didn't say; label the model or product a window is for, "" for the plan's own;
resetsAt is in epoch seconds, or null.

- claude: `claude -p /usage`, which answers with a usage_report and no request to a model. Safe mode, no tools, no MCP
  servers, no session kept, in an empty folder of our own, so that none of your hooks, plugins or project files run.
- codex: `codex app-server`, asked for account/rateLimits/read. Which window comes first says nothing about its length
  (a plan with only a weekly one has it as "primary"), so a window is known by its length alone.
Both ways may change without notice (Claude Code calls its own experimental), so what isn't understood is no limit,
never a guessed number.

This never opens ~/.claude or ~/.codex, and prints nothing else of an answer: no account, plan, credits or text. A
program that takes too long is ended with all it started; so it is when this script is stopped or killed.
"""
import argparse
import datetime
import json
import math
import os
import selectors
import shutil
import signal
import subprocess
import sys
import time
import unicodedata

LINE_MAX = 1 << 20
WINDOWS_MAX = 8
LABEL_MAX = 40
DAY = 86400


class Asked(Exception):
    """The end of a question that got no limits: its error"""


def end_group(group, reap=lambda: None):
    """Ends every process of a group: asks first, then makes it"""
    for sig, wait in ((signal.SIGTERM, 1), (signal.SIGKILL, 1)):
        try:
            os.killpg(group, sig)
        except (ProcessLookupError, PermissionError):
            break
        stop = time.monotonic() + wait
        while time.monotonic() < stop:
            reap()
            try:
                os.killpg(group, 0)
            except (ProcessLookupError, PermissionError):
                return
            time.sleep(0.02)
    reap()


def leash():
    """A shell that quits kills this script outright, so nothing here could end the program then. A second process of ours
    waits for that: it gets the program's group over a pipe, and once this script is gone, however it went, the pipe
    closes and it ends what is left of the group. Returns the pipe's end to write to"""
    ours, held = os.pipe()  # (the program inherits neither)
    if os.fork():
        os.close(ours)
        return held
    try:
        os.setsid()
        os.close(held)
        # (whoever reads our answer waits until nobody holds that end any more)
        null = os.open(os.devnull, os.O_RDWR)
        for fd in (0, 1, 2):
            os.dup2(null, fd)
        group = os.read(ours, 32)
        if group:
            os.read(ours, 1)
            end_group(int(group))
    finally:
        os._exit(0)


class Program:
    """A program's answers, line by line, until the deadline. It gets a process group of its own, ended with it"""

    def __init__(self, argv, deadline, cwd=None):
        self.deadline = deadline
        self.buffer = b""
        self.skipping = False
        try:
            held = leash()
            self.proc = subprocess.Popen(argv, cwd=cwd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                         stderr=subprocess.DEVNULL, start_new_session=True)
            os.write(held, str(self.proc.pid).encode())
        except OSError:
            raise Asked("failed") from None
        self.selector = selectors.DefaultSelector()
        self.selector.register(self.proc.stdout, selectors.EVENT_READ)

    def send(self, message):
        try:
            self.proc.stdin.write(json.dumps(message).encode() + b"\n")
            self.proc.stdin.flush()
        except OSError:
            pass  # (gone already: its output ends too)

    def objects(self):
        """Every JSON object it prints on a line of its own. A line over LINE_MAX is skipped, whatever it is"""
        while True:
            line, found, rest = self.buffer.partition(b"\n")
            if found:
                self.buffer = rest
                skipped, self.skipping = self.skipping, False
                if skipped or len(line) > LINE_MAX:
                    continue
                try:
                    value = json.loads(line)
                except (ValueError, RecursionError):
                    continue
                if isinstance(value, dict):
                    yield value
                continue
            if len(self.buffer) > LINE_MAX:
                self.buffer, self.skipping = b"", True
            left = self.deadline - time.monotonic()
            if left <= 0 or not self.selector.select(left):
                raise Asked("timeout")
            chunk = os.read(self.proc.stdout.fileno(), 1 << 16)
            if not chunk:
                return
            self.buffer += chunk

    def end(self):
        """Lets it end by itself for a moment, now that nothing more is asked, then ends the whole group"""
        try:
            self.proc.stdin.close()
        except OSError:
            pass
        try:
            self.proc.wait(max(0, min(2, self.deadline - time.monotonic())))
        except subprocess.TimeoutExpired:
            pass
        self.kill()

    def kill(self):
        end_group(self.proc.pid, self.proc.poll)


running = []


def start(argv, deadline, cwd=None):
    program = Program(argv, deadline, cwd)
    running.append(program)
    return program


def number(value):
    try:
        ok = isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)
    except OverflowError:  # (a whole number of hundreds of digits)
        ok = False
    return value if ok else None


def text(value):
    if not isinstance(value, str):
        return ""
    # (no control or direction characters)
    return "".join(c for c in value if unicodedata.category(c)[0] != "C").strip()[:LABEL_MAX]


def window(key, minutes, label, percent, resets_at):
    percent = number(percent)
    if percent is None:
        return None
    minutes = number(minutes)
    reset = number(resets_at)
    now = time.time()
    if reset is not None and not now - DAY <= reset <= now + 40 * DAY:
        reset = None
    return {"key": key, "minutes": int(minutes) if minutes and 1 <= minutes <= 366 * 1440 else None, "label": text(label),
            "percent": max(0, min(100, round(percent))), "resetsAt": None if reset is None else int(reset)}


def epoch(value):
    try:
        when = datetime.datetime.fromisoformat(value)
        return when.timestamp() if when.tzinfo else None
    except (TypeError, ValueError, OverflowError):
        return None


CLAUDE_MINUTES = {"session": 300, "weekly_all": 10080, "weekly_scoped": 10080}


def claude(path, deadline):
    state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    folder = os.path.join(state, "quickshell/user/ai/limits")
    try:
        os.makedirs(folder, mode=0o700, exist_ok=True)
    except OSError:
        raise Asked("failed") from None
    program = start([path, "-p", "--safe-mode", "--strict-mcp-config", "--tools", "", "--no-session-persistence",
                     "--output-format", "stream-json", "--verbose", "/usage"], deadline, folder)
    program.proc.stdin.close()
    report = None
    for message in program.objects():
        if message.get("error") == "authentication_failed":
            raise Asked("notSignedIn")
        if isinstance(message.get("usage_report"), dict):
            report = message["usage_report"]
            break
    else:
        # It said nothing we know: an old version, or one that went wrong
        try:
            code = program.proc.wait(max(0, deadline - time.monotonic()))
        except subprocess.TimeoutExpired:
            raise Asked("timeout") from None
        raise Asked("failed" if code else "unsupported")
    limits = report.get("rate_limits")
    rows = limits.get("limits") if isinstance(limits, dict) else None
    out = []
    for i, row in enumerate(rows if isinstance(rows, list) else []):
        if not isinstance(row, dict):
            continue
        kind = row.get("kind") if isinstance(row.get("kind"), str) else ""
        scope = row.get("scope") if isinstance(row.get("scope"), dict) else {}
        names = [s.get("display_name") for s in (scope.get("model"), scope.get("surface")) if isinstance(s, dict)]
        label = next((n for n in names if text(n)), "")
        known = kind in ("session", "weekly_all")
        out.append(window(text(kind) if known else f"{text(kind)}:{i}", CLAUDE_MINUTES.get(kind), label,
                          row.get("percent"), epoch(row.get("resets_at"))))
    return out


def codex(path, deadline):
    program = start([path, "app-server"], deadline)
    program.send({"id": 1, "method": "initialize", "params": {
        "clientInfo": {"name": "caelestia4", "title": "caelestia_4", "version": "1"}}})
    result = None
    # (notifications come in between: only the answers to our two questions count)
    for message in program.objects():
        if message.get("id") not in (1, 2) or "method" in message:
            continue
        error = message.get("error")
        if isinstance(error, dict):
            said = str(error.get("message", "")).lower()
            if "authentic" in said or "sign in" in said or "log in" in said or "logged in" in said:
                raise Asked("notSignedIn")
            if error.get("code") == -32601 or "unknown variant" in said or "method not found" in said:
                raise Asked("unsupported")
            raise Asked("failed")
        if message["id"] == 1:
            program.send({"method": "initialized"})
            program.send({"id": 2, "method": "account/rateLimits/read"})
            continue
        result = message.get("result")
        break
    if not isinstance(result, dict):
        raise Asked("failed")
    by_id = result.get("rateLimitsByLimitId")
    snapshots = by_id if isinstance(by_id, dict) and by_id else {"codex": result.get("rateLimits")}
    out = []
    for name, snapshot in snapshots.items():
        if not isinstance(snapshot, dict):
            continue
        label = "" if name == "codex" else text(snapshot.get("limitName")) or name
        for place in ("primary", "secondary"):
            w = snapshot.get(place)
            if isinstance(w, dict):
                out.append(window(f"{text(name)}:{place}", w.get("windowDurationMins"), label, w.get("usedPercent"),
                                  w.get("resetsAt")))
    return out


def ask(service, timeout):
    path = shutil.which(service) or shutil.which(service, path=os.path.expanduser("~/.local/bin"))
    if path is None:
        raise Asked("notInstalled")
    windows = [w for w in {"claude": claude, "codex": codex}[service](path, time.monotonic() + timeout) if w is not None]
    if not windows:
        raise Asked("unsupported")
    return windows[:WINDOWS_MAX]


def main():
    ap = argparse.ArgumentParser(description="How much of your Claude or Codex limits is used, as one JSON line.")
    ap.add_argument("service", choices=["claude", "codex"])
    ap.add_argument("--timeout", type=float, default=20)
    args = ap.parse_args()

    def stop(*_):
        for program in running:
            program.kill()
        os._exit(143)
    signal.signal(signal.SIGTERM, stop)

    windows, error = [], ""
    try:
        windows = ask(args.service, args.timeout)
    except Exception as e:  # (anything else than Asked: an answer of a shape nobody thought of)
        error = str(e) if isinstance(e, Asked) else "failed"
        for program in running:
            program.kill()
    line = json.dumps({"service": args.service, "ok": not error, "error": error, "windows": windows})
    print(line, flush=True)  # (before the program is given time to end: the answer is there)
    for program in running:
        program.end()


if __name__ == "__main__":
    sys.exit(main())
