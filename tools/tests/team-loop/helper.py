"""Headless controller transport. No manager calls. Real trees live in team-workers."""
import fcntl
import json
import os
from pathlib import Path
import sys
import time

os.umask(0o077)
runtime = Path(os.environ["XDG_RUNTIME_DIR"])
assert runtime.stat().st_mode & 0o777 == 0o700
folder = runtime / "caelestia4-temp" / "team"
op, owner, *args = sys.argv[1:]
if op == "startup" and not folder.exists():
    print('{"ok":true,"rows":[]}')
    sys.exit()
folder.mkdir(parents=True, exist_ok=True)
state = folder / "state.json"
count = 0
with (folder / "lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    s = json.loads(state.read_text()) if state.exists() else dict(instance=owner, rows=[], runs=[])
    if op in ("launch", "http"):
        epoch, *attempts = args
        assert not s["runs"] and not s.get("blocked")
        s.update(epoch=epoch, rows=[], runs=[dict(attempt=a, generation=1, phase="live", sender=f"fake-{c}")
                                              for a, c in zip(attempts, "ab")])
        if op == "http":
            s["runs"][0]["sender"] = "mistral"
    elif op == "panic" or op == "startup" or (op == "stop" and owner == s["instance"]):
        if op == "panic":
            s["epoch"] = args[0]
            s["frozen"] = True
        else:
            s["frozen"] = False
        if op == "startup":
            s["instance"] = owner
        for run in s["runs"].copy():
            if op == "stop" and args[0] not in ("all", run["attempt"]):
                continue
            run["phase"] = "revoked"
            count += 1
            if not any(row["attempt"] == run["attempt"] for row in s["rows"]):
                end = "interrupted" if op == "startup" else "stopped" if op == "panic" else args[1]
                s["rows"].append(dict(attempt=run["attempt"], sender=run["sender"], end=end))
            if not (runtime / "unconfirmed").exists():
                s["runs"].remove(run)
    s["blocked"] = (runtime / "unconfirmed").exists()
    temp = folder / "next"
    temp.write_text(json.dumps(s))
    temp.replace(state)

if op in ("launch", "http"):
    print('{"ready":true}', flush=True)
    if op == "http":
        envelope = json.loads(sys.stdin.readline())
        assert "isolation question" in envelope["text"] and "plain reply" not in envelope["text"]
        print('{"confirm":true}', flush=True)
        assert sys.stdin.readline() == "send\n"
        print('{"chunk":"review-only"}', flush=True)
    parent = os.getppid()
    deadline = time.monotonic() + 65
    while time.monotonic() < deadline and os.getppid() == parent and parent > 1:
        s = json.loads(state.read_text())
        if s["instance"] != owner or s["blocked"] or (not s["runs"] and not s["frozen"]):
            break
        time.sleep(.025)
print(json.dumps(dict(ok=not s["blocked"], rows=s["rows"], count=count)))
sys.exit(int(s["blocked"]))
