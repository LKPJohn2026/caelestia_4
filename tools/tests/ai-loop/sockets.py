#!/usr/bin/env python3
"""caelestia4: path-name Unix sockets for the sandbox check (tools/tests/ai-loop): one listener per path, outside the
sandbox. Each connection is answered with "reply-from-outside" and logged as "<path> got <what it was sent>".
Usage: sockets.py LOGFILE PATH..."""
import os, socket, sys, threading

LOG, PATHS = sys.argv[1], sys.argv[2:]

def serve(path):
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(path)
    srv.listen(4)
    while True:
        conn, _ = srv.accept()
        with conn:
            data = conn.recv(100)
            with open(LOG, "a") as f:
                f.write(f"{path} got {data!r}\n")
            conn.sendall(b"reply-from-outside")

for p in PATHS:
    os.makedirs(os.path.dirname(p), exist_ok=True)
    threading.Thread(target=serve, args=(p,), daemon=True).start()
open(LOG, "a").close()
threading.Event().wait()
