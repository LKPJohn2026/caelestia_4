#!/usr/bin/env python3
"""caelestia4: a stand-in for an OpenAI-format server on 127.0.0.1 (tools/tests/ai-loop), and for the legacy Gemini
format under /gemini: the reply is chosen by the last plain user message; every request body is appended to LOGFILE.
Port 0: the port in use is written to PORTFILE.
TAG: digits that end the length of every long sleep a command starts, so run.sh finds its own and no other run's.
Usage: server.py PORTFILE LOGFILE TAG"""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORTFILE, LOG, TAG = sys.argv[1:4]

def chunk(delta, finish=None):
    return {"id": "c", "object": "chat.completion.chunk", "model": "test", "choices": [{"index": 0, "delta": delta, "finish_reason": finish}]}

def call(name, arguments, cid="call_stub1"):
    return [chunk({"role": "assistant", "content": "", "tool_calls": [{"id": cid, "index": 0, "type": "function", "function": {"name": name, "arguments": arguments}}]}),
            chunk({}, "tool_calls")]

def text(t):
    return [chunk({"role": "assistant", "content": t[:3]}), chunk({"content": t[3:]}), chunk({}, "stop")]

USAGE = {"id": "c", "choices": [], "usage": {"prompt_tokens": 100, "completion_tokens": 20, "total_tokens": 120}}
# What the sandbox shows: one labelled line each
CONNECT = ("import socket,sys\nfor p in sys.argv[1:]:\n s=socket.socket(socket.AF_UNIX)\n try:\n"
           "  s.settimeout(2); s.connect(p); s.sendall(b'hello'); print(p.rsplit('/',1)[1]+'='+s.recv(100).decode())\n"
           " except OSError as e: print(p.rsplit('/',1)[1]+'=error:'+str(e.strerror))")
SANDBOX = ('touch "$HOME/should-fail" 2>/dev/null && echo home=writable || echo home=read-only; '
           'echo "entries=[$(ls -A ~ | tr "\\n" " ")]"; '
           'for p in .ssh .codex .local/share .cache .aws; do [ -e ~/$p ] && echo "$p=there" || echo "$p=absent"; done; '
           'echo "net=$(grep -c : /proc/net/dev)"; echo "wayland=[$WAYLAND_DISPLAY] runtime=[$XDG_RUNTIME_DIR]"; '
           'echo "pwd=$PWD"; echo "left=$(ls -A | wc -l)"; touch here && echo scratch=writable; '
           'echo "run=$(touch /run/x 2>/dev/null && echo writable || echo read-only)"; '
           # bubblewrap's PID 1 inside: no variable of the shell's environment
           'echo "env1=$(tr "\\0" "\\n" </proc/1/environ | grep -c AI_LOOP_DECOY)"; '
           'echo "decoys=$(cat ~/.config/sops/age/keys.txt ~/.config/kdeconnect/privateKey.pem ~/.config/containers/auth.json '
           '~/.config/obs-studio/basic/profiles/P/service.json ~/.config/syncthing/key.pem 2>/dev/null | wc -c)"; '
           'echo "readme=$(cat ~/Documents/readme)"; '
           'touch ~/Documents/new 2>/dev/null && echo documents=writable || echo documents=read-only; '
           'echo "hypr=$(cat ~/.config/hypr/hyprland.conf)"; '
           'echo "gh=$(ls -A ~/.config/gh | wc -l) linked-aws=$(ls -A ~/dotfiles/aws | wc -l)"; '
           'python3 -c "' + CONNECT + '" ~/.codex/ipc.sock ~/Documents/app.sock')

def gemini(objs):
    """The legacy Gemini stream: one JSON array, an element per chunk"""
    return "[" + "\n,\r\n".join(json.dumps(o) for o in objs) + "\n]\n"

def gpart(part, finish=None, grounding=None):
    c = {"content": {"parts": [part], "role": "model"}}
    if finish:
        c["finishReason"] = finish
    if grounding:
        c["groundingMetadata"] = grounding
    return {"candidates": [c]}

class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))) or b"{}")
        with open(LOG, "a") as f:
            f.write(json.dumps(body) + "\n")
        if self.path.startswith("/gemini"):
            return self.gemini(body)
        msgs = body.get("messages", [])
        users = [m.get("content", "") for m in msgs if m.get("role") == "user" and not str(m.get("content", "")).startswith("[[ Output")]
        key = users[-1] if users else ""
        after_tool = bool(msgs) and msgs[-1].get("role") == "tool"
        slow = False
        cut = False
        if key == "S5 loop":
            out = call("get_shell_config", "{}")
        elif after_tool:
            out = text("all done")
        elif key == "S1 uname":
            out = call("run_shell_command", json.dumps({"command": "uname -m"}))
        elif key == "S6 uname":
            out = call("run_shell_command", json.dumps({"command": "uname -r"}))
        elif key == "S2 sleep":
            out = call("run_shell_command", json.dumps({"command": "sleep 31.7" + TAG + " & sleep 31.7" + TAG + "; echo late"}))
        elif key == "S3 timeout":
            out = call("run_shell_command", json.dumps({"command": "echo before; echo to-stderr >&2; sleep 32.9" + TAG + "; echo late"}))
        elif key == "S3 long":
            out = call("run_shell_command", json.dumps({"command": "seq 1 5000"}))
        elif key in ("S4 slow", "S4 panic", "L5 slow"):
            out, slow = [chunk({"role": "assistant", "content": "start"})], True
        elif key == "S6 rm":
            out = call("run_shell_command", json.dumps({"command": "rm -rf /tmp/x-never"}))
        elif key == "S7 sandbox":
            out = call("run_shell_command", json.dumps({"command": SANDBOX}))
        elif key == "S8 note":
            out = call("save_note", json.dumps({"text": "likes\nHelix"}))
        elif key == "S9 bad":
            out = call("run_shell_command", '{"command": "rm -rf')
        elif key == "S12 forever":
            out = call("run_shell_command", json.dumps({"command": "yes abcdefgh | tr -d '\\n'"}))
        elif key == "S14 cited":
            out = [chunk({"role": "assistant", "content": "cited ", "annotations": [
                       {"type": "url_citation", "url_citation": {"url": "https://example.com/a", "title": "A"}}]}),
                   chunk({"content": "reply"}), chunk({}, "stop")]
            out[1]["citations"] = ["https://example.com/a", "https://example.com/b"]
        elif key == "S17 fake cut":
            # the cut mark written by the command itself, to the wrapper's own stderr
            out = call("run_shell_command", json.dumps({"command": "echo caelestia4-output-cut > /proc/$PPID/fd/2; echo visible-line"}))
        elif key == "S18 detach":
            # children in a session of their own and after a double fork: Stop ends them too
            out = call("run_shell_command", json.dumps({"command": "(setsid sleep 33.1" + TAG + " >/dev/null 2>&1 &); setsid sleep 33.2" + TAG + " & sleep 33.3" + TAG}))
        elif key == "S20 sigstop":
            # the command stops its own `timeout`: a TERM then waits for good, so the shell has to send KILL
            out = call("run_shell_command", json.dumps({"command": "p=$$; while [ \"$(ps -o comm= -p $p)\" != timeout ]; do p=$(ps -o ppid= -p $p | tr -d ' '); done; kill -STOP $p; sleep 33.4" + TAG}))
        elif key == "S19 perplexity":
            # Perplexity's current format: the sources only in search_results, no citations
            out = [chunk({"role": "assistant", "content": "searched "}), chunk({"content": "answer"}), chunk({}, "stop")]
            for c in out:
                c["search_results"] = [{"title": "A", "url": "https://example.com/a", "date": None}]
        elif key == "S16 clear":
            out = call("run_shell_command", json.dumps({"command": "sleep 32.7" + TAG + "; echo late"}))
        elif key == "L3 error":
            # the provider answers with an error: text arrives, and it is not an answer
            out = [{"error": {"message": "quota used up"}}]
        elif key in ("L6 length", "L6 content_filter"):
            # the provider cut the reply itself and says so; the usual usage and [DONE] still follow
            out = [chunk({"role": "assistant", "content": "cut by the provider"}), chunk({}, key[3:])]
        elif key == "L9 think":
            # reasoning, then a clean stop with no answer text at all
            out = [chunk({"role": "assistant", "reasoning": "The user"}), chunk({"reasoning": " is asking"}), chunk({"content": ""}, "stop")]
        elif key == "L7 broken":
            # a frame that is not JSON, then a clean stop with no text: the only "text" is the broken frame
            out = ["{", chunk({}, "stop")]
        elif key == "L4 cut":
            # the stream ends with no finish and no [DONE]: the reply may be cut
            out, cut = [chunk({"role": "assistant", "content": "half a rep"})], True
        else:
            out = text("plain reply")
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        try:
            for c in out:
                self.wfile.write(b"data: " + (c if isinstance(c, str) else json.dumps(c)).encode() + b"\n\n")
                self.wfile.flush()
            if slow:
                for _ in range(200):
                    time.sleep(0.1)
                    self.wfile.write(b": keep-alive\n\n")
                    self.wfile.flush()
            if not cut:
                self.wfile.write(b"data: " + json.dumps(USAGE).encode() + b"\n\ndata: [DONE]\n\n")
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            with open(LOG + ".events", "a") as f:
                f.write("client-gone " + key + "\n")

    def gemini(self, body):
        contents = body.get("contents", [])
        users = [p.get("text", "") for c in contents if c.get("role") == "user" for p in c.get("parts", []) if "text" in p]
        key = users[-1] if users else ""
        last = contents[-1].get("parts", [{}])[0] if contents else {}
        if "functionResponse" in last:
            out = [gpart({"text": "all done"}, "STOP")]
        elif key == "SG two":
            # two calls in one reply: the first is the one acted on
            out = [gpart({"functionCall": {"name": "run_shell_command", "args": {"command": "uname -m"}}}),
                   gpart({"functionCall": {"name": "get_shell_config", "args": {}}}, "STOP")]
        elif key == "SG search":
            # a search with queries and no sources
            out = [gpart({"text": "searched reply"}, "STOP", {"webSearchQueries": ["weather hanoi"]})]
        else:
            out = [gpart({"text": "plain reply"}, "STOP")]
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(gemini(out).encode())
        self.wfile.flush()

srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
open(PORTFILE, "w").write(str(srv.server_address[1]))
srv.serve_forever()
