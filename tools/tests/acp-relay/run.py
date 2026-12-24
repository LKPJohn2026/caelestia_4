#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/acp-relay.py (it runs an ACP agent for the sidebar) and of the
stub agent the CI uses in place of a real one (tools/tests/acp-stub/stub-agent.py).

  python3 -I tools/tests/acp-relay/run.py

Everything runs in a temporary directory with a fake HOME and an environment made from scratch: no real agent, no
shell, nothing outside that directory. Checked:
- the relay: usage errors (2), an agent that is not there (127) or cannot run (126); lines up to the cap pass byte
  for byte (an exact-cap line, CRLF, UTF-8, an empty line, a last line with no newline); a longer line becomes one
  _caelestia4/dropped line with its size and its top-level id and method (an "id" deeper in the line is not taken);
  a 20 MiB line from the stub is dropped while the relay's peak memory (VmHWM) stays under 64 MiB, and the session
  goes on; closing the relay's stdin, or TERM to it, ends the stub and a child of the stub that ignores TERM within
  4 s; so does TERM to the timeout the client runs it under (to its group, or to it alone), also when the stub
  itself ignores TERM: the relay's KILL comes before timeout's and the client's; a string id is decoded, and an id
  after a large member is found at the line's end; 50 MiB on the agent's stderr does not block it; an agent that ends within 10 s has its last stderr lines
  printed with the email replaced by [email], and its exit code is the relay's.
- the stub: initialize (protocol 1, loadSession, auth notice), session/new (auto mode, bypassPermissions on offer,
  model and mode options), the mode change, and each prompt of its table (pong, think, perm reject and allow with
  ids from 0, perm-always, withdraw, fetch, slow with cancel, hang-cancel, unknown with three -32601 answers, huge,
  huge-response, login, fail, refusal, bypass, a second prompt while busy); session/load replays before its result,
  from another process (STUB_STORE); a session with no prompt or an unknown id is not found; STUB_LOAD=0,
  STUB_AUTH=1, STUB_VERSION=2; STUB_LOG holds what the client sent. shell-set is checked in tools/tests/shell-mcp.
"""
import json
import os
import queue
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[3]
RELAY = REPO / "dots/.config/quickshell/ii/scripts/caelestia4/acp-relay.py"
STUB = REPO / "tools/tests/acp-stub/stub-agent.py"
FAKE_EMAIL = "stub.user@example.invalid"
failures = []


def check(ok, what, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what + (f": {str(detail)[:600]}" if detail else ""))


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    try:
        with open(f"/proc/{pid}/stat") as f:
            return f.read().rsplit(")", 1)[1].split()[0] != "Z"
    except OSError:
        return False


def wait_gone(pids, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if not any(alive(p) for p in pids):
            return True
        time.sleep(0.05)
    return not any(alive(p) for p in pids)


class Env:
    def __init__(self, root):
        self.root = root
        self.home = root / "home"
        self.home.mkdir(exist_ok=True)
        self.base = {"HOME": str(self.home), "PATH": os.environ.get("PATH", "/usr/bin:/bin"), "LC_ALL": "C.UTF-8"}

    def make(self, **extra):
        return {**self.base, **{k: str(v) for k, v in extra.items()}}


class Relayed:
    """The relay with an agent behind it, driven like the sidebar drives it: one JSON object per line."""

    def __init__(self, env, agent_argv, cap=4 * 1024 * 1024, prefix=()):
        self.p = subprocess.Popen([*prefix, sys.executable, "-I", str(RELAY), "--max-line", str(cap), "--", *agent_argv],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
        self.lines = queue.Queue()
        self.seen = []
        self.raw = bytearray()
        self.err = bytearray()
        self.next_id = 1
        threading.Thread(target=self._read, daemon=True).start()
        threading.Thread(target=self._read_err, daemon=True).start()

    def _read(self):
        for line in self.p.stdout:
            self.raw += line
            self.lines.put(line)
        self.lines.put(None)

    def _read_err(self):
        for chunk in iter(lambda: self.p.stderr.read(65536), b""):
            if len(self.err) < 1 << 20:
                self.err += chunk

    def send(self, obj):
        self.p.stdin.write((json.dumps(obj, separators=(",", ":")) + "\n").encode())
        self.p.stdin.flush()

    def request(self, method, params):
        rid = self.next_id
        self.next_id += 1
        self.send({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
        return rid

    def answer(self, rid, res):
        self.send({"jsonrpc": "2.0", "id": rid, "result": res})

    def wait(self, pred, timeout=15):
        """The first message from now on for which pred is true; every message read is kept in seen."""
        deadline = time.monotonic() + timeout
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return None
            try:
                line = self.lines.get(timeout=left)
            except queue.Empty:
                return None
            if line is None:
                self.lines.put(None)
                return None
            try:
                msg = json.loads(line)
            except ValueError:
                msg = {"_bad": line[:200]}
            self.seen.append(msg)
            if pred(msg):
                return msg

    def reply_to(self, rid, timeout=15):
        return self.wait(lambda m: m.get("id") == rid and "method" not in m, timeout)

    def mark(self):
        return len(self.seen)

    def since(self, mark):
        return self.seen[mark:]

    def close(self, timeout=10):
        try:
            self.p.stdin.close()
        except OSError:
            pass
        try:
            return self.p.wait(timeout)
        except subprocess.TimeoutExpired:
            self.p.kill()
            return None


def updates(msgs, kind=None):
    out = []
    for m in msgs:
        if m.get("method") == "session/update":
            u = (m.get("params") or {}).get("update") or {}
            if kind is None or u.get("sessionUpdate") == kind:
                out.append(u)
    return out


def stub_argv():
    return [sys.executable, "-I", str(STUB)]


def run_open(args, env, timeout=30):
    """The relay run to its end with its stdin held open (EOF there would end the agent at once)."""
    p = subprocess.Popen([sys.executable, "-I", str(RELAY), *args], env=env, stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    out, err = [], []
    readers = [threading.Thread(target=lambda: out.append(p.stdout.read())),
               threading.Thread(target=lambda: err.append(p.stderr.read()))]
    for th in readers:
        th.start()
    try:
        code = p.wait(timeout)
    except subprocess.TimeoutExpired:
        p.kill()
        code = None
    for th in readers:
        th.join(10)
    p.stdin.close()
    return subprocess.CompletedProcess(args, code, out[0] if out else b"", err[0] if err else b"")


def relay_usage(env):
    print("relay: usage and start errors")
    for args, what in (([], "no arguments"), (["--max-line", "x", "true"], "a cap that is no number"),
                       (["--max-line", "100", "true"], "a cap under 1024"), (["--max-line", "4096", "--"], "no agent")):
        p = subprocess.run([sys.executable, "-I", str(RELAY), *args], env=env.make(), capture_output=True, timeout=10)
        check(p.returncode == 2 and b"usage" in p.stderr, f"exit 2 for {what}", p.stderr)
    p = run_open(["--max-line", "4096", "--", str(env.root / "no-such-agent")], env.make())
    check(p.returncode == 127 and b"not found" in p.stderr, "127 when the agent is not there", p)
    plain = env.root / "not-executable"
    plain.write_text("#!/bin/sh\n")
    plain.chmod(0o644)
    p = run_open(["--max-line", "4096", str(plain)], env.make())
    check(p.returncode == 126, "126 when the agent cannot be run (and -- is optional)", p)


EMITTER = r"""
import os, sys
cap = int(sys.argv[1])
w = lambda b: os.write(1, b) if len(b) < 65536 else [os.write(1, b[i:i + 65536]) for i in range(0, len(b), 65536)]
w(b"a" * cap + b"\n")                                     # exactly the cap
w(b'{"x":"crlf"}\r\n')                                    # CR kept: the client trims it
w("{\"t\":\"tiếng Việt ✓\"}\n".encode())   # UTF-8 passes byte for byte
w(b"\n")                                                  # an empty line passes
w(b"b" * (cap + 1) + b"\n")                               # one byte over: dropped
head = b'{"jsonrpc":"2.0","id":7,"result":{"stopReason":"end_turn","pad":"'
w(head + b"p" * (3 * cap) + b'"}}\n')                     # a response: its id is kept
note = b'{"jsonrpc":"2.0","method":"session/update","params":{"update":{"configOptions":[{"id":"model"'
w(note + b"q" * (3 * cap) + b'}]}}}\n')                   # an "id" deeper down is not the message's id
w(b'{"jsonrpc":"2.0","method":"session/request_permission","id":"req-9","params":{"x":"' + b"r" * (2 * cap) + b'"}}\n')
w(b'{"id":"bad\\"quote","method":"m","x":"' + b"s" * (2 * cap) + b'"}\n')   # an escaped string id: decoded
w(b'{"jsonrpc":"2.0","result":{"pad":"' + b"t" * (3 * cap) + b'"},"id":11}\n')    # the id last, after a large member
w(b'{"jsonrpc":"2.0","result":{"pad":"' + b"u" * (3 * cap) + b'","id":12}}\n')   # a nested last "id": not taken
w(b'{"jsonrpc":"2.0","result":{"pad":"' + b"v" * (3 * cap) + b'"},"id":"q\\"1"}\n')  # a last string id with an escape
w(b'{"jsonrpc":"2.0","result":"' + b"w" * (3 * cap) + b',\\"id\\":13"}\n')  # an "id" inside a string: not taken
w(b'{"jsonrpc":"2.0","id":8,"result":{}}\n')              # a normal line right after a dropped one
w(b"c" * (cap + 5))                                       # a long last line with no newline: dropped
"""


def relay_lines(env):
    print("relay: lines up to the cap pass byte for byte, longer ones become one marker")
    cap = 4096
    p = run_open(["--max-line", str(cap), "--", sys.executable, "-I", "-c", EMITTER, str(cap)], env.make())
    lines = p.stdout.split(b"\n")
    check(p.returncode == 0, "the relay exits with the agent's code (0)", p.returncode)
    check(lines[0] == b"a" * cap, "a line of exactly --max-line bytes passes whole")
    check(lines[1] == b'{"x":"crlf"}\r', "a CRLF line passes as it is")
    check(lines[2] == "{\"t\":\"tiếng Việt ✓\"}".encode(), "UTF-8 passes byte for byte")
    check(lines[3] == b"", "an empty line passes")

    def marker(i):
        try:
            m = json.loads(lines[i])
            return m["method"] == "_caelestia4/dropped" and m["jsonrpc"] == "2.0", m["params"]
        except (ValueError, KeyError, IndexError):
            return False, None

    ok, prm = marker(4)
    check(ok and prm == {"bytes": cap + 1, "id": None, "method": None}, "one byte over the cap: a marker with its size",
          lines[4][:200])
    ok, prm = marker(5)
    check(ok and prm["id"] == 7 and prm["method"] is None and prm["bytes"] > 3 * cap, "a dropped response keeps its id",
          prm)
    ok, prm = marker(6)
    check(ok and prm["id"] is None and prm["method"] == "session/update", "an id deeper in the line is not taken", prm)
    ok, prm = marker(7)
    check(ok and prm["id"] == "req-9" and prm["method"] == "session/request_permission",
          "a dropped request from the agent keeps its string id and method", prm)
    ok, prm = marker(8)
    check(ok and prm["id"] == 'bad"quote' and prm["method"] == "m", "a string id with an escape is decoded, not dropped", prm)
    ok, prm = marker(9)
    check(ok and prm["id"] == 11 and prm["method"] is None, "an id after a large member is found at the line's end", prm)
    ok, prm = marker(10)
    check(ok and prm["id"] is None, "a nested last id at the line's end is not taken", prm)
    ok, prm = marker(11)
    check(ok and prm["id"] == 'q"1', "a last string id with an escape is decoded", prm)
    ok, prm = marker(12)
    check(ok and prm["id"] is None, "an id inside a string at the line's end is not taken", prm)
    check(lines[13] == b'{"jsonrpc":"2.0","id":8,"result":{}}', "the line after a dropped one passes")
    ok, prm = marker(14)
    check(ok and prm["bytes"] == cap + 5 and lines[15:] == [b""],
          "a long last line with no newline is dropped too, and the output ends with a newline", lines[14:])
    check(len(lines) == 16, "nothing else was written", len(lines))


def vm_hwm(pid):
    try:
        with open(f"/proc/{pid}/status") as f:
            for line in f:
                if line.startswith("VmHWM:"):
                    return int(line.split()[1]) * 1024
    except OSError:
        pass
    return None


def start_session(r, cwd="/tmp"):
    rid = r.request("initialize", {"protocolVersion": 1, "clientCapabilities": {},
                                   "clientInfo": {"name": "caelestia4-shell", "version": "2"}})
    init = r.reply_to(rid)
    rid = r.request("session/new", {"cwd": cwd, "mcpServers": []})
    new = r.reply_to(rid)
    sid = ((new or {}).get("result") or {}).get("sessionId")
    return init, new, sid


def prompt(r, sid, text, timeout=15):
    rid = r.request("session/prompt", {"sessionId": sid, "prompt": [{"type": "text", "text": text}]})
    return rid


def relay_stub(env):
    print("relay with the stub: a 20 MiB line is dropped in bounded memory, the session goes on")
    log = env.root / "huge.log"
    r = Relayed(env.make(STUB_LOG=log), stub_argv())
    init, new, sid = start_session(r)
    check(sid is not None, "a session through the relay", new)
    mark = r.mark()
    rid = prompt(r, sid, "huge")
    res = r.reply_to(rid, 60)
    msgs = r.since(mark)
    drops = [m for m in msgs if m.get("method") == "_caelestia4/dropped"]
    check(len(drops) == 1 and drops[0]["params"]["method"] == "session/update" and drops[0]["params"]["id"] is None
          and drops[0]["params"]["bytes"] > 20 * 1024 * 1024, "the 20 MiB chunk is one marker line", drops)
    check(res is not None and res["result"]["stopReason"] == "end_turn"
          and "pong" == "".join(u["content"]["text"] for u in updates(msgs, "agent_message_chunk")),
          "the pong after it still arrives", res)
    hwm = vm_hwm(r.p.pid)
    check(hwm is not None and hwm < 64 * 1024 * 1024, "the relay's peak memory stays under 64 MiB", hwm)
    rid = prompt(r, sid, "huge-response")
    drop = r.wait(lambda m: m.get("method") == "_caelestia4/dropped", 60)
    check(drop is not None and drop["params"]["id"] == rid and drop["params"]["method"] is None,
          "a 20 MiB answer to our prompt becomes a marker with our id", drop)
    rid = prompt(r, sid, "pong")
    res = r.reply_to(rid)
    check(res is not None and res["result"]["stopReason"] == "end_turn", "and the session goes on after that", res)
    hwm = vm_hwm(r.p.pid)
    check(hwm is not None and hwm < 64 * 1024 * 1024, "still under 64 MiB after two drops", hwm)
    check(r.close() is not None, "closing stdin ends it")


def child_pids(log):
    for line in log.read_text().splitlines():
        m = json.loads(line)
        if m.get("_stub") == "child":
            return m["stub"], m["pid"]
    return None, None


def relay_stop(env):
    print("relay: stdin EOF or TERM ends the agent's whole group")
    for how in ("stdin", "TERM", "INT"):
        log = env.root / f"stop-{how}.log"
        r = Relayed(env.make(STUB_LOG=log, STUB_SPAWN_CHILD=1), stub_argv())
        start_session(r)
        stub, child = child_pids(log)
        check(stub and child and alive(stub) and alive(child), f"({how}) the stub and its child run", (stub, child))
        t0 = time.monotonic()
        if how == "stdin":
            r.p.stdin.close()
        else:
            r.p.send_signal(signal.SIGTERM if how == "TERM" else signal.SIGINT)
        gone = wait_gone([stub, child], 4.0)
        took = time.monotonic() - t0
        check(gone, f"({how}) the stub and its TERM-proof child are gone within 4 s", f"{took:.1f} s")
        try:
            code = r.p.wait(5)
        except subprocess.TimeoutExpired:
            code = None
            r.p.kill()
        check(code is not None, f"({how}) the relay exits", code)
        for pid in (stub, child):
            if pid and alive(pid):
                os.kill(pid, signal.SIGKILL)


def relay_under_timeout(env):
    """The relay as the client runs it: under timeout --kill-after (present.js relayArgv). A stop or a reload sends TERM
    to timeout's group, or to timeout alone; timeout then sends TERM on and KILLs its group later, and the client
    KILLs that group after 4 s. The relay's own KILL to the agent's group must come first, or the agent's child that
    ignores TERM outlives it all."""
    print("relay under timeout, as the client runs it: a stop ends the agent's whole group")
    present = (REPO / "dots/.config/quickshell/ii/services/acp/present.js").read_text()
    m = re.search(r'\["timeout", "--kill-after=(\d+)", "365d", "/usr/bin/env", "python3", "-I", relayPath', present)
    check(m is not None, "present.js runs the relay under timeout --kill-after")
    client = (REPO / "dots/.config/quickshell/ii/services/acp/AcpClient.qml").read_text()
    k = re.search(r"id: agentKill\n\s*interval: (\d+)", client)
    check(k is not None, "the client's last-resort KILL timer is there")
    if m is None or k is None or not shutil.which("timeout"):
        return
    kill_after, client_kill = int(m.group(1)), int(k.group(1)) / 1000
    for how, stubborn in (("group", 0), ("timeout", 0), ("group", 1), ("timeout", 1)):
        how_ = how + (", the agent ignores TERM" if stubborn else "")
        log = env.root / f"timeout-{how}-{stubborn}.log"
        r = Relayed(env.make(STUB_LOG=log, STUB_SPAWN_CHILD=1, STUB_IGNORE_TERM=stubborn), stub_argv(),
                    prefix=("timeout", f"--kill-after={kill_after}", "365d"))
        start_session(r)
        stub, child = child_pids(log)
        check(stub and child and alive(child), f"({how_}) the stub and its TERM-proof child run", (stub, child))
        t0 = time.monotonic()
        # Component.onDestruction: TERM to timeout's group; stopAgent: Process.running = false, TERM to timeout
        if how == "group":
            os.killpg(r.p.pid, signal.SIGTERM)
        else:
            r.p.send_signal(signal.SIGTERM)
        # The client's agentKill: KILL to timeout's group after its interval, while timeout still runs
        while time.monotonic() - t0 < client_kill and r.p.poll() is None:
            time.sleep(0.05)
        if r.p.poll() is None:
            try:
                os.killpg(r.p.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        gone = wait_gone([stub, child], max(0.5, 5.0 - (time.monotonic() - t0)))
        check(gone, f"({how_}) the stub and its TERM-proof child are gone within 5 s, before timeout's KILL "
                    f"({kill_after} s) or the client's ({client_kill:g} s) could cut the relay short",
              f"{time.monotonic() - t0:.1f} s")
        try:
            r.p.wait(8)
        except subprocess.TimeoutExpired:
            r.p.kill()
        for pid in (stub, child):
            if pid and alive(pid):
                os.kill(pid, signal.SIGKILL)


def relay_stderr(env):
    print("relay: the agent's stderr is drained, and shown redacted only when it ends early")
    r = Relayed(env.make(STUB_STDERR_MB=50), stub_argv())
    t0 = time.monotonic()
    init, new, sid = start_session(r)
    check(sid is not None and time.monotonic() - t0 < 10, "50 MiB on stderr does not block the agent",
          f"{time.monotonic() - t0:.1f} s")
    check(len(r.err) == 0, "a running agent's stderr is not printed", bytes(r.err[:200]))
    r.close()
    check(len(r.err) == 0, "nor when the shell ends it", bytes(r.err[:200]))
    p = run_open(["--max-line", "4096", "--", *stub_argv()], env.make(STUB_EXIT_EARLY=1))
    err = p.stderr.decode("utf-8", "replace")
    check(p.returncode == 3, "an agent that ends gives the relay its exit code (3)", p.returncode)
    check("cannot go on" in err and "[email]" in err, "its last stderr lines are printed", err)
    check(FAKE_EMAIL not in err and "example.invalid" not in err and "stub.user" not in err,
          "with the email address replaced", err)
    noisy = ("import sys\nfor i in range(100): print(f'line {i} ' + 'z' * 1000 + ' x@y', file=sys.stderr)\n"
             "sys.exit(5)")
    p = run_open(["--max-line", "4096", "--", sys.executable, "-I", "-c", noisy], env.make())
    shown = p.stderr.decode().splitlines()[1:]
    check(p.returncode == 5 and len(shown) == 20 and shown[0].startswith("line 80 ")
          and all(len(s) <= 300 for s in shown), "only the last 20 lines, each cut to 300 characters",
          [len(s) for s in shown])


def stub_protocol(env):
    print("the stub agent speaks ACP v1 like the Claude adapter")
    log = env.root / "proto.log"
    store = env.root / "store"
    store.mkdir()
    r = Relayed(env.make(STUB_LOG=log, STUB_STORE=store), stub_argv())
    init, new, sid = start_session(r, cwd=str(env.root))
    res = (init or {}).get("result") or {}
    check(res.get("protocolVersion") == 1 and res["agentCapabilities"]["loadSession"] is True
          and "resume" in res["agentCapabilities"]["sessionCapabilities"] and res.get("authMethods") == [],
          "initialize: protocol 1, loadSession, resume", init)
    r.wait(lambda m: False, 0.5)            # what came with the session start is in r.seen
    auth = [m for m in r.seen if m.get("method") == "auth/status_update"]
    check(auth and FAKE_EMAIL in json.dumps(auth), "the account notice with an email comes unasked, as live")
    nres = (new or {}).get("result") or {}
    modes = nres.get("modes") or {}
    check(modes.get("currentModeId") == "auto" and "bypassPermissions" in [m["id"] for m in modes.get("availableModes", [])],
          "a new session starts in auto with bypassPermissions on offer", modes)
    cats = {o["id"]: o["category"] for o in nres.get("configOptions", [])}
    check(cats.get("model") == "model" and cats.get("mode") == "mode", "configOptions have model and mode", cats)
    after = r.seen[[m.get("id") for m in r.seen].index(new["id"]):]
    check(len(updates(after, "available_commands_update")) == 2, "two available_commands_update after session/new")

    mark = r.mark()
    rid = r.request("session/set_config_option", {"sessionId": sid, "configId": "mode", "value": "default"})
    res = r.reply_to(rid)
    upd = updates(r.since(mark), "config_option_update")
    mode = [o for o in (res or {}).get("result", {}).get("configOptions", []) if o["id"] == "mode"]
    check(upd and mode and mode[0]["currentValue"] == "default", "set_config_option: config_option_update, then the "
          "complete list", res)
    rid = r.request("session/set_mode", {"sessionId": sid, "modeId": "default"})
    res = r.reply_to(rid)
    check(res is not None and res.get("result") == {}, "set_mode answers {}", res)

    mark = r.mark()
    rid = prompt(r, sid, "pong")
    res = r.reply_to(rid)
    msgs = r.since(mark)
    chunks = updates(msgs, "agent_message_chunk")
    check(res["result"]["stopReason"] == "end_turn" and [c["content"]["text"] for c in chunks] == ["po", "ng"]
          and len({c["messageId"] for c in chunks}) == 1 and updates(msgs, "session_info_update")
          and updates(msgs, "usage_update"), "pong: title, usage, two chunks of one message, end_turn")
    check(all(m["params"]["sessionId"] == sid for m in msgs if m.get("method") == "session/update"),
          "every update names the session")

    mark = r.mark()
    rid = prompt(r, sid, "think")
    r.reply_to(rid)
    thought = updates(r.since(mark), "agent_thought_chunk")
    check(thought and "```" in thought[0]["content"]["text"] and "</think>" in thought[0]["content"]["text"],
          "think: a thought chunk with a fence and </think>")

    def permission(text, answer):
        mark = r.mark()
        rid = prompt(r, sid, text)
        req = r.wait(lambda m: m.get("method") == "session/request_permission")
        if req is None:
            return None, None, []
        if answer is not None:
            r.answer(req["id"], {"outcome": answer})
        res = r.reply_to(rid)
        return req, res, r.since(mark)

    req, res, msgs = permission("perm", {"outcome": "selected", "optionId": "reject"})
    first = updates(msgs, "tool_call")
    check(req is not None and req["id"] == 0, "the first permission request has id 0", req)
    check(first and first[0]["rawInput"] == {} and first[0]["title"] == "Terminal",
          "the first tool_call is bare (rawInput {}, title Terminal)", first)
    tc = (req or {}).get("params", {}).get("toolCall", {})
    check(tc.get("rawInput", {}).get("command") and tc.get("kind") == "execute"
          and [o["optionId"] for o in req["params"]["options"]] == ["allow-once", "reject"],
          "the request holds the full input and exactly allow-once and reject", req)
    last = updates(msgs, "tool_call_update")[-1:]
    check(last and last[0]["status"] == "failed" and res["result"]["stopReason"] == "end_turn",
          "reject: the tool call failed, the turn ends", last)
    req, res, msgs = permission("perm", {"outcome": "selected", "optionId": "allow-once"})
    last = updates(msgs, "tool_call_update")[-1:]
    check(req["id"] == 1 and last and last[0]["status"] == "completed" and last[0]["rawOutput"],
          "allow-once: id 1, completed with output", last)
    req, res, msgs = permission("perm", {"outcome": "selected", "optionId": "made-up"})
    last = updates(msgs, "tool_call_update")[-1:]
    check(last and last[0]["status"] == "failed", "an option that was not offered runs nothing", last)
    req, res, msgs = permission("perm-always", {"outcome": "selected", "optionId": "reject"})
    kinds = [o["kind"] for o in (req or {}).get("params", {}).get("options", [])]
    check(kinds == ["allow_once", "allow_always", "reject_once"] and "allow-with-updates" in json.dumps(req),
          "perm-always offers allow_always (allow-with-updates)", kinds)

    mark = r.mark()
    rid = prompt(r, sid, "withdraw")
    req = r.wait(lambda m: m.get("method") == "session/request_permission")
    wd = r.wait(lambda m: m.get("method") == "$/cancel_request")
    check(req and wd and wd["params"]["requestId"] == req["id"], "withdraw: $/cancel_request names the request", wd)
    r.answer(req["id"], {"outcome": {"outcome": "cancelled"}})
    res = r.reply_to(rid)
    check(res and updates(r.since(mark), "tool_call_update")[-1]["status"] == "failed", "a cancelled answer runs nothing")

    mark = r.mark()
    rid = prompt(r, sid, "fetch")
    r.reply_to(rid)
    calls = updates(r.since(mark), "tool_call")
    check(calls and calls[0]["kind"] == "fetch" and calls[0]["name"] == "WebFetch"
          and not [m for m in r.since(mark) if m.get("method") == "session/request_permission"],
          "fetch: a WebFetch call that runs with no request", calls)

    mark = r.mark()
    rid = prompt(r, sid, "endless")  # (still running when the second one comes, however late that is)
    r.wait(lambda m: len(updates([m], "agent_message_chunk")) == 1)
    busy = prompt(r, sid, "pong")
    second = r.reply_to(busy)
    check(second is not None and "error" in second, "a second prompt while one runs is refused", second)
    t0 = time.monotonic()
    r.send({"jsonrpc": "2.0", "method": "session/cancel", "params": {"sessionId": sid}})
    res = r.reply_to(rid)
    took = time.monotonic() - t0
    n = len(updates(r.since(mark), "agent_message_chunk"))
    check(res and res["result"]["stopReason"] == "cancelled" and took < 2 and n < 400,
          "endless + session/cancel: stopReason cancelled at once", f"{took:.2f} s, {n} chunks")

    mark = r.mark()
    rid = prompt(r, sid, "unknown")
    asked = []
    for _ in range(3):
        req = r.wait(lambda m: m.get("method") in ("fs/read_text_file", "terminal/create", "_x/y") and "id" in m)
        if req:
            asked.append(req["method"])
            r.send({"jsonrpc": "2.0", "id": req["id"], "error": {"code": -32601, "message": "Method not found"}})
    res = r.reply_to(rid)
    msgs = r.since(mark)
    kinds = {u.get("sessionUpdate") for u in updates(msgs)}
    check(asked == ["fs/read_text_file", "terminal/create", "_x/y"], "unknown: three requests the client must refuse",
          asked)
    check({"plan_update", "notice", "xyz"} <= kinds and any(
        m.get("params", {}).get("sessionId") == "not-this-session" for m in msgs if m.get("method") == "session/update"),
        "unknown update kinds, and one for another session", kinds)
    check(any(m.get("method") == "_auth/status_update" and FAKE_EMAIL in json.dumps(m) for m in msgs),
          "an _auth/status_update with a fake email")
    texts = "".join(u["content"]["text"] for u in updates(msgs, "agent_message_chunk"))
    check(res and "-32601,-32601,-32601" in texts, "the stub records the three answers", f"{res} {texts}")

    for text, code in (("login", -32000), ("fail", -32603)):
        rid = prompt(r, sid, text)
        res = r.reply_to(rid)
        check(res and res.get("error", {}).get("code") == code and (text != "fail" or res["error"].get("data")),
              f"{text}: error {code}", res)
    rid = prompt(r, sid, "refusal")
    res = r.reply_to(rid)
    check(res and res["result"]["stopReason"] == "refusal", "refusal: stopReason refusal", res)

    mark = r.mark()
    rid = prompt(r, sid, "hang-cancel")
    r.wait(lambda m: len(updates([m], "agent_message_chunk")) == 1)
    r.send({"jsonrpc": "2.0", "method": "session/cancel", "params": {"sessionId": sid}})
    res = r.reply_to(rid, 1.5)
    check(res is None, "hang-cancel: no answer after the cancel", res)
    r.close()

    log_lines = [json.loads(x) for x in log.read_text().splitlines()]
    sent = [m.get("method") for m in log_lines if "_stub" not in m]
    check(sent[:3] == ["initialize", "session/new", "session/set_config_option"] and "session/cancel" in sent,
          "STUB_LOG holds every message the client sent, in order", sent[:6])
    check(any(m.get("id") == 0 and m.get("result", {}).get("outcome", {}).get("optionId") == "reject"
              for m in log_lines), "STUB_LOG holds the permission answers")

    print("the stub: load from another process, resume, and the env switches")
    r = Relayed(env.make(STUB_LOG=log, STUB_STORE=store), stub_argv())
    start_session(r, cwd=str(env.root))
    mark = r.mark()
    rid = r.request("session/load", {"sessionId": sid, "cwd": str(env.root), "mcpServers": []})
    res = r.reply_to(rid)
    msgs = r.since(mark)
    users = [u["content"]["text"] for u in updates(msgs, "user_message_chunk")]
    check(res and "result" in res and users[:2] == ["pong", "think"], "session/load replays the user's prompts",
          users)
    order = [m.get("id") == rid for m in msgs]
    check(updates(msgs, "agent_message_chunk") and order.index(True) == len(order) - 1,
          "the replay and the command lists come before the load result")
    check(res["result"]["modes"]["currentModeId"] == "default", "the mode comes back as it was", res["result"]["modes"])
    rid = r.request("session/new", {"cwd": str(env.root), "mcpServers": []})
    fresh = r.reply_to(rid)["result"]["sessionId"]
    for bad, what in ((fresh, "a session with no prompt"), ("no-such-session", "an unknown id")):
        rid = r.request("session/load", {"sessionId": bad, "cwd": str(env.root), "mcpServers": []})
        res = r.reply_to(rid)
        check(res and res.get("error", {}).get("code") == -32002, f"{what} is not found (-32002)", res)
    rid = prompt(r, sid, "bypass")
    mark2 = r.mark()
    res = r.reply_to(rid)
    upd = updates(r.since(mark2), "config_option_update")
    cur = [o["currentValue"] for o in (upd[-1]["configOptions"] if upd else []) if o["id"] == "mode"]
    check(res and cur == ["bypassPermissions"], "bypass: a config_option_update to bypassPermissions", cur)
    r.close()

    r = Relayed(env.make(STUB_STORE=store, STUB_LOAD=0), stub_argv())
    init, _, _ = start_session(r)
    check(init["result"]["agentCapabilities"]["loadSession"] is False, "STUB_LOAD=0: no loadSession")
    rid = r.request("session/load", {"sessionId": sid, "cwd": str(env.root), "mcpServers": []})
    check(r.reply_to(rid).get("error", {}).get("code") == -32601, "and session/load is not there")
    mark = r.mark()
    rid = r.request("session/resume", {"sessionId": sid, "cwd": str(env.root), "mcpServers": []})
    res = r.reply_to(rid)
    check(res and res["result"]["sessionId"] == sid and res["result"]["modes"]["currentModeId"] == "bypassPermissions"
          and not updates(r.since(mark), "user_message_chunk"), "session/resume: no replay, the stored mode", res)
    r.close()

    r = Relayed(env.make(STUB_AUTH=1), stub_argv())
    init, new, sid2 = start_session(r)
    check(new and new.get("error", {}).get("code") == -32000, "STUB_AUTH=1: session/new fails -32000", new)
    r.close()
    r = Relayed(env.make(STUB_VERSION=2), stub_argv())
    init, _, _ = start_session(r)
    check(init["result"]["protocolVersion"] == 2, "STUB_VERSION=2: protocolVersion 2")
    r.close()


def relay_interrupted_start(env):
    # Interrupt a simulated Popen before its result reaches Relay.start.
    # Only this subprocess signals itself. No real agent or group is created.
    probe = """
import os, runpy, signal, subprocess, sys, tempfile, threading
module = runpy.run_path(sys.argv[1])
Relay = module["Relay"]
sys.argv = [sys.argv[1], "--max-line", "1024", "--", "unused"]
done = threading.Event()
calls = []

# Re-enter the handler at its wakeup write. The second notification
# must neither block nor start another cleanup.
write = os.write
def interrupt(fd, data):
    os.write = write
    signal.raise_signal(signal.SIGINT)
    return write(fd, data)

def spawn(*args, **kwargs):
    os.write = interrupt
    signal.raise_signal(signal.SIGTERM)
    assert os.write is write
    return type("Fake", (), dict(pid=42, stderr=tempfile.TemporaryFile(), wait=lambda self: 0))()

def cleanup(self):
    calls.append(self.pgid)
    done.set()

subprocess.Popen = spawn
Relay.pump_stdin = lambda self: None
Relay.pump_stdout = lambda self: done.wait(1)
Relay.group_alive = lambda self: not done.is_set()
Relay.end_group = cleanup
try:
    module["main"]()
except SystemExit as exc:
    assert exc.code == 0 and calls == [42], (exc.code, calls)
"""
    result = subprocess.run([sys.executable, "-I", "-c", probe, str(RELAY)], env=env.make(), cwd=env.root,
                            stdin=subprocess.DEVNULL, capture_output=True, timeout=6)
    check(result.returncode == 0, "signals during spawn clean up once after taking ownership", result.stderr[-300:])


def main():
    with tempfile.TemporaryDirectory(prefix="acp-relay-") as tmp:
        env = Env(Path(tmp))
        relay_interrupted_start(env)
        relay_usage(env)
        relay_lines(env)
        relay_stub(env)
        relay_stop(env)
        relay_under_timeout(env)
        relay_stderr(env)
        stub_protocol(env)
    if failures:
        print(f"\n{len(failures)} failed:")
        for f in failures:
            print(f"  - {f}")
        sys.exit(1)
    print("acp-relay tests: OK")


if __name__ == "__main__":
    main()
