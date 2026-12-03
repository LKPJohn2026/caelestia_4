#!/usr/bin/env python3
"""caelestia4: offline test of scripts/caelestia4/shell-mcp.py (the shell's settings tools as an MCP server for an
ACP agent in the sidebar).

  python3 -I tools/tests/shell-mcp/run.py

Runs the real server and the real settings.py with a fake HOME in a temporary directory and an environment made from
scratch (no XDG_* from the caller, so nothing outside that directory is read or written). Checked: usage; the
handshake for each protocol version and for one it does not know; -32601 for server/discover and other methods;
ping; notifications get no answer; a bad line gets -32700; tools/list; find, get; set refused with no toolUseId, no
token, a wrong value, another id, an expired token, a token too far ahead, a path-like toolUseId, a token file others
can read, a symlinked token, an approvals folder others can open; set done with a good token, which is gone after
and cannot serve a second call; a protected key refused even with a token; a value starting with "-" reaches
settings.py as a value; a 2 MiB request line is not read and is answered with its id; answers stay under 64 KiB.
Then the stub agent (tools/tests/acp-stub) with this server in mcpServers: an approved shell-set changes the file, a
shell-set with no token or on the agent's auto path (no permission request) changes nothing.
"""
import importlib.util
import json
import os
import queue
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[3]
SERVER = REPO / "dots/.config/quickshell/ii/scripts/caelestia4/shell-mcp.py"
STUB = REPO / "tools/tests/acp-stub/stub-agent.py"
NOT_APPROVED = "Not approved in the sidebar"
failures = []


def check(ok, what, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {what}")
    if not ok:
        failures.append(what + (f": {str(detail)[:600]}" if detail else ""))


class Lines:
    """A child that speaks one JSON object per line on stdio."""

    def __init__(self, argv, env):
        self.p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
        self.q = queue.Queue()
        self.raw = []
        threading.Thread(target=self._read, daemon=True).start()
        threading.Thread(target=lambda: self.p.stderr.read(), daemon=True).start()
        self.next_id = 1

    def _read(self):
        for line in self.p.stdout:
            self.raw.append(line)
            self.q.put(line)
        self.q.put(None)

    def write(self, data):
        self.p.stdin.write(data)
        self.p.stdin.flush()

    def send(self, obj):
        self.write((json.dumps(obj) + "\n").encode())

    def request(self, method, params=None, rid=None):
        if rid is None:
            rid, self.next_id = self.next_id, self.next_id + 1
        msg = {"jsonrpc": "2.0", "id": rid, "method": method}
        if params is not None:
            msg["params"] = params
        self.send(msg)
        return self.read(lambda m: m.get("id") == rid and "method" not in m)

    def read(self, pred=lambda m: True, timeout=20):
        deadline = time.monotonic() + timeout
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return None
            try:
                line = self.q.get(timeout=left)
            except queue.Empty:
                return None
            if line is None:
                self.q.put(None)
                return None
            msg = json.loads(line)
            if pred(msg):
                return msg

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(10)
        except (OSError, subprocess.TimeoutExpired):
            self.p.kill()


class World:
    def __init__(self, root):
        self.root = root
        self.home = root / "home"
        self.home.mkdir()
        self.approvals = root / "run/caelestia4-temp/acp/approvals"
        self.approvals.mkdir(parents=True)
        for d in (self.approvals, self.approvals.parent, self.approvals.parent.parent):
            d.chmod(0o700)
        self.shell = self.home / ".config/caelestia/shell.json"
        self.env = {"HOME": str(self.home), "PATH": os.environ.get("PATH", "/usr/bin:/bin"), "LC_ALL": "C.UTF-8",
                    "CAELESTIA4_SETTINGS_WAIT": "0.05"}

    def server(self):
        return Lines([sys.executable, "-I", str(SERVER), "--approvals", str(self.approvals)], self.env)

    def entry(self):
        """What the sidebar puts in session/new mcpServers."""
        return {"name": "caelestia4", "command": "/usr/bin/env",
                "args": ["python3", "-I", str(SERVER), "--approvals", str(self.approvals)], "env": []}

    def token(self, tool_use_id, setting, value, expires=None, mode=0o600):
        path = self.approvals / f"{tool_use_id}.json"
        path.write_text(json.dumps({"id": setting, "value": value,
                                    "expires": time.time() + 120 if expires is None else expires}))
        path.chmod(mode)
        return path

    def persistent(self):
        """bar.persistent in shell.json (None: not written, the default)."""
        try:
            return json.loads(self.shell.read_text()).get("bar", {}).get("persistent")
        except (OSError, ValueError):
            return None


def call(srv, name, args, tool_use_id=None):
    params = {"name": name, "arguments": args}
    if tool_use_id is not None:
        params["_meta"] = {"claudecode/toolUseId": tool_use_id, "progressToken": 2}
    res = srv.request("tools/call", params) or {}
    r = res.get("result") or {}
    text = "".join(c.get("text", "") for c in r.get("content", []))
    return r.get("isError"), text, res


def handshake(w):
    print("handshake and plain JSON-RPC")
    for args, what in (([], "no arguments"), (["--approvals", "relative/dir"], "a relative folder")):
        p = subprocess.run([sys.executable, "-I", str(SERVER), *args], env=w.env, capture_output=True, timeout=10,
                           stdin=subprocess.DEVNULL)
        check(p.returncode == 2 and b"usage" in p.stderr, f"exit 2 for {what}")
    for wanted, answer in (("2025-11-25", "2025-11-25"), ("2025-06-18", "2025-06-18"), ("2025-03-26", "2025-03-26"),
                           ("2026-07-28", "2025-06-18"), (None, "2025-06-18")):
        srv = w.server()
        params = {"capabilities": {}, "clientInfo": {"name": "test", "version": "0"}}
        if wanted:
            params["protocolVersion"] = wanted
        res = srv.request("initialize", params, rid=0)
        r = (res or {}).get("result") or {}
        check(r.get("protocolVersion") == answer and r.get("capabilities") == {"tools": {}}
              and r.get("serverInfo", {}).get("name") == "caelestia4", f"initialize {wanted} -> {answer} (id 0)", res)
        srv.close()
    srv = w.server()
    res = srv.request("server/discover", {"_meta": {}}, rid="server-discover-probe-1")
    check(res and res["id"] == "server-discover-probe-1" and res["error"]["code"] == -32601,
          "server/discover: -32601 with its string id", res)
    res = srv.request("resources/list", {})
    check(res and res["error"]["code"] == -32601, "another method: -32601")
    srv.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    srv.send({"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 3}})
    res = srv.request("ping", rid=77)
    check(res and res.get("result") == {} and len(srv.raw) == 3, "ping: {}; notifications get no answer", srv.raw)
    srv.write(b"this is not json\n")
    bad = srv.read()
    check(bad and bad["id"] is None and bad["error"]["code"] == -32700, "a line that is no JSON: -32700", bad)
    srv.write(b'[1,2]\n{"id":4,"method":"ping"}\n')
    a, b = srv.read(), srv.read()
    check(a and a["error"]["code"] == -32600 and b and b["error"]["code"] == -32600,
          "not an object, or no jsonrpc 2.0: -32600", (a, b))
    res = srv.request("tools/list", {})
    tools = (res or {}).get("result", {}).get("tools", [])
    check([t["name"] for t in tools] == ["shell_settings_find", "shell_settings_get", "shell_settings_set"]
          and all(t["inputSchema"]["type"] == "object" and t["inputSchema"]["required"] for t in tools)
          and all(len(t["description"]) < 300 for t in tools), "tools/list: three tools with object schemas", tools)
    res = srv.request("tools/call", {"name": "shell_run", "arguments": {}})
    check(res and res["error"]["code"] == -32602, "an unknown tool: -32602", res)
    srv.close()


def read_tools(w):
    print("find and get")
    srv = w.server()
    err, text, _ = call(srv, "shell_settings_find", {"text": "bar"})
    try:
        entries = json.loads(text.split("\n(")[0])
    except ValueError:
        entries = []
    check(not err and 0 < len(entries) <= 40 and all("id" in e for e in entries) and "more;" in text,
          "find: at most 40 entries, and how many more", text[-200:])
    err, text, _ = call(srv, "shell_settings_find", {"text": "zzzz no such words qqqq"})
    check(not err and text == "No setting matches.", "find with no match", text)
    err, text, _ = call(srv, "shell_settings_find", {"text": "-x"})
    check("usage:" not in text, "a find text starting with - is a text, not a flag", text[:200])
    err, text, _ = call(srv, "shell_settings_get", {"id": "c:bar.persistent"})
    check(not err and json.loads(text).get("value") is True, "get c:bar.persistent", text)
    err, text, _ = call(srv, "shell_settings_get", {"id": "c:no.such.key"})
    check(err is True and text, "get of an unknown id is an error with settings.py's line", text)
    for args, what in (({}, "no id"), ({"id": 5}, "an id that is no string"), ({"id": "x" * 500}, "a long id"),
                       ({"id": "c:bar.persistent", "extra": 1}, "an extra argument")):
        err, text, _ = call(srv, "shell_settings_get", args)
        check(err is True, f"get refuses {what}", text)
    srv.close()


def set_tool(w):
    print("set needs the sidebar's approval, one call at a time")
    srv = w.server()
    args = {"id": "c:bar.persistent", "value": "false"}
    err, text, _ = call(srv, "shell_settings_set", args)
    check(err is True and NOT_APPROVED in text and w.persistent() is None, "no toolUseId: refused", text)
    err, text, _ = call(srv, "shell_settings_set", args, "toolu_none")
    check(err is True and NOT_APPROVED in text and w.persistent() is None, "no token: refused", text)
    cases = [
        ("toolu_wrongvalue", ("c:bar.persistent", "true"), {}, "a token for another value"),
        ("toolu_otherid", ("c:bar.showOnHover", "false"), {}, "a token for another setting"),
        ("toolu_expired", ("c:bar.persistent", "false"), {"expires": time.time() - 1}, "an expired token"),
        ("toolu_far", ("c:bar.persistent", "false"), {"expires": time.time() + 86400}, "a token too far ahead"),
        ("toolu_ms", ("c:bar.persistent", "false"), {"expires": time.time() * 1000 + 120000},
         "expires in milliseconds (it must be seconds)"),
        ("toolu_open", ("c:bar.persistent", "false"), {"mode": 0o644}, "a token file others can read"),
    ]
    for tid, (setting, value), kw, what in cases:
        path = w.token(tid, setting, value, **kw)
        err, text, _ = call(srv, "shell_settings_set", args, tid)
        check(err is True and NOT_APPROVED in text and w.persistent() is None and not path.exists(),
              f"{what}: refused, and the token is used up", text)
    outside = w.approvals.parent / "escape.json"
    outside.write_text(json.dumps({"id": "c:bar.persistent", "value": "false", "expires": time.time() + 120}))
    outside.chmod(0o600)
    for tid in ("../escape", "toolu/../../escape", "", "x" * 129, "a.b"):
        err, text, _ = call(srv, "shell_settings_set", args, tid)
        check(err is True and NOT_APPROVED in text and outside.exists() and w.persistent() is None,
              f"a toolUseId that is not a plain name ({tid[:20]!r}): refused, nothing read", text)
    err, text, _ = call(srv, "shell_settings_set", args, 12345)
    check(err is True and w.persistent() is None, "a toolUseId that is no string: refused")
    real = w.token("toolu_target", "c:bar.persistent", "false")
    os.symlink(real, w.approvals / "toolu_link.json")
    err, text, _ = call(srv, "shell_settings_set", args, "toolu_link")
    check(err is True and w.persistent() is None, "a symlinked token: refused", text)
    real.unlink()
    w.token("toolu_dir", "c:bar.persistent", "false")
    w.approvals.chmod(0o755)
    err, text, _ = call(srv, "shell_settings_set", args, "toolu_dir")
    w.approvals.chmod(0o700)
    check(err is True and w.persistent() is None, "an approvals folder others can open: refused", text)
    (w.approvals / "toolu_dir.json").unlink(missing_ok=True)

    path = w.token("toolu_good01", "c:bar.persistent", "false")
    err, text, _ = call(srv, "shell_settings_set", args, "toolu_good01")
    check(not err and w.persistent() is False and "true -> false" in text, "a good token: the change is made", text)
    check(not path.exists() and not list(w.approvals.iterdir()), "the token is gone after, nothing left behind",
          list(w.approvals.iterdir()))
    err, text, _ = call(srv, "shell_settings_set", {"id": "c:bar.persistent", "value": "true"}, "toolu_good01")
    check(err is True and NOT_APPROVED in text and w.persistent() is False, "the same toolUseId cannot be used twice")

    path = w.token("toolu_prot", "e4:policies.ai", "2")
    err, text, _ = call(srv, "shell_settings_set", {"id": "e4:policies.ai", "value": "2"}, "toolu_prot")
    check(err is True and "protected" in text and not path.exists(), "a protected key is refused even with a token",
          text)
    check(not (w.home / ".config/illogical-impulse/config.json").exists(), "and config.json was not written")
    w.token("toolu_neg", "c:border.rounding", "-1")
    err, text, _ = call(srv, "shell_settings_set", {"id": "c:border.rounding", "value": "-1"}, "toolu_neg")
    check("usage:" not in text and "-1" in text, "a value starting with - reaches settings.py as a value", text)
    srv.close()


def limits(w):
    print("line and answer limits")
    srv = w.server()
    big = "v" * (2 * 1024 * 1024)
    srv.write((json.dumps({"method": "tools/call", "params": {"name": "shell_settings_set", "arguments": {
        "id": "c:bar.persistent", "value": big}}, "jsonrpc": "2.0", "id": 41}) + "\n").encode())
    res = srv.read()
    check(res and res.get("id") == 41 and res["error"]["code"] == -32600, "a 2 MiB request with its id last: -32600",
          res)
    srv.write((json.dumps({"jsonrpc": "2.0", "id": "first", "method": "tools/call", "params": {"x": big}}) + "\n")
              .encode())
    res = srv.read()
    check(res and res.get("id") == "first" and res["error"]["code"] == -32600, "with its id first: -32600", res)
    srv.write((json.dumps({"jsonrpc": "2.0", "method": "notifications/x", "params": {"x": big, "id": 9}}) + "\n")
              .encode())
    res = srv.request("ping", rid=42)
    check(res and res["id"] == 42 and len(srv.raw) == 3, "a long notification gets no answer, and the server goes on",
          srv.raw[-1][:100])
    srv.close()
    spec = importlib.util.spec_from_file_location("c4_shell_mcp", SERVER)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    for text, what in (("x" * 200000, "plain text"), ("\n\"\\" * 70000, "text that grows when escaped"),
                       ("ệ" * 50000, "multi-byte text"), ("\x01" * 30000, "control characters")):
        line = mod.tool_result(1, text)
        msg = json.loads(line)
        check(len(line) <= 64 * 1024 and msg["result"]["content"][0]["text"].endswith("[... cut ...]"),
              f"an answer is cut under 64 KiB ({what})", len(line))
    check(json.loads(mod.tool_result(1, "short"))["result"]["content"][0]["text"] == "short", "a short answer is kept")


def with_stub(w):
    print("the stub agent calls this server as the sidebar sets it up")
    w.shell.unlink(missing_ok=True)
    log = w.root / "stub.log"
    env = {**w.env, "STUB_LOG": str(log)}
    agent = Lines([sys.executable, "-I", str(STUB)], env)
    agent.request("initialize", {"protocolVersion": 1, "clientCapabilities": {}})
    new = agent.request("session/new", {"cwd": str(w.root), "mcpServers": [w.entry()]})
    sid = new["result"]["sessionId"]
    agent.request("session/set_config_option", {"sessionId": sid, "configId": "mode", "value": "default"})

    def shell_set(text, approve, write_token):
        rid = agent.next_id
        agent.next_id += 1
        agent.send({"jsonrpc": "2.0", "id": rid, "method": "session/prompt",
                    "params": {"sessionId": sid, "prompt": [{"type": "text", "text": text}]}})
        asked = None
        texts = []
        while True:
            m = agent.read(timeout=30)
            if m is None:
                return asked, None, texts
            if m.get("method") == "session/request_permission":
                asked = m
                tc = m["params"]["toolCall"]
                if write_token:          # what the sidebar does on an allow click for this tool name
                    w.token(tc["toolCallId"], tc["rawInput"]["id"], tc["rawInput"]["value"])
                agent.send({"jsonrpc": "2.0", "id": m["id"], "result": {"outcome": {
                    "outcome": "selected", "optionId": "allow-once" if approve else "reject"}}})
            elif m.get("method") == "session/update":
                u = m["params"]["update"]
                if u.get("sessionUpdate") == "agent_message_chunk":
                    texts.append(u["content"]["text"])
            elif m.get("id") == rid:
                return asked, m, texts

    asked, res, texts = shell_set("shell-set c:bar.persistent false", True, True)
    check(asked and asked["params"]["toolCall"]["name"] == "mcp__caelestia4__shell_settings_set",
          "the agent asks for mcp__caelestia4__shell_settings_set", asked)
    check(res and w.persistent() is False and "Shell answered" in "".join(texts),
          "approved with a token: the setting changed", texts)
    mcp = [json.loads(x) for x in log.read_text().splitlines() if '"_stub":"mcp"' in x]
    check(mcp and mcp[-1]["discover"] == -32601 and mcp[-1]["protocolVersion"] == "2025-11-25"
          and "shell_settings_set" in mcp[-1]["tools"], "the stub's MCP handshake: discover refused, 2025-11-25", mcp)
    asked, res, texts = shell_set("shell-set c:bar.persistent true", True, False)
    check(asked and res and w.persistent() is False and "Shell refused" in "".join(texts),
          "allowed in the agent but no token from the sidebar: nothing changes", texts)
    asked, res, texts = shell_set("shell-set-auto c:bar.persistent true", True, True)
    check(asked is None and res and w.persistent() is False and NOT_APPROVED in "".join(texts),
          "the agent's auto path (no permission request): refused, nothing changes", texts)
    asked, res, texts = shell_set("shell-set c:bar.persistent true", False, False)
    check(asked and res and w.persistent() is False and not [x for x in log.read_text().splitlines()[-3:]
                                                             if '"_stub":"mcp"' in x],
          "rejected in the box: the server is not called", texts)
    agent.close()
    check(not list(w.approvals.iterdir()), "no token is left in the approvals folder", list(w.approvals.iterdir()))


def main():
    with tempfile.TemporaryDirectory(prefix="shell-mcp-") as tmp:
        w = World(Path(tmp))
        handshake(w)
        read_tools(w)
        set_tool(w)
        limits(w)
        with_stub(w)
    if failures:
        print(f"\n{len(failures)} failed:")
        for f in failures:
            print(f"  - {f}")
        sys.exit(1)
    print("shell-mcp tests: OK")


if __name__ == "__main__":
    main()
