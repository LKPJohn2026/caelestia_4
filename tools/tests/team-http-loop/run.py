"""A real shell, supervisor and worker with a disposable manager and a loopback-only HTTP connection."""
import base64
import http.server
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import threading

HERE = Path(__file__).resolve().parent
workers = runpy.run_path(str(HERE.parent/"team-workers/run.py"))
http_test = runpy.run_path(str(HERE.parent/"team-http/run.py"))
requests = []


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append((self.headers.get("Authorization"), body))
        frame = http_test["frame"]
        if len(requests) == 5:
            return
        if len(requests) == 6:
            self.send_error(429)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        try:
            if len(requests) != 2:
                self.wfile.write(frame("HALF"))
                self.wfile.flush()
                self.connection.settimeout(5)
                if self.connection.recv(1) == b"":
                    return
            self.wfile.write(frame("FINISH", "stop")+b"data: [DONE]\n\n")
        except OSError:
            pass


def exercise(base, server):
    shell = base/"shell"
    root = base/"run"
    env = dict(HOME=str(base/"home"), XDG_RUNTIME_DIR=str(root), PATH=str(base/"bin")+":"+os.environ["PATH"],
               LANG="C.UTF-8", QT_QPA_PLATFORM="offscreen", QS_DISABLE_CRASH_HANDLER="1",
               HTTPS_PROXY="http://127.0.0.1:1", HTTP_PROXY="http://127.0.0.1:1",
               **{f"XDG_{k.upper()}_HOME":str(base/k) for k in ("cache","config","data","state")})
    install = workers["install"]
    install.__globals__.update(base=base, root=root, env=env)
    install()
    source = workers["SOURCE"]
    shutil.copytree(HERE.parent/"team-loop/stubs", shell)
    shutil.copyfile(HERE/"shell.qml", shell/"shell.qml")
    shutil.copytree(source.parents[1]/"services/team", shell/"services/team")
    # Change the account exactly when the worker asks for its post-connect
    # grant. No test hooks in the installed controller or in the network code.
    controller = shell/"services/team/TeamController.qml"
    src = controller.read_text()
    assert src.count("if (round !== pair || !live(w, Date.now())) return;") == 1
    # The route gate is closed in the shipped file. This copy opens it to reach the transport.
    gate = "readonly property bool httpQualified: false"
    assert src.count(gate) == 1
    src = src.replace(gate, gate.replace("false", "true"))
    controller.write_text(src.replace("    id: root", "    id: root\n    property var onGrant: null", 1)
                          .replace("if (round !== pair || !live(w, Date.now())) return;",
                                   "if (frame?.confirm && root.onGrant) root.onGrant();\n"
                                   "            if (round !== pair || !live(w, Date.now())) return;"))
    scripts = shell/"scripts/caelestia4"
    scripts.mkdir(parents=True)
    for name in ("team-workers.py","agent-panic.py"):
        shutil.copyfile(base/name, scripts/name)
    if (source/"team-room.py").exists():
        shutil.copyfile(source/"team-room.py", scripts/"team-room.py")
    route = (source/"team-http.py").read_text()
    factory = 'http.client.HTTPSConnection("api.mistral.ai", timeout=20)'
    assert route.count(factory) == 1
    (scripts/"team-http.py").write_text(route.replace(factory,
        f'http.client.HTTPConnection("127.0.0.1", {server.server_port}, timeout=5)'))
    # The manager double verifies the real shell PID, including from its worker.
    cmd = ['dbus-run-session', '--', 'bash', '-c',
           'echo $$ > "$XDG_RUNTIME_DIR/shell"; exec qs -p "$1" --no-color', 'bash', str(shell)]
    proc = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=40)
    out = proc.stdout.decode()
    assert "synthetic-test-key" not in out and "Q-731" not in out
    if proc.returncode or "HTTP DONE fails=0" not in out:
        print(out[-2600:])
        raise AssertionError("offscreen review failed")
    print("\n".join(l for l in out.splitlines() if "PASS " in l))
    previews = [base64.b64decode(l.split("PREVIEW ")[1]).decode() for l in out.splitlines() if "PREVIEW " in l]
    assert len(previews) == 10 and len(set(previews)) == 1
    env["HTTP_RELOAD"] = "1"
    proc = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=20)
    assert proc.returncode == 0 and b"HTTP RECOVERED" in proc.stdout, proc.stdout[-1200:]
    print("PASS reload without replay")
    assert len(requests) == 8, len(requests)
    for auth, body in requests:
        assert auth == "Bearer synthetic-test-key" and body == requests[0][1]
        assert len(body["messages"]) == 1
        text = body["messages"][0]["content"]
        assert text == previews[0]
        assert text.count("Q-731") == text.count("EVID-558") == 1 and "ANS-327" not in text
    for f in root.rglob("*"):
        if f.is_file():
            assert not any(marker in f.read_bytes() for marker in (b"Q-731", b"synthetic-test-key", b"HALF"))
    assert not json.loads((root/"caelestia4-temp/team/state.json").read_text())["runs"]


with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        exercise(Path(tmp), server)
    finally:
        server.shutdown()
print("SMOKE OK")
print("team-http-loop tests: OK")
