"""A stand-in for Hyprland 0.57 (Lua config), for tools/tests/ws-address/run.sh.

Usage: python3 -I fake_hypr.py <runtime dir> <signature> <request log>
Serves <runtime dir>/hypr/<signature>/.socket.sock (requests) and .socket2.sock (events), and touches .ready next to
them once both listen. Like Hyprland, a request connection gets one reply and is closed; requests are served one at
a time. Every request is appended to
the log as a JSON string, one per line.

The data has Hyprland 0.57's shape, as `hyprctl -j` gives it: a numbered workspace's address is its number as a
string, a special one's is its name and it has no id at all; a monitor's specialWorkspace is all empty strings when
none is shown. One made-up monitor, FAKE-1 (the offscreen screen run.sh configures has the same name).
Two dispatches change the state and send the event Hyprland would, so the shell refreshes:
hl.dsp.workspace.toggle_special("<name>") shows or hides special:<name>, hl.dsp.focus({ workspace = "<n>" }) focuses
a numbered workspace.
"""

import json
import os
import re
import socket
import sys
import threading

runtime, sig, logpath = sys.argv[1], sys.argv[2], sys.argv[3]
sockdir = os.path.join(runtime, "hypr", sig)
os.makedirs(sockdir, exist_ok=True)
MON = "FAKE-1"

lock = threading.Lock()
listeners = []


def ws_ref(address):
    if address.startswith("special:"):
        return {"address": address, "type": "special", "name": address}
    return {"address": address, "id": int(address), "type": "normal", "name": address}


# Workspace address -> window classes on it
WINDOWS = {
    "1": ["foot"],
    "2": ["firefox"],
    "4": ["code"],
    "special:magic": ["discord", "telegram"],
    "special:comms": ["thunderbird"],
}
state = {"active": "2", "special": "special:comms"}


def workspaces():
    out = []
    for address, classes in WINDOWS.items():
        w = ws_ref(address)
        w.update({"monitor": MON, "monitorID": 0, "windows": len(classes), "hasfullscreen": False,
                  "lastwindow": "0x0", "ispersistent": False, "tiledLayout": "dwindle"})
        out.append(w)
    return out


def monitors():
    special = ws_ref(state["special"]) if state["special"] else {"address": "", "type": "", "name": ""}
    return [{"id": 0, "name": MON, "description": "fake", "make": "", "model": "", "serial": "", "width": 1600,
             "height": 900, "refreshRate": 60.0, "x": 0, "y": 0, "activeWorkspace": ws_ref(state["active"]),
             "specialWorkspace": special, "reserved": [0, 0, 0, 0], "scale": 1.0, "transform": 0,
             "focused": True, "dpmsStatus": True, "vrr": False, "disabled": False}]


def clients():
    out = []
    n = 0
    for address, classes in WINDOWS.items():
        for cls in classes:
            n += 1
            out.append({"address": "0x%x" % (0x1000 + n), "mapped": True, "hidden": False, "at": [0, 0],
                        "size": [100, 100], "workspace": ws_ref(address), "floating": False, "monitor": 0,
                        "class": cls, "title": cls, "initialClass": cls, "initialTitle": cls, "pid": 100 + n,
                        "xwayland": False, "pinned": False, "fullscreen": 0, "fullscreenClient": 0, "grouped": [],
                        "tags": [], "swallowing": "0x0", "focusHistoryID": n})
    return out


def emit(*lines):
    data = "".join(line + "\n" for line in lines).encode()
    with lock:
        for conn in list(listeners):
            try:
                conn.sendall(data)
            except OSError:
                listeners.remove(conn)


def dispatch(arg):
    m = re.fullmatch(r'hl\.dsp\.workspace\.toggle_special\("([a-z]+)"\)', arg)
    if m:
        name = "special:" + m.group(1)
        if name in WINDOWS:
            state["special"] = "" if state["special"] == name else name
            emit("activespecial>>%s,%s" % (state["special"], MON))
        return
    m = re.fullmatch(r'hl\.dsp\.focus\(\{ workspace = "([0-9]+)" \}\)', arg)
    if m and m.group(1) in WINDOWS:
        state["active"] = m.group(1)
        emit("workspace>>%s" % state["active"])


def reply(req):
    if req == "j/status":
        return {"configProvider": "lua"}
    if req == "j/monitors":
        return monitors()
    if req == "j/workspaces":
        return workspaces()
    if req == "j/clients":
        return clients()
    if req == "j/activeworkspace":
        return ws_ref(state["active"])
    if req.startswith("dispatch "):
        dispatch(req[len("dispatch "):])
        return "ok"
    if req.startswith("[[BATCH]]"):
        return "\n\n\n".join("ok" for _ in req[len("[[BATCH]]"):].split(";"))
    if req.startswith("j/"):
        return {} if req.startswith(("j/getoption", "j/devices", "j/version")) else []
    return "ok"


def handle(conn):
    try:
        req = conn.recv(65536).decode()
        with lock:
            with open(logpath, "a", encoding="utf-8") as f:
                f.write(json.dumps(req) + "\n")
        out = reply(req)
        conn.sendall((out if isinstance(out, str) else json.dumps(out)).encode())
    finally:
        conn.close()


def serve(name, on_conn):
    path = os.path.join(sockdir, name)
    if os.path.exists(path):
        os.unlink(path)
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(path)
    srv.listen(64)

    def loop():
        while True:
            c, _ = srv.accept()
            on_conn(c)

    threading.Thread(target=loop, daemon=True).start()


def add_listener(conn):
    with lock:
        listeners.append(conn)


# One request at a time, in the order they connect: run.sh reads the shell's dispatches in that order
serve(".socket.sock", handle)
serve(".socket2.sock", add_listener)
open(os.path.join(sockdir, ".ready"), "w").close()
threading.Event().wait()
