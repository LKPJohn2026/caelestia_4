"""What the crash-watch test's stubs saw, as one JSON line: the tools' calls, the scripted report's argv list, the
notify-send records, the notify-send stubs still running, whether the
scripted report runs, and the stored time file (its JSON and mode). Run by
shell.qml with python3 -I."""
import json
import os
import stat
import sys

d, seen = sys.argv[1], sys.argv[2]


def lines(name):
    try:
        with open(os.path.join(d, name), encoding="utf-8") as f:
            return [l for l in f.read().splitlines() if l]
    except OSError:
        return []


out = {"tools": lines("tools.log"), "reports": [json.loads(l) for l in lines("report.log")],
       "notify": [json.loads(l) for l in lines("notify.log")], "seen": None, "seenMode": None}
# The notify-send stubs still running, by id (each wrote its pid to id-<n>, its id being 1000 + n)
alive = []
for name in os.listdir(d):
    if name.startswith("id-"):
        try:
            with open(os.path.join(d, name), encoding="utf-8") as f:
                pid = int(f.read())
            with open(f"/proc/{pid}/stat", encoding="utf-8") as f:
                state = f.read().rsplit(")", 1)[1].split()[0]
            if state != "Z":
                alive.append(1000 + int(name[3:]))
        except (OSError, ValueError, IndexError):
            pass
out["alive"] = sorted(alive)
# Whether the last scripted report still runs
out["reportAlive"] = False
try:
    with open(os.path.join(d, "report.pid"), encoding="utf-8") as f:
        with open(f"/proc/{int(f.read())}/stat", encoding="utf-8") as g:
            out["reportAlive"] = g.read().rsplit(")", 1)[1].split()[0] != "Z"
except (OSError, ValueError, IndexError):
    pass
try:
    with open(seen, encoding="utf-8") as f:
        out["seen"] = json.load(f)
    out["seenMode"] = oct(stat.S_IMODE(os.stat(seen).st_mode))[2:]
except (OSError, ValueError):
    pass
print(json.dumps(out))
