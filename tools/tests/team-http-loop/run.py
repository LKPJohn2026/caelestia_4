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
import sys

# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "ci", "sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])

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


class PairHandler(Handler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.posts.append((self.path, self.headers["Authorization"], body))
        text = body["messages"][0]["content"]
        left = self.server.left
        if not left and "PAIR-4" in text:
            self.send_error(401)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        model = "mistral-medium-3-5" if left else "gemini-3.5-flash-lite"
        frame = http_test["frame"]
        if any("PAIR-"+str(n) in text for n in ((3, 6, 7) if left else (5, 7))):
            self.wfile.write(frame("HALF", model=model))
            self.wfile.flush()
            self.connection.settimeout(8)
            self.connection.recv(1)
            return
        self.wfile.write(frame("left" if left else "right", "stop", model)+b"data: [DONE]\n\n")


class StallHandler(Handler):
    """Half an answer, then nothing until the other side goes"""
    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        self.wfile.write(http_test["frame"]("HALF"))
        self.wfile.flush()
        self.connection.settimeout(20)
        try:
            self.connection.recv(1)
        except OSError:
            pass


def prepare(base, server, qml, other=None):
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
    shutil.copyfile(HERE/qml, shell/"shell.qml")
    shutil.copytree(source.parents[1]/"services/team", shell/"services/team")
    # Change the account exactly when the worker asks for its post-connect
    # grant. No test hooks in the installed controller or in the network code.
    controller = shell/"services/team/TeamController.qml"
    src = controller.read_text()
    assert src.count("if (round !== pair || !live(w, Date.now())) return;") == 1
    # The route gate is closed in the shipped file. This copy opens it to reach the transport.
    gate = "readonly property bool httpQualified: false"
    assert src.count(gate) == 1
    src = src.replace("localQualified: true", "localQualified: false").replace(gate, gate.replace("false", "true"))
    if other:
        assert src.count("geminiQualified: false") == 1
        src = src.replace("geminiQualified: false", "geminiQualified: true")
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
    google = 'http.client.HTTPSConnection("generativelanguage.googleapis.com", timeout=20)'
    assert route.count(google) == 1
    route = route.replace(google, f'http.client.HTTPConnection("127.0.0.1", {other.server_port if other else 1}, timeout=5)')
    (scripts/"team-http.py").write_text(route.replace(factory,
        f'http.client.HTTPConnection("127.0.0.1", {server.server_port}, timeout=5)'))
    # The manager double verifies the real shell PID, including from its worker.
    cmd = ['dbus-run-session', '--', 'bash', '-c',
           'echo $$ > "$XDG_RUNTIME_DIR/shell"; exec qs -p "$1" --no-color', 'bash', str(shell)]
    return root, env, cmd, scripts


def exercise(base, server, other=None):
    root, env, cmd, _ = prepare(base, server, "pair.qml" if other else "shell.qml", other)
    proc = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=40)
    out = proc.stdout.decode()
    assert "synthetic-test-key" not in out and "Q-731" not in out
    if other:
        print("\n".join(line for line in out.splitlines() if "PAIRTEXT" not in line)[-2600:])
        assert not proc.returncode and "PAIR DONE 0" in out and "FAIL" not in out
        previews = [base64.b64decode(l.split("PAIRTEXT ")[1]).decode() for l in out.splitlines() if "PAIRTEXT " in l]
        assert len(previews) == 7
        for site, sender, path, model in [
            (server, "mistral", "/v1/chat/completions", "mistral-medium-3-5"),
            (other, "gemini", "/v1beta/openai/chat/completions", "gemini-3.5-flash-lite")
        ]:
            expected = previews if site is other else [previews[0], *previews[2:]]
            assert len(site.posts) == len(expected)
            for (actual, auth, body), text in zip(site.posts, expected):
                assert actual == path and auth == "Bearer test-"+sender
                assert body["model"] == model and body["messages"] == [{"role": "user", "content": text}]
            assert "test-"+sender not in out
        assert not json.loads((root/"caelestia4-temp/team/state.json").read_text())["runs"]
        print("PASS exactly the preview on each route, independent headers, no third request")
        return
    if proc.returncode or "HTTP DONE fails=0" not in out:
        print("\n".join(line for line in out.splitlines() if "PAIRTEXT" not in line)[-2600:])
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


# The panic key during a review: the shell's own stop and the emergency sweep run at the same time. Here the sweep waits
# for the shell's stop to be over, at each place where that can happen, and then goes on or dies. After a sweep that died
# the panic key is the way to try again, and then the shell's own check and the new sweep meet in the same way.
WAITS = """
def wait_for(fd, test):
    while True:
        with contextlib.suppress(ValueError): # no lock here: the file can be replaced while it is read
            if test(snapshot(fd)): return
        time.sleep(.005)


def after_stop(fd):
    wait_for(fd, lambda s: not s["runs"])
    time.sleep(.5)


def first(fd):
    with contextlib.suppress(FileExistsError):
        os.close(os.open("first", os.O_CREAT | os.O_EXCL, 0o600, dir_fd=fd))
        return True
    return False


"""
BEGIN = "    whole = mode in (\"panic\", \"startup\")\n"
REVOKED = "        revoked_at = s[\"revision\"]\n"
STARTUP = "        if mode == \"startup\":\n"
DIES = "        if mode == \"panic\": after_stop(fd); os.kill(os.getpid(), 9)\n"
ORDERS = {
    "the shell's stop ends before the sweep": ({BEGIN: "    if mode == \"panic\": after_stop(fd)\n"}, ["stopping", "ready"]),
    "the shell's stop ends during the sweep": ({REVOKED: "        if mode == \"panic\": after_stop(fd)\n"},
                                               ["stopping", "ready"]),
    "the sweep dies": ({REVOKED: DIES}, ["stopping", "unconfirmed"]),
    "the sweep dies, then a retry": ({
        BEGIN: "    again = mode == \"panic\" and not first(fd)\n"
               "    if again: wait_for(fd, lambda s: not s[\"blocked\"])\n",
        # The shell's check answers while the new sweep is at work
        STARTUP: "            result = sweep(fd, now()+6, mode, args[0])\n"
                 "            wait_for(fd, lambda s: s[\"blocked\"])\n"
                 "            return result\n",
        REVOKED: "        if again: time.sleep(.5)\n"+DIES.replace("if mode == \"panic\"", "elif mode == \"panic\""),
    }, ["stopping", "unconfirmed", "checking", "ready"]),
}


def panics(tmp, server):
    runs = []
    for i, (name, (extra, states)) in enumerate(ORDERS.items()):
        base = tmp/str(i)
        base.mkdir()
        _, env, cmd, scripts = prepare(base, server, "panic.qml")
        env["HTTP_RETRY"] = str(int("checking" in states))
        helper = scripts/"team-workers.py"
        text = helper.read_text()
        for line, more in extra.items():
            assert text.count(line) == 1
            text = text.replace(line, line+more)
        assert text.count("def sweep(") == 1
        helper.write_text(text.replace("def sweep(", WAITS.lstrip()+"def sweep("))
        runs.append((name, states, subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)))
    try:
        for name, states, proc in runs:
            out = proc.communicate(timeout=60)[0].decode()
            seen = [line.split("CLEANUP ")[1] for line in out.splitlines() if "CLEANUP " in line]
            assert proc.returncode == 0 and seen == states, (name, seen, out[-2600:])
            print(f"PASS {name}: {', '.join(states)}")
    finally:
        for _, _, proc in runs:
            if proc.poll() is None:
                proc.kill()
                proc.wait()


with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        exercise(Path(tmp), server)
    finally:
        server.shutdown()
with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), PairHandler) as left, \
        http.server.ThreadingHTTPServer(("127.0.0.1", 0), PairHandler) as right:
    for site in (left, right):
        site.left, site.posts = site is left, []
        threading.Thread(target=site.serve_forever, daemon=True).start()
    try:
        exercise(Path(tmp), left, right)
    finally:
        left.shutdown()
        right.shutdown()
with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), StallHandler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        panics(Path(tmp), server)
    finally:
        server.shutdown()
print("SMOKE OK")
print("team-http-loop tests: OK")
