#!/usr/bin/env python3
"""Scripted crash-report.py for the crash-watch test: logs its argv to $CW_DIR/report.log (JSON lines) and its pid
to report.pid, waits $CW_DIR/report.delay seconds (ignoring TERM when report.noterm is 1), prints $CW_DIR/report.out
and exits with $CW_DIR/report.code (default 0)."""
import json
import os
import signal
import sys
import time

d = os.environ["CW_DIR"]


def read(name, default):
    try:
        with open(os.path.join(d, name), encoding="utf-8") as f:
            return f.read()
    except OSError:
        return default


with open(os.path.join(d, "report.log"), "a", encoding="utf-8") as f:
    f.write(json.dumps(sys.argv[1:]) + "\n")
with open(os.path.join(d, "report.pid"), "w", encoding="utf-8") as f:
    f.write(str(os.getpid()))
if read("report.noterm", "") == "1":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
time.sleep(float(read("report.delay", "0") or 0))
sys.stdout.write(read("report.out", ""))
sys.stdout.flush()
sys.exit(int(read("report.code", "0") or 0))
