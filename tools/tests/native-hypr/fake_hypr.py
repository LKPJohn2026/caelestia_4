"""A stand-in for Hyprland's request socket, for tools/tests/native-hypr/run.sh.

Usage: python3 -I fake_hypr.py <runtime dir> <signature>
Serves <runtime dir>/hypr/<signature>/.socket.sock and touches .ready next to it once listening.
Like Hyprland, it reads one request per connection, replies, then closes the connection.
"""

import json
import os
import socket
import sys
import threading
import time

runtime, sig = sys.argv[1], sys.argv[2]
sockdir = os.path.join(runtime, "hypr", sig)
os.makedirs(sockdir, exist_ok=True)
path = os.path.join(sockdir, ".socket.sock")
if os.path.exists(path):
    os.unlink(path)

hits = {}
hits_lock = threading.Lock()

# About 200 KB, so it cannot arrive in one read
BIG = json.dumps([{"address": "0x%x" % i, "namespace": "layer-%d" % i, "pad": "x" * 150} for i in range(1200)]).encode()


def handle(conn):
    try:
        req = conn.recv(65536).decode()
        with hits_lock:
            hits[req] = hits.get(req, 0) + 1
            n = hits[req]
        if req == "j/big":
            for i in range(0, len(BIG), 30000):
                conn.sendall(BIG[i:i + 30000])
                time.sleep(0.05)
        elif req == "j/getoption nope:nope":
            conn.sendall(b"no such option")
        elif req == "[[BATCH]]j/getoption a:b;getoption c:d;j/getoption nope:nope":
            conn.sendall(b'{"option": "a:b", "int": 5}\n\n\noption c:d\nint: 7\n\n\nno such option')
        elif req == "j/empty":
            pass  # close without a byte
        elif req == "j/hang":
            time.sleep(6)  # longer than the client's 3 s timeout
        elif req in ("j/clients", "j/dispatch noop"):
            time.sleep(0.3)  # keep it in flight so identical requests overlap
            conn.sendall(json.dumps({"hits": n}).encode())
        elif req == "j/echo":
            conn.sendall(b'{"echo": true}')
        else:
            conn.sendall(("unknown request: " + req).encode())
    finally:
        conn.close()


srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(path)
srv.listen(64)
open(os.path.join(sockdir, ".ready"), "w").close()
while True:
    c, _ = srv.accept()
    threading.Thread(target=handle, args=(c,), daemon=True).start()
