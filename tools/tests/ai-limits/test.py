#!/usr/bin/env python3
"""caelestia4: see run.sh. Prints "ok: ..." lines; exits 1 on the first failure."""
import datetime
import json
import os
import signal
import subprocess
import sys
import tempfile
import time

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../..")
SCRIPT = os.path.realpath(os.path.join(ROOT, "dots/.config/quickshell/ii/scripts/caelestia4/ai-limits.py"))

# Either program: notes how it was started, then does what the file `play` says: the lines to print (for codex, by the
# method that asks for them), whether to hang with a child of its own, and its exit code
STUB = '''#!%s -I
import json, os, subprocess, sys, time
here = os.path.dirname(os.path.realpath(sys.argv[0]))
play = json.load(open(here + "/play"))
note = open(here + "/note", "a")
print(json.dumps({"argv": sys.argv[1:], "cwd": os.getcwd()}), file=note, flush=True)
def hang():
    subprocess.Popen([sys.executable, "-I", "-c", "import time; time.sleep(600)", here])
    print("hanging", file=note, flush=True)
    time.sleep(600)
def out(lines):
    for line in lines:
        print(line if isinstance(line, str) else json.dumps(line), flush=True)
if os.path.basename(sys.argv[0]) == "claude":
    print(json.dumps({"stdin": sys.stdin.read()}), file=note, flush=True)
    out(play.get("lines", []))
    if play.get("hang"): hang()
else:
    for line in sys.stdin:
        asked = json.loads(line)
        print(json.dumps(asked), file=note, flush=True)
        out(play.get(asked["method"], []))
        if play.get("hang") == asked["method"]: hang()
sys.exit(play.get("exit", 0))
''' % sys.executable


def check(name, ok, seen=None):
    if not ok:
        print(f"FAIL: {name}" + ("" if seen is None else f": {seen}"))
        sys.exit(1)
    print(f"ok: {name}", flush=True)


tmp = tempfile.TemporaryDirectory()
BIN, HOME = os.path.join(tmp.name, "bin"), os.path.join(tmp.name, "home")
os.makedirs(BIN)
# Sign-ins nobody may read
for folder in (".claude", ".codex"):
    os.makedirs(os.path.join(HOME, folder))
    with open(os.path.join(HOME, folder, "secret"), "w", encoding="utf-8") as f:
        f.write("sign-in")
    os.chmod(os.path.join(HOME, folder), 0)
ENV = {"PATH": BIN, "HOME": HOME, "LANG": "C.UTF-8"}


def install(name, folder=BIN):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
        f.write(STUB)
    os.chmod(os.path.join(folder, name), 0o755)


def setup(play, folder=BIN):
    with open(os.path.join(folder, "play"), "w", encoding="utf-8") as f:
        json.dump(play, f)
    if os.path.exists(os.path.join(folder, "note")):
        os.unlink(os.path.join(folder, "note"))


def notes(folder=BIN):
    with open(os.path.join(folder, "note"), encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.startswith("{")]


raw = ""


def ask(service, play=None, *args):
    global raw
    if play is not None:
        setup(play)
    done = subprocess.run([sys.executable, "-I", SCRIPT, service, *args], env=ENV, capture_output=True, text=True, timeout=120)
    raw = done.stdout
    check.last = done
    assert done.returncode == 0 and raw.count("\n") == 1, (done.returncode, raw, done.stderr)
    answer = json.loads(raw)
    assert list(answer) == ["service", "ok", "error", "windows"] and answer["service"] == service and answer["ok"] == (answer["error"] == ""), raw
    assert answer["ok"] or not answer["windows"], raw
    return answer


def left():
    """Processes still there with our folder in their command line"""
    found = []
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                if BIN.encode() in f.read():
                    found.append(pid)
        except OSError:
            pass
    return found


now = int(time.time())
iso = lambda t: datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isoformat()
SOON, LATER = now + 7200, now + 3 * 86400

# ---- neither is installed
check("not installed", ask("claude")["error"] == "notInstalled" and ask("codex")["error"] == "notInstalled")
install("claude"), install("codex")


# ---- claude
def report(limits, **more):
    return {"lines": [{"type": "system", "subtype": "init", "cwd": "/x"},
                      {"type": "assistant", "message": {"content": [{"type": "text", "text": "me@example.org is on Plan X"}]},
                       "usage_report": {"session": {"cost": 0}, "rate_limits": limits}, **more},
                      {"type": "result", "total_cost_usd": 0, "email": "me@example.org"}]}


def row(kind, percent, reset, scope=None):
    return {"kind": kind, "group": "g", "percent": percent, "resets_at": reset, "scope": scope, "severity": "normal", "is_active": True}


a = ask("claude", report({"limits": [row("session", 38, iso(SOON)), row("weekly_all", 12.4, iso(LATER)),
                                     row("weekly_scoped", 0, iso(LATER), {"model": {"display_name": "Fable"}, "surface": None})],
                          "extra_usage": {"is_enabled": False}}))
check("claude: the plan's two windows and a model's own", a["windows"] == [
    {"key": "session", "minutes": 300, "label": "", "percent": 38, "resetsAt": SOON},
    {"key": "weekly_all", "minutes": 10080, "label": "", "percent": 12, "resetsAt": LATER},
    {"key": "weekly_scoped:2", "minutes": 10080, "label": "Fable", "percent": 0, "resetsAt": LATER}], a)
check("claude: nothing else of its answer comes out", "example.org" not in raw and "Plan" not in raw)
n = notes()
check("claude: exactly this command, in a folder of ours, with nothing to read", n == [{
    "argv": ["-p", "--safe-mode", "--strict-mcp-config", "--tools", "", "--no-session-persistence", "--output-format",
             "stream-json", "--verbose", "/usage"],
    "cwd": os.path.realpath(os.path.join(HOME, ".local/state/quickshell/user/ai/limits"))}, {"stdin": ""}], n)
check("claude: that folder is empty and private", not os.listdir(n[0]["cwd"]) and os.stat(n[0]["cwd"]).st_mode & 0o077 == 0)

a = ask("claude", report({"limits": [row("monthly_new", 50, iso(SOON)), row(None, 7, "soon"), row("session", 130, iso(now + 90 * 86400)),
                                     row("weekly_all", -5, "2026-01-01T00:00:00"), row("weekly_scoped", 5, None, {"surface": {"display_name": "Desk\n\u202etop" + "x" * 90}}),
                                     row("session", None, None), row("session", True, None), "junk", None]}))
check("claude: a kind it doesn't know has no length", a["windows"][0] == {"key": "monthly_new:0", "minutes": None, "label": "", "percent": 50, "resetsAt": SOON}, a)
check("claude: percents between 0 and 100, no reset time that can't be", [(w["percent"], w["resetsAt"]) for w in a["windows"][1:4]] == [(7, None), (100, None), (0, None)], a)
check("claude: a label is a short plain text", a["windows"][4]["label"] == ("Desktop" + "x" * 90)[:40], a)
check("claude: a row without a number is none", len(a["windows"]) == 5, a)
a = ask("claude", report({"limits": [row("session", i, None) for i in range(20)]}))
check("at most 8 windows", len(a["windows"]) == 8)
for what, play, error in (
        ("claude: no limits (an API key)", report(None), "unsupported"),
        ("claude: limits of another shape", report({"limits": {"session": 5}}), "unsupported"),
        ("claude: a version that doesn't know /usage", {"lines": [{"type": "result", "result": "Unknown command"}]}, "unsupported"),
        ("claude: signed out", {"lines": [{"type": "assistant", "error": "authentication_failed", "message": {}}], "exit": 1}, "notSignedIn"),
        ("claude: it fails", {"lines": ["Error: \x1b[31mno", "{", "[1]", "[" * 100000], "exit": 1}, "failed")):
    a = ask("claude", play)
    check(f"{what}: {error}", a["error"] == error, a)
huge = report({"limits": [row("session", 38, iso(SOON))]})
huge["lines"].insert(0, {"type": "user", "text": "y" * (2 << 20), "usage_report": {"rate_limits": {"limits": [row("session", 99, None)]}}})
a = ask("claude", huge)
check("a line of 2 MB is skipped, the next one read", [w["percent"] for w in a["windows"]] == [38], a)


# ---- codex
def answers(result=None, error=None, start=None):
    noise = [{"method": "account/updated", "params": {"email": "me@example.org"}}, {"method": "x", "id": 2, "params": {}}]
    last = {"id": 2, "error": error} if error else {"id": 2, "result": result}
    return {"initialize": noise + [start or {"id": 1, "result": {"userAgent": "me@example.org"}}], "account/rateLimits/read": noise + [last]}


def snapshot(primary, secondary=None, name=None, ident="codex"):
    w = lambda x: x and {"usedPercent": x[0], "windowDurationMins": x[1], "resetsAt": x[2]}
    return {"limitId": ident, "limitName": name, "primary": w(primary), "secondary": w(secondary), "planType": "secretplan", "credits": {"balance": "7"}}


weekly = snapshot((100, 10080, LATER))
a = ask("codex", answers({"rateLimits": weekly, "rateLimitsByLimitId": {"codex": weekly}, "accountId": "acct-1", "rateLimitUpsell": {"x": 1}}))
check("codex: a weekly window alone, whatever place it has", a["windows"] == [
    {"key": "codex:primary", "minutes": 10080, "label": "", "percent": 100, "resetsAt": LATER}], a)
check("codex: no account, plan or credits come out", not any(s in raw for s in ("example.org", "acct-1", "secretplan", "balance", "upsell")))
n = notes()
check("codex: the app-server, asked the three things in turn", n[0]["argv"] == ["app-server"] and [m["method"] for m in n[1:]] == ["initialize", "initialized", "account/rateLimits/read"]
      and n[1]["params"]["clientInfo"]["name"] == "caelestia4" and "id" not in n[2], n)
a = ask("codex", answers({"rateLimits": snapshot((3, 300, SOON), (40, 10080, LATER)), "rateLimitsByLimitId": None}))
check("codex: two windows, by their length", [(w["minutes"], w["percent"]) for w in a["windows"]] == [(300, 3), (10080, 40)], a)
a = ask("codex", answers({"rateLimits": weekly, "rateLimitsByLimitId": {"codex": weekly, "codex_mini": snapshot((5, 60, SOON), None, "Mini", "codex_mini"), "other": snapshot((6, None, None)), "junk": 7}}))
check("codex: other limits by their name", [(w["key"], w["label"], w["minutes"]) for w in a["windows"]] == [("codex:primary", "", 10080), ("codex_mini:primary", "Mini", 60), ("other:primary", "other", None)], a)
a = ask("codex", answers({"rateLimits": snapshot((int("9" * 400), 300, SOON), (40, 10080, int("9" * 400)))}))
check("codex: a number too large for any limit is none", [(w["percent"], w["resetsAt"]) for w in a["windows"]] == [(40, None)], a)
for what, play, error in (
        ("codex: signed out", answers(error={"code": -32600, "message": "codex account authentication required to read rate limits"}), "notSignedIn"),
        ("codex: an old version", answers(error={"code": -32601, "message": "Method not found"}), "unsupported"),
        ("codex: another old version", answers(error={"code": -32600, "message": "Invalid request: unknown variant `account/rateLimits/read`"}), "unsupported"),
        ("codex: an error", answers(error={"code": -32603, "message": "failed to fetch me@example.org"}), "failed"),
        ("codex: refused at the start", answers(start={"id": 1, "error": {"code": 1, "message": "no"}}), "failed"),
        ("codex: no windows", answers({"rateLimits": snapshot(None)}), "unsupported"),
        ("codex: an empty answer", answers({}), "unsupported"),
        ("codex: garbage", {"initialize": ["no", "{}", "[]"], "account/rateLimits/read": []}, "timeout")):
    a = ask("codex", play, "--timeout", "1" if error == "timeout" else "20")
    check(f"{what}: {error}", a["error"] == error and "example.org" not in raw, a)

# ---- it ends, and all it started with it
a = ask("claude", {"hang": True}, "--timeout", "0.5")
check("a program that never answers: timeout", a["error"] == "timeout", a)
check("and nothing of it stays behind", not left(), left())
a = ask("claude", {**report({"limits": [row("session", 38, None)]}), "hang": True})
check("one that answers and doesn't end: its answer, and nothing stays behind", a["windows"][0]["percent"] == 38 and not left(), (a, left()))
def stopped(service, hang, sig):
    setup({"hang": hang})
    asking = subprocess.Popen([sys.executable, "-I", SCRIPT, service], env=ENV, stdout=subprocess.PIPE)
    for _ in range(1200):
        if os.path.exists(os.path.join(BIN, "note")) and "hanging" in open(os.path.join(BIN, "note"), encoding="utf-8").read():
            break
        time.sleep(0.05)
    asking.send_signal(sig)
    return asking.communicate(timeout=60)[0]


for service, hang in (("claude", True), ("codex", "initialize")):
    said = stopped(service, hang, signal.SIGTERM)
    check(f"{service}: stopped half way (the setting turned off), nothing is said and nothing stays behind", said == b"" and not left(), (said, left()))
    said = stopped(service, hang, signal.SIGKILL)
    # (what ends the program then is on its own: wait for it, far shorter than the stand-in sleeps)
    for _ in range(1200):
        if not left():
            break
        time.sleep(0.05)
    check(f"{service}: killed half way (the shell quit), nothing stays behind either", said == b"" and not left(), (said, left()))

# ---- found where a shell's PATH doesn't look
own = os.path.join(HOME, ".local/bin")
os.unlink(os.path.join(BIN, "codex"))
install("codex", own)
setup(answers({"rateLimits": weekly}), own)
check("a program in ~/.local/bin is found too", ask("codex")["windows"][0]["percent"] == 100)
check("the sign-ins were never touched", all(os.stat(os.path.join(HOME, f)).st_mode & 0o777 == 0 for f in (".claude", ".codex")))
for folder in (".claude", ".codex"):
    os.chmod(os.path.join(HOME, folder), 0o700)
