"""caelestia4: Send in the Review box, end to end and offline.

The real AiReviewBox.qml, AssistantReview.qml, ReviewList.qml and TeamController.qml in an offscreen shell, with the
real review supervisor and worker (team-workers.py, team-http.py) under the stand-in service manager of
tools/tests/team-workers, and a loopback server where the provider would be. Two things are changed in the copies,
and only there: the route gate is opened, and the worker's connection goes to the loopback server. The key is a
made-up one in a stub key store. Nothing here can reach the network: the proxy variables point at a closed port and
the only connection the worker can make is the substituted one.
What it shows: the text on the wire is the text the box showed; a second opinion carries no byte of the answer and
a check carries only the selected part; a consent does not outlive a change of the key, the chat, the policy or the
preview, and a review ended by such a change says whether anything had left; a stalled reply can be stopped
and stays labelled; a refusal by the provider and a reply that looks like
markup or a tool call are shown as plain words; nothing is written to the room log or left in the runtime folder.
"""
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
TESTS = HERE.parent
workers = runpy.run_path(str(TESTS/"team-workers/run.py"))
frame = runpy.run_path(str(TESTS/"team-http/run.py"))["frame"]
KEY1, KEY2 = "synthetic-key-one", "synthetic-key-two"
TOOLISH = '<a href="x">click</a> {"tool_calls":[{"name":"run"}]} [Allow]'
requests = []


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append((self.headers.get("Authorization"), body))
        n = len(requests)
        if n == 4:
            self.send_error(401)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        try:
            if n in (3, 6, 7):  # half a reply, then silence until this side hangs up
                self.wfile.write(frame("HALF"))
                self.wfile.flush()
                self.connection.settimeout(8)
                self.connection.recv(1)
                return
            self.wfile.write(frame(TOOLISH if n == 5 else "FINISH", "stop")+b"data: [DONE]\n\n")
        except OSError:
            pass


class LocalHandler(Handler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        assert self.path == "/api/tags" and not self.headers.get("Authorization")
        data = json.dumps(dict(models=[dict(name="qwen3.5:2b", model="qwen3.5:2b", digest=self.server.digest,
                                            details=dict(format="gguf"))])).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        assert self.path == "/api/chat" and not self.headers.get("Authorization")
        self.server.posts.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
        done = len(self.server.posts) == 1
        self.send_response(200)
        self.send_header("Content-Type", "application/x-ndjson")
        self.send_header("Connection", "close")
        self.end_headers()
        row = dict(model="qwen3.5:2b", done=done, done_reason="stop",
                   message=dict(role="assistant", content="FINISH" if done else "HALF"))
        self.wfile.write(json.dumps(row).encode()+b"\n")
        if not done:
            self.connection.settimeout(8)
            self.connection.recv(1)


def launch(base, server, script="shell.qml", other=None, done="SEND DONE fails=0", local=False):
    """Builds the shell copy and runs `script` in it. other: a second loopback server, for the second route."""
    shell = base/"shell"
    root = base/"run"
    env = dict(HOME=str(base/"home"), XDG_RUNTIME_DIR=str(root), PATH=str(base/"bin")+":"+os.environ["PATH"],
               LANG="C.UTF-8", QT_QPA_PLATFORM="offscreen", QS_DISABLE_CRASH_HANDLER="1",
               QML_IMPORT_PATH=os.environ["REVIEW_SEND_PLUGIN"],
               HTTPS_PROXY="http://127.0.0.1:1", HTTP_PROXY="http://127.0.0.1:1",
               **{f"XDG_{k.upper()}_HOME": str(base/k) for k in ("cache", "config", "data", "state")})
    install = workers["install"]
    install.__globals__.update(base=base, root=root, env=env)
    install()
    source = workers["SOURCE"]
    ii = source.parents[1]
    # Stub looks and controls (shared with the other box and list fixtures), then the real files under test
    shutil.copytree(TESTS/"ai-loop/stubs-box", shell)
    shutil.copytree(TESTS/"review-list/stubs", shell, dirs_exist_ok=True)
    shutil.copytree(HERE/"stubs", shell, dirs_exist_ok=True)
    shutil.copyfile(TESTS/"ai-loop/stubs/services/Translation.qml", shell/"services/Translation.qml")
    shutil.copyfile(HERE/script, shell/"shell.qml")
    (shell/"modules/caelestia/assistant/aiChat").mkdir(parents=True, exist_ok=True)
    (shell/"modules/common/functions").mkdir(parents=True, exist_ok=True)
    (shell/"services/ai").mkdir(parents=True)
    shutil.copyfile(ii/"modules/common/functions/StringUtils.qml", shell/"modules/common/functions/StringUtils.qml")
    shutil.copyfile(ii/"modules/caelestia/assistant/ReviewList.qml", shell/"modules/caelestia/assistant/ReviewList.qml")
    shutil.copyfile(ii/"modules/caelestia/assistant/aiChat/AiReviewBox.qml",
                    shell/"modules/caelestia/assistant/aiChat/AiReviewBox.qml")
    shutil.copyfile(ii/"services/ai/safety.js", shell/"services/ai/safety.js")
    shutil.copyfile(ii/"services/AssistantReview.qml", shell/"services/AssistantReview.qml")
    shutil.copytree(ii/"services/team", shell/"services/team")
    # The route gate, opened in this copy only
    controller = shell/"services/team/TeamController.qml"
    gate = "readonly property bool httpQualified: false"
    src = controller.read_text()
    assert src.count(gate) == 1
    if local:
        assert "localQualified: true" in src
        env["LOCAL_TEST"] = "1"
        if local in ("room", "late", "removed", "deleted"):
            def live(*args, data=None):
                return json.loads(subprocess.check_output(
                    ["python3", "-I", str(source/"team-room.py"), "live", *args], env=env,
                    input=json.dumps(data).encode()))
            room = live("create")["room"]
            live("join", room, "ollama")
            live("join", room, "other")
            live("post", room, data=dict(to=["other"], text="NOT-ADDRESSED"))
            live("post", room, data=dict(to=["ollama"], text="ROOM-FIRST"))
            env["ROOM_TEST"] = room
            env["ROOM_SCENARIO"] = local
            if local in ("late", "removed"):
                # Hold a real successful reservation acknowledgement, then
                # deliver it twice after Stop. No production test switches.
                client = shell/"services/team/NativeRoom.qml"
                code = client.read_text()
                needle = 'done(active(t) && matches(t, result) ? result.attempt : "");'
                assert code.count(needle) == 1
                client.write_text(code.replace("    id: root", "    id: root\n    property var late: null", 1)
                                  .replace(needle, 'if (matches(t, result)) late = () => done(result.attempt);'))
    else:
        src = src.replace("localQualified: true", "localQualified: false").replace(gate, gate.replace("false", "true"))
    if other:  # the second route's gate too, for the pair
        assert src.count("geminiQualified: false") == 1
        src = src.replace("geminiQualified: false", "geminiQualified: true")
    controller.write_text(src)
    scripts = shell/"scripts/caelestia4"
    scripts.mkdir(parents=True)
    for name in ("team-workers.py", "agent-panic.py"):
        shutil.copyfile(base/name, scripts/name)
    shutil.copyfile(source/"team-room.py", scripts/"team-room.py")
    if local:
        path = source/"team-ollama.py"
        server.digest = runpy.run_path(str(path))["DIGEST"]
        route = path.read_text()
        factory = 'http.client.HTTPConnection("127.0.0.1", 11434, timeout=45)'
        assert route.count(factory) == 1
        (scripts/path.name).write_text(route.replace(factory,
            f'http.client.HTTPConnection("127.0.0.1", {server.server_port}, timeout=5)'))
    route = (source/"team-http.py").read_text()
    factory = 'http.client.HTTPSConnection("api.mistral.ai", timeout=20)'
    assert route.count(factory) == 1
    google = 'http.client.HTTPSConnection("generativelanguage.googleapis.com", timeout=20)'
    assert route.count(google) == 1
    # Without a second server the second route points at a closed port
    route = route.replace(google, f'http.client.HTTPConnection("127.0.0.1", {other.server_port if other else 1}, timeout=5)')
    (scripts/"team-http.py").write_text(route.replace(
        factory, f'http.client.HTTPConnection("127.0.0.1", {server.server_port}, timeout=5)'))
    # The manager double verifies the real shell PID, including from its worker.
    cmd = ['dbus-run-session', '--', 'bash', '-c',
           'echo $$ > "$XDG_RUNTIME_DIR/shell"; exec qs -p "$1" --no-color', 'bash', str(shell)]
    try:
        proc = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
    except subprocess.TimeoutExpired as late:
        print((late.stdout or b"").decode(errors="replace").replace(str(base), "T")[-3000:])
        raise AssertionError("the shell did not finish in time")
    out = proc.stdout.decode()
    if os.environ.get("REVIEW_SEND_DEBUG"):
        print(out.replace(str(base), "T"))
    for line in out.splitlines():
        if "PASS " in line:
            print("ok: " + line.split("PASS ", 1)[1])
    if proc.returncode or done not in out:
        print("\n".join(l for l in out.replace(str(base), "T").splitlines()
                        if any(w in l for w in ("FAIL", "ERROR", "WARN", "not a type", "STATE")))[-3000:])
        raise AssertionError("the run did not finish clean")
    warned = [l for l in out.splitlines() if "WARN" in l and any(
        f in l for f in ("AiReviewBox.qml", "AssistantReview.qml", "ReviewList.qml", "TeamController.qml"))]
    assert not warned, warned[:5]
    return out, root


def single(base, server, local=False):
    out, root = launch(base, server, local=local)
    # Nothing of the key or the chat in the shell's log
    for marker in (KEY1, KEY2, "Q-731", "ANS-327", "TAIL-915"):
        assert marker not in out, marker
    previews = [base64.b64decode(l.split("PREVIEW ")[1]).decode() for l in out.splitlines() if "PREVIEW " in l]
    if local:
        if local in ("late", "removed", "deleted"):
            assert not server.posts and not previews
            assert not json.loads((root/"caelestia4-temp/team/state.json").read_text())["runs"]
            return
        assert len(server.posts) == len(previews) == 2
        for body, preview in zip(server.posts, previews):
            assert body["messages"] == [dict(role="user", content=preview)] and body["model"] == "qwen3.5:2b"
        if local in ("room", "late", "removed", "deleted"):
            assert "CHANGED" in previews[0] and "ROOM-FIRST" in previews[0] and "ROOM-FIRST" not in previews[1]
            assert "ROOM-LATER" in previews[1] and "ROOM-LATER" not in previews[0]
            assert all(x not in "".join(previews) for x in ("NOT-ADDRESSED", "FINISH", "Q-731", "ANS-327"))
            print("ok: only unseen addressed room posts, no self echo, chat, replay or extra request")
        else:
            assert "ANS-327" not in previews[0] and "ANS-327" in previews[1]
        assert not json.loads((root/"caelestia4-temp/team/state.json").read_text())["runs"]
        return
    assert len(requests) == 7 and len(previews) == 7, (len(requests), len(previews))
    for n, ((auth, body), shown) in enumerate(zip(requests, previews), 1):
        assert auth == "Bearer " + (KEY1 if n in (1, 2, 6) else KEY2), n
        assert set(body) == {"model", "messages", "stream", "tool_choice", "max_tokens"} and len(body["messages"]) == 1
        assert body["messages"][0] == {"role": "user", "content": shown}, n  # the wire carries what the box showed
        assert shown.count("Q-731") == 1
    print("ok: each of the 7 requests carried exactly the text the box showed, on the key saved at that moment")
    first, second = previews[0], previews[1]
    assert "Phần \U0001f50e" in first and "ANS-327" not in first and "TAIL-915" not in first
    assert not any(w in second for w in ("ANS-327", "Phần", "TAIL-915"))
    print("ok: the check carried only the selected part, whole; the second opinion carried no byte of the answer")
    for f in list(root.rglob("*")) + list((base/"state").rglob("*")):
        if f.is_file():
            data = f.read_bytes()
            assert not any(m.encode() in data for m in (KEY1, KEY2, "Q-731", "HALF", "FINISH", "tool_calls")), f
    assert not json.loads((root/"caelestia4-temp/team/state.json").read_text())["runs"]
    print("ok: no key, question or reply in the runtime or state folders, and no worker left registered")


for mode in (True, "room", "late", "removed", "deleted"):
    with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), LocalHandler) as stub:
        stub.posts = []
        threading.Thread(target=stub.serve_forever, daemon=True).start()
        try:
            single(Path(tmp), stub, local=mode)
        finally:
            stub.shutdown()


class SplitHandler(http.server.BaseHTTPRequestHandler):
    """One reviewer of a pair. What it does depends on the marker in the text it is sent."""
    def log_message(self, *_):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.posts.append((self.headers["Authorization"], body))
        text = body["messages"][0]["content"]
        left = self.server.left
        if not left and "SPLIT-2" in text:
            self.send_error(401)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        model = "mistral-medium-3-5" if left else "gemini-3.5-flash-lite"
        try:
            if left and "SPLIT-3" in text:  # half a reply, then silence until this side hangs up
                self.wfile.write(frame("HALF", model=model))
                self.wfile.flush()
                self.connection.settimeout(8)
                self.connection.recv(1)
                return
            self.wfile.write(frame("LEFT-SAYS-FINE" if left else "RIGHT-SAYS-BROKEN", "stop", model)+b"data: [DONE]\n\n")
        except OSError:
            pass


def split(base, left, right):
    out, root = launch(base, left, "split.qml", right, "SPLIT DONE fails=0")
    shown = [[base64.b64decode(part).decode() for part in l.split("SPLITTEXT ")[1].split()]
             for l in out.splitlines() if "SPLITTEXT " in l]
    assert len(shown) == 5 and len(left.posts) == 5 and len(right.posts) == 5, (len(shown), len(left.posts), len(right.posts))
    for n, (first, second) in enumerate(shown):
        for site, text, sender in ((left, first, "mistral"), (right, second, "gemini")):
            auth, body = site.posts[n]
            assert auth == "Bearer split-" + sender, (n, sender)
            assert body["messages"] == [{"role": "user", "content": text}], (n, sender)  # its own preview, exactly
    print("ok: each reviewer received exactly its own previewed text, on its own key, and nothing was sent a third time")
    base_block = lambda text: text[text.index("Text to review:"):].split("\nEvidence ")[0]
    for n in range(4):  # the four Split reviews
        first, second = shown[n]
        assert base_block(first) == base_block(second) and "SPLIT-" in base_block(first), n
        assert first != second
    first, second = shown[0]
    assert "LEFT-ONLY" in first and "BOTH-SEE" in first and "RIGHT-ONLY" not in first and "NOBODY" not in first
    assert "RIGHT-ONLY" in second and "BOTH-SEE" in second and "LEFT-ONLY" not in second and "NOBODY" not in second
    assert "what is wrong" in first and "what is missing" not in first and "what is missing" in second and "what is wrong" not in second
    assert "what is missing" in shown[3][0] and "what is wrong" in shown[3][1]  # swapped
    assert shown[4][0] == shown[4][1] and "Your check" not in shown[4][0]  # the Ask both after it
    print("ok: the same text to review for both, each with its own check and its own evidence only; swapped on request; an Ask both after it carries no check")
    assert not json.loads((root/"caelestia4-temp/team/state.json").read_text())["runs"]


with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), SplitHandler) as left, \
        http.server.ThreadingHTTPServer(("127.0.0.1", 0), SplitHandler) as right:
    for site in (left, right):
        site.left, site.posts = site is left, []
        threading.Thread(target=site.serve_forever, daemon=True).start()
    try:
        split(Path(tmp), left, right)
    finally:
        left.shutdown()
        right.shutdown()
with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        single(Path(tmp), server)
    finally:
        server.shutdown()
print("SMOKE OK")
print("review-send tests: OK")
