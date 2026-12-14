"""Local, synthetic Ollama API, including preflight and end-of-stream checks."""
import http.server
import json
from pathlib import Path
import runpy
import threading

source = Path(__file__).resolve().parents[3]/"dots/.config/quickshell/ii/scripts/caelestia4/team-ollama.py"
route = runpy.run_path(str(source))
model = route["MODEL"]
digest = route["DIGEST"]
brief = "What is 2 + 2? 🔎"
seen = []
mode = "ok"


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def answer(self, data, mime="application/json", status=200):
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        assert self.path == "/api/tags" and not self.headers.get("Authorization")
        item = dict(name=model, model=model, digest=digest, details=dict(format="gguf"))
        if mode == "changed" or (mode == "swap" and seen):
            item["digest"] = "other"
        if mode == "remote":
            item["remote_host"] = "remote.invalid"
        self.answer(json.dumps(dict(models=[item])).encode())

    def do_POST(self):
        assert self.path == "/api/chat" and not self.headers.get("Authorization")
        seen.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
        msg = dict(role="assistant", content="4")
        if mode in ("thinking", "tool_calls"):
            msg[mode] = "no"
        frame = dict(model=model, message=msg, done=False)
        if mode == "cloud-frame":
            frame.update(remote_host="remote.invalid", remote_model="other")
        if mode == "thought":
            msg["content"] = "<thi"
        if mode == "error":
            frame["error"] = "no"
        if mode == "other":
            frame["model"] = "different"
        data = json.dumps(frame).encode()+b"\n"
        if mode != "eof":
            frame.update(done=True, done_reason="length" if mode == "length" else "stop",
                         message=dict(role="assistant", content="nk>4</think>" if mode == "thought" else ""))
            data += json.dumps(frame).encode()+b"\n"
        self.answer(data, "application/x-ndjson", 307 if mode == "redirect" else 200)


with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    fn = route["review"]
    real = fn.__globals__["connection"]()
    assert real.host == "127.0.0.1" and real.port == 11434
    fn.__globals__["connection"] = lambda: http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=3)
    try:
        for mode, expected in (("ok", "complete"), ("remote", "model-unavailable"), ("changed", "model-unavailable"),
                               ("swap", "model-unavailable"), ("revoked", "revoked"), ("length", "incomplete"),
                               ("eof", "incomplete"), ("redirect", "redirect"), ("other", "invalid-reply"),
                               ("thinking", "invalid-reply"), ("tool_calls", "invalid-reply"), ("error", "invalid-reply"),
                               ("cloud-frame", "invalid-reply"), ("thought", "invalid-reply"), ("large", "invalid")):
            seen.clear()
            reply = []
            actual = fn({"text": "ế"*2500 if mode == "large" else brief}, reply.append, lambda: mode != "revoked", lambda: None)
            assert actual == expected, (mode, actual)
            if mode in ("changed", "remote", "revoked", "large"):
                assert not seen
            else:
                assert seen == [dict(model=model, stream=True, think=False, messages=[dict(role="user", content=brief)],
                                     options=dict(num_ctx=8192, num_predict=768))]
            if mode in ("cloud-frame", "thought"):
                assert not reply
            if mode == "ok":
                assert reply == ["4"]
            print("PASS", mode)
    finally:
        server.shutdown()
