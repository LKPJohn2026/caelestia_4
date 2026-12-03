#!/usr/bin/env python3
"""caelestia4: the shell's own settings tools, as a small MCP server for an ACP agent in the sidebar.

Usage: shell-mcp.py --approvals DIR

The sidebar (services/acp/AcpClient.qml) names this server in session/new when ai.acp.shellTools is on; the agent
starts it and talks newline-delimited JSON-RPC over stdio. Three tools, each running settings.py beside this file
(argv, never a shell, 10 s at most):
  shell_settings_find {text}       settings.py list --json TEXT, the first 40 entries
  shell_settings_get  {id}         settings.py get ID --json
  shell_settings_set  {id, value}  settings.py set ID VALUE, only with the sidebar's approval for this one call
settings.py's own refusals (protected keys, commands, paths, safeguards) stand as they are.

Why an approval file: an agent can stop asking ("always" answers, its auto mode), but each change of the shell's
settings must still be approved by a click. When the user allows the agent's permission request for
mcp__caelestia4__shell_settings_set, the sidebar writes DIR/<toolCallId>.json = {"id", "value", "expires"} (expires
in seconds since the epoch, 120 s ahead; the folder 0700, the file 0600). A call names its toolCallId in
params._meta["claudecode/toolUseId"]; the file is taken (renamed, then read and deleted, so it serves one call
only) and the change runs only when its id and value are the call's and it has not expired. No toolUseId, no file,
or a file that does not match: refused, and nothing is changed.

Lines over 1 MiB are not read (a request among them is answered with an error when its id can be found); answers
are kept under 64 KiB. Nothing is logged: the arguments can hold anything. Standard library only; run as python3 -I.
"""
import json
import os
import re
import secrets
import stat
import subprocess
import sys
import time
from pathlib import Path

VERSION = "1"
SETTINGS = Path(__file__).resolve().parent / "settings.py"
PROTOCOLS = ("2025-11-25", "2025-06-18", "2025-03-26")
DEFAULT_PROTOCOL = "2025-06-18"
MAX_LINE = 1024 * 1024
MAX_ANSWER = 64 * 1024
FIND_LIMIT = 40
RUN_TIMEOUT = 10
TOOL_USE_ID = re.compile(r"[A-Za-z0-9_-]{1,128}\Z")
MAX_TOKEN_AHEAD = 300            # seconds: a token that lives longer than this was not written by the sidebar
NOT_APPROVED = "Not approved in the sidebar. Each change is approved there, one by one."
CUT = "\n[... cut ...]"

TOOLS = [
    {"name": "shell_settings_find",
     "description": "Find shell settings whose id, title or keywords match a text. Returns id, type, value, title "
                    "and the settings page, at most 40 entries.",
     "inputSchema": {"type": "object", "properties": {"text": {"type": "string", "description": "Words to look for"}},
                     "required": ["text"], "additionalProperties": False},
     "annotations": {"readOnlyHint": True}},
    {"name": "shell_settings_get",
     "description": "Read the current value of one shell setting by its id (for example e4:bar.autoHide.enable).",
     "inputSchema": {"type": "object", "properties": {"id": {"type": "string", "description": "The setting's id"}},
                     "required": ["id"], "additionalProperties": False},
     "annotations": {"readOnlyHint": True}},
    {"name": "shell_settings_set",
     "description": "Change one shell setting. The user approves each change in the sidebar; protected settings "
                    "(commands, paths, locking, the assistant's own) are refused.",
     "inputSchema": {"type": "object", "properties": {"id": {"type": "string", "description": "The setting's id"},
                                                      "value": {"type": "string", "description": "The new value"}},
                     "required": ["id", "value"], "additionalProperties": False},
     "annotations": {"readOnlyHint": False, "destructiveHint": False}},
]
LIMITS = {"text": 200, "id": 200, "value": 4000}


def encode(msg):
    return (json.dumps(msg, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")


def tool_result(rid, text, is_error=False):
    """A tools/call answer; text that would make the line longer than 64 KiB is cut, with a marker."""
    def line_with(body):
        return encode({"jsonrpc": "2.0", "id": rid,
                       "result": {"content": [{"type": "text", "text": body}], "isError": is_error}})

    line = line_with(text)
    if len(line) <= MAX_ANSWER:
        return line
    # JSON escapes make the line longer than the text by up to 6 times: find the longest start that fits
    lo, hi = 0, min(len(text), MAX_ANSWER)
    while lo < hi:
        mid = (lo + hi + 1) // 2
        if len(line_with(text[:mid] + CUT)) <= MAX_ANSWER:
            lo = mid
        else:
            hi = mid - 1
    return line_with(text[:lo] + CUT)


def error_line(rid, code, message):
    return encode({"jsonrpc": "2.0", "id": rid, "error": {"code": code, "message": message}})


def run_settings(args):
    """settings.py with argv (-- before the user's words, so a value like -1 is not read as a flag)."""
    try:
        p = subprocess.run([sys.executable, "-I", str(SETTINGS), *args], stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=RUN_TIMEOUT)
    except subprocess.TimeoutExpired:
        return 1, "", "settings.py took too long"
    except OSError as e:
        return 1, "", f"settings.py could not run: {e.strerror}"
    return p.returncode, p.stdout, p.stderr


class Approvals:
    def __init__(self, folder):
        self.folder = Path(folder) if folder else None

    def folder_ok(self):
        """The folder the sidebar made: ours, a real folder, not open to others."""
        try:
            st = os.lstat(self.folder)
        except (OSError, TypeError):
            return False
        return stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid() and not st.st_mode & 0o077

    def take(self, tool_use_id):
        """The token for this call, or None. Taken by a rename first, so one token serves one call only."""
        if self.folder is None or not isinstance(tool_use_id, str) or not TOOL_USE_ID.match(tool_use_id):
            return None
        if not self.folder_ok():
            return None
        src = self.folder / f"{tool_use_id}.json"
        taken = self.folder / f".taken-{os.getpid()}-{secrets.token_hex(8)}"
        try:
            os.rename(src, taken)
        except OSError:
            return None
        try:
            fd = os.open(taken, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
        except OSError:
            self.discard(taken)
            return None
        try:
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o077 or st.st_size > 65536:
                return None
            with os.fdopen(fd, "rb", closefd=False) as f:
                data = json.loads(f.read(65537).decode("utf-8"))
        except (OSError, ValueError, UnicodeDecodeError):
            return None
        finally:
            os.close(fd)
            self.discard(taken)
        return data if isinstance(data, dict) else None

    @staticmethod
    def discard(path):
        try:
            os.unlink(path)
        except OSError:
            pass


def approved(token, setting, value):
    if not token:
        return False
    expires = token.get("expires")
    if isinstance(expires, bool) or not isinstance(expires, (int, float)):
        return False
    now = time.time()
    if not now < expires <= now + MAX_TOKEN_AHEAD:
        return False
    return (isinstance(token.get("id"), str) and isinstance(token.get("value"), str)
            and token["id"] == setting and token["value"] == value)


def arguments(params, names):
    args = params.get("arguments")
    if not isinstance(args, dict):
        return None, "arguments must be an object"
    out = []
    for name in names:
        v = args.get(name)
        if not isinstance(v, str):
            return None, f"{name} must be a string"
        if len(v) > LIMITS[name] or "\0" in v:
            return None, f"{name} is too long"
        out.append(v)
    extra = set(args) - set(names)
    if extra:
        return None, "unknown argument: " + ", ".join(sorted(extra))[:100]
    return out, ""


def call_tool(rid, params, approvals):
    name = params.get("name")
    if name == "shell_settings_find":
        got, why = arguments(params, ["text"])
        if got is None:
            return tool_result(rid, why, True)
        text = got[0].strip()
        code, out, err = run_settings(["list", "--json", "--", text] if text else ["list", "--json"])
        if code != 0:
            return tool_result(rid, err.strip() or "settings.py failed", True)
        try:
            entries = json.loads(out)
        except ValueError:
            return tool_result(rid, "settings.py gave no list", True)
        shown = entries[:FIND_LIMIT]
        text_out = json.dumps(shown, ensure_ascii=False, indent=1)
        if len(entries) > FIND_LIMIT:
            text_out += f"\n({len(entries) - FIND_LIMIT} more; use more words to narrow it down)"
        if not entries:
            text_out = "No setting matches."
        return tool_result(rid, text_out)
    if name == "shell_settings_get":
        got, why = arguments(params, ["id"])
        if got is None:
            return tool_result(rid, why, True)
        code, out, err = run_settings(["get", "--json", "--", got[0]])
        return tool_result(rid, (out if code == 0 else err).strip() or "settings.py failed", code != 0)
    if name == "shell_settings_set":
        got, why = arguments(params, ["id", "value"])
        if got is None:
            return tool_result(rid, why, True)
        setting, value = got
        meta = params.get("_meta")
        tool_use_id = meta.get("claudecode/toolUseId") if isinstance(meta, dict) else None
        # The token is taken whatever the outcome: a call that does not match it uses it up (fail closed)
        if not approved(approvals.take(tool_use_id), setting, value):
            return tool_result(rid, NOT_APPROVED, True)
        code, out, err = run_settings(["set", "--", setting, value])
        return tool_result(rid, (out if code == 0 else err).strip() or "settings.py failed", code != 0)
    return error_line(rid, -32602, "Unknown tool")


PLAIN_ID = rb'(-?\d{1,15}|"[A-Za-z0-9._:/-]{1,128}")'
# "id" as a key of the outer object: before any nested { or [ at the start, or as the last key at the end (Claude
# Code writes it last: {"method":...,"params":{...},"jsonrpc":"2.0","id":2})
HEAD_ID = re.compile(rb'\s*\{(?:[^{}\[\]"]|"(?:[^"\\]|\\.)*")*?"id"\s*:\s*' + PLAIN_ID, re.S)
TAIL_ID = re.compile(rb'[,{]\s*"id"\s*:\s*' + PLAIN_ID + rb'\s*\}\s*\Z')


def top_level_id(head, tail):
    """The top-level "id" of a line too long to read, when it is plain (a number or a short string), else None."""
    m = HEAD_ID.match(head) or TAIL_ID.search(tail)
    return json.loads(m.group(1).decode()) if m else None


def handle(msg, approvals):
    if not isinstance(msg, dict) or msg.get("jsonrpc") != "2.0":
        return error_line(None, -32600, "Invalid request")
    method, rid = msg.get("method"), msg.get("id")
    has_id = "id" in msg and rid is not None
    if not isinstance(method, str):
        return b""                                  # a response to nothing we sent: ignored
    if not has_id:
        return b""                                  # notifications/* and the rest: nothing to answer
    params = msg.get("params") if isinstance(msg.get("params"), dict) else {}
    if method == "initialize":
        wanted = params.get("protocolVersion")
        return encode({"jsonrpc": "2.0", "id": rid, "result": {
            "protocolVersion": wanted if wanted in PROTOCOLS else DEFAULT_PROTOCOL,
            "capabilities": {"tools": {}}, "serverInfo": {"name": "caelestia4", "version": VERSION}}})
    if method == "ping":
        return encode({"jsonrpc": "2.0", "id": rid, "result": {}})
    if method == "tools/list":
        return encode({"jsonrpc": "2.0", "id": rid, "result": {"tools": TOOLS}})
    if method == "tools/call":
        return call_tool(rid, params, approvals)
    return error_line(rid, -32601, "Method not found")


def serve(approvals, infd=0, outfd=1):
    buf = bytearray()
    dropping = False
    head = tail = b""

    def write(data):
        view = memoryview(data)
        while view:
            view = view[os.write(outfd, view):]

    def line_done(line):
        text = bytes(line).rstrip(b"\r")
        if not text.strip():
            return
        try:
            msg = json.loads(text.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            write(error_line(None, -32700, "Parse error"))
            return
        out = handle(msg, approvals)
        if out:
            write(out)

    while True:
        try:
            chunk = os.read(infd, 65536)
        except OSError:
            break
        if not chunk:
            break
        start = 0
        while start < len(chunk):
            nl = chunk.find(b"\n", start)
            piece = chunk[start:] if nl < 0 else chunk[start:nl]
            if dropping:
                tail = (tail + piece)[-256:]
            elif len(buf) + len(piece) > MAX_LINE:
                head = bytes(buf[:4096]) + piece[:max(0, 4096 - len(buf))]
                tail = (bytes(buf[-256:]) + piece)[-256:]
                buf = bytearray()
                dropping = True
            else:
                buf += piece
            if nl < 0:
                break
            if dropping:
                rid = top_level_id(head, tail.rstrip(b"\r"))
                if rid is not None:
                    write(error_line(rid, -32600, "Request too large"))
                dropping, head, tail = False, b"", b""
            else:
                line_done(buf)
                buf = bytearray()
            start = nl + 1


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) != 2 or argv[0] != "--approvals" or not os.path.isabs(argv[1]):
        print("usage: shell-mcp.py --approvals DIR (an absolute path)", file=sys.stderr)
        return 2
    try:
        serve(Approvals(argv[1]))
    except BrokenPipeError:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
