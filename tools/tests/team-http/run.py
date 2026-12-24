"""Only loopback in this suite, including when the production connection factory changes."""
import http.client
import http.server
import json
import socket
import ssl
import threading
from pathlib import Path
import runpy
import os
import sys

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[2] / "dots/.config/quickshell/ii/scripts/caelestia4"
SECRET = "synthetic-test-key"
BRIEF = "Q-731\r\nEVID-558 🐦 á /command"
requests = []


class Stub(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append((self.path, self.headers["Authorization"], data))
        self.send_response(self.server.status)
        self.send_header("Location", "/redirect")
        self.send_header("Retry-After", "0")
        self.send_header("Content-Type", self.server.mime)
        self.end_headers()
        self.wfile.write(self.server.body)


def frame(content="", reason=None, model="mistral-medium-3-5", **delta):
    obj = dict(model=model, choices=[dict(index=0, delta=dict(content=content, **delta), finish_reason=reason)])
    return b"data: "+json.dumps(obj).encode()+b"\n\n"


def exercise():
    # The route gate ships closed: no request leaves for a reviewer until the owner has authorized this route. The
    # commit that opens it changes this line too, on purpose.
    controller = (SOURCE.parents[1]/"services/team/TeamController.qml").read_text()
    assert controller.count("readonly property bool httpQualified: false") == 1 and "httpQualified: true" not in controller
    assert controller.count("readonly property bool localQualified: true") == 1
    assert controller.count("const why = singleRefusal();") == 2
    assert controller.count("readonly property bool geminiQualified: false") == 1
    assert "pairEnabled: httpQualified && geminiQualified && review && ai === 1" in controller
    module = runpy.run_path(str(SOURCE/"team-http.py"))
    route = module["review"]
    client = module["connection"]()
    assert client.host == "api.mistral.ai" and client.port == 443
    assert client._context.check_hostname and client._context.verify_mode == ssl.CERT_REQUIRED
    client.close()
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Stub) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        host, port = server.server_address
        original = socket.getaddrinfo

        def local(name, *args, **kwargs):
            assert name == host
            return original(name, *args, **kwargs)
        socket.getaddrinfo = local
        try:
            def run(body, status=200, mime="text/event-stream", brief=BRIEF):
                server.status, server.mime, server.body = status, mime, body
                events = []
                def connect():
                    return http.client.HTTPConnection(host, port, timeout=2)
                result = route({"key": SECRET, "text": brief}, events.append, connect)
                assert SECRET not in repr((events, result))
                return result, "".join(events)
            assert route({"key": SECRET, "text": BRIEF}, print,
                         lambda: http.client.HTTPConnection(host, port, timeout=2),
                         authorize=lambda: False) == "revoked"
            assert not requests
            done = b"data: [DONE]\n\n"
            good = b": ping\n\n"+frame("hello")+frame(" world", "stop")+done
            assert run(frame(SECRET[:8])+frame(SECRET[8:], "stop")+done) == ("invalid-reply", "")
            requests.clear()
            assert run(good) == ("complete", "hello world")
            path, auth, payload = requests.pop()
            assert path == "/v1/chat/completions" and auth == "Bearer "+SECRET
            assert payload == dict(model="mistral-medium-3-5", messages=[dict(role="user", content=BRIEF)],
                                   stream=True, tool_choice="none", max_tokens=768)
            assert run(good, brief="x"*262145)[0] == "invalid" and not requests
            print("PASS exact one-message body, Unicode, key only in header, preflight cap")
            for status, word in [(301,"redirect"), (302,"redirect"), (307,"redirect"), (308,"redirect"),
                                 (401,"unauthorized"), (429,"rate-limit"), (400,"client-error"), (502,"server-error")]:
                assert run(SECRET.encode(), status) == (word, "")
            assert len(requests) == 8
            print("PASS redirects and HTTP errors never followed, retried or reflected")
            for body in [frame("cut"),frame("half","length")+done,frame("x",model="changed")+done,
                         frame("x",tool_calls=[{}])+done, b"data: \xff\n\n", b"x"*70000,
                         frame("x","stop")+frame("late")+done, b"event: bogus\n"+good, done]:
                assert run(body)[0] != "complete"
            assert run(frame("a"*5000, "stop")+done) == ("too-long", "a"*4096)
            assert run(good, mime="text/html")[0] == "invalid-reply"
            for exc, why in [(socket.gaierror(), "dns"),(ssl.SSLError(), "tls"),(ConnectionRefusedError(), "refused"),
                             (TimeoutError(), "timeout"),(ConnectionResetError(), "disconnected")]:
                def fail():
                    raise exc
                assert route({"key": SECRET, "text": BRIEF}, print, fail) == why
            print("PASS incomplete/error streams, tool refusal, model pin, reply limits and connection failures")
        finally:
            socket.getaddrinfo = original
            server.shutdown()


if __name__ == "__main__":
    exercise()
    print("team-http tests: OK")
