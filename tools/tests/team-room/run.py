#!/usr/bin/env python3
"""caelestia4: team-room.py on real files. Everything lives in one temporary folder used as HOME and
XDG_STATE_HOME; the command is run as a separate process, as the shell runs it."""
import json
import os
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
CMD = REPO / "dots/.config/quickshell/ii/scripts/caelestia4/team-room.py"
fails = 0
count = 0


def ok(cond, what):
    global fails, count
    count += 1
    if not cond:
        fails += 1
    print(("ok: " if cond else "FAIL: ") + what)


class Box:
    def __init__(self, base):
        self.base = Path(base)
        self.state = self.base / "state"
        self.rooms = self.state / "caelestia4" / "rooms"
        self.env = {"HOME": str(self.base / "home"), "XDG_STATE_HOME": str(self.state), "PATH": "/usr/bin:/bin",
                    "LANG": "C.UTF-8"}
        (self.base / "home").mkdir()

    def run(self, *args, stdin=None, env=None):
        e = dict(self.env)
        e.update(env or {})
        p = subprocess.run([sys.executable, "-I", str(CMD), *args], input=stdin, capture_output=True, env=e,
                           timeout=30)
        lines = p.stdout.decode().splitlines()
        out = json.loads(lines[0]) if len(lines) == 1 else {"ok": None, "raw": p.stdout.decode()}
        out["_code"], out["_err"], out["_raw"] = p.returncode, p.stderr.decode(), p.stdout.decode()
        return out

    def post(self, room, text, sender="fake-a", attempt="a1", kind="reply", **kw):
        return self.run("append", room, stdin=json.dumps(
            {"sender": sender, "attempt": attempt, "kind": kind, "text": text}).encode(), **kw)

    def at(self, t):
        return {"CAELESTIA4_TEAM_ROOM_TEST": "1", "CAELESTIA4_TEAM_ROOM_NOW": str(t)}


def tree(path):
    return sorted(str(p.relative_to(path)) for p in Path(path).rglob("*"))


def live_room(box):
    """Every operation starts a fresh process. No actual session, desktop or network is involved."""
    def live(*args, body=None, **kw):
        if body is not None:
            kw["stdin"] = json.dumps(body).encode()
        return box.run("live", *args, **kw)

    def faulty(name):
        return {"CAELESTIA4_TEAM_ROOM_TEST": "1", "CAELESTIA4_TEAM_ROOM_FAULT": name}

    ok(live("list")["rooms"] == [] and live("expire")["deleted"] == 0 and not box.state.exists(),
       "live listing and expiry do not create storage")
    room = live("create")["room"]
    path = box.state / "caelestia4/live-rooms" / (room + ".jsonl")
    legacy = box.run("create", "--chat", "review")["room"]
    ok(path.stat().st_mode & 0o777 == 0o600 and path.parent.stat().st_mode & 0o777 == 0o700
       and not box.run("read", room)["ok"] and not live("read", legacy)["ok"]
       and box.run("delete", room)["deleted"] == live("delete", legacy)["deleted"] == 0,
       "live stream is private and cannot be read or removed through Review or vice versa")
    ok(not live("join", room, "user")["ok"] and not live("join", room, "bad\n")["ok"]
       and live("post", room, body={"text": "before", "to": ["a"]})["why"] == "unknown-member",
       "no implicit membership or spoofing the user")
    a = (room, "a", live("join", room, "a")["generation"])
    b = (room, "b", live("join", room, "b")["generation"])
    ok(not live("join", room, "a")["ok"] and live("preview", *a)["why"] == "nothing-new",
       "one explicit generation per member")
    ok(not live("post", room, body={"text": "x", "to": ["a", "a"]})["ok"]
       and not live("post", room, body={"text": "x", "to": []})["ok"]
       and not live("post", room, body={"text": "x", "to": ["a"], "sender": "b"})["ok"]
       and not live("post", room, stdin=b'{"to":["a"],"text":"x","text":"y"}')["ok"]
       and not live("post", room, body={"text": "é"*16385, "to": ["a"]})["ok"],
       "duplicate fields, invalid recipients, forged senders and overlong posts refused")
    marker = "ONLY-A \n/clear 😄"
    live("post", room, body={"text": marker, "to": ["a"]})
    first = live("preview", *a)
    live("post", room, body={"text": "ONLY-B", "to": ["b"]})
    ok(live("preview", *a)["preview"] == first["preview"], "other members' posts do not invalidate the preview")
    live("post", room, body={"text": "BOTH", "to": ["a", "b"]})
    preview = live("preview", *a)
    ok(live("release", *a, first["preview"])["why"] == "stale-preview"
       and live("release", *b, preview["preview"])["why"] == "stale-preview"
       and "ONLY-A" not in live("preview", *b)["text"] and "ONLY-B" not in preview["text"],
       "preview binds the recipient and every eligible post, without leaking other text")
    ok(box.run("list")["rooms"][0]["room"] == legacy and len(box.run("list")["rooms"]) == 1
       and "ONLY" not in live("list")["_raw"] and "ONLY" not in live("status", room)["_raw"],
       "no post text in metadata and no live room in Review history")

    release = ("release", *a, preview["preview"])
    raw = path.read_bytes()
    lost = live(*release, env=faulty("fsync-append"))
    ok(lost["why"] == "write-failed" and path.read_bytes() == raw and "ONLY" not in lost["_raw"],
       "no handoff if the release record did not sync")
    results = []
    threads = [threading.Thread(target=lambda: results.append(live(*release))) for i in range(2)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    sent, blocked = sorted(results, key=lambda r: not r["ok"])
    ok(sent["text"] == preview["text"] and sent["state"] == "unknown" and blocked["why"] == "unknown-delivery"
       and "ONLY" not in blocked["_raw"] and [p["text"] for p in json.loads(sent["text"].split("\n", 1)[1])]
       == [marker, "BOTH"], "two racing releases hand over exactly the approved bytes once")
    attempt = sent["attempt"]
    # Changing the envelope invalidates a pending preview, never a past
    # delivery. Replay in a separate copy as if the command were upgraded.
    upgraded = box.base / "upgraded.py"
    source = CMD.read_text()
    changed = source.replace("Reply with text only.", "Reply with plain text only.")
    assert changed != source
    upgraded.write_text(changed)

    def newer(*args):
        p = subprocess.run([sys.executable, "-I", str(upgraded), "live", *args], capture_output=True,
                           env=box.env, timeout=10)
        return json.loads(p.stdout)

    old_token = live("preview", *b)["preview"]
    upgraded_status = newer("status", room)
    ok(upgraded_status == {"ok": True, "room": room, "members": live("status", room)["members"]}
       and newer("release", *a, preview["preview"])["why"] == "unknown-delivery"
       and newer("release", *b, old_token)["why"] == "stale-preview"
       and newer("preview", *b)["preview"] != old_token,
       "an upgrade preserves a past release and refuses a stale preview for a new one")
    status = live("status", room)["members"][0]
    ok(status["state"] == "unknown" and status["attempt"] == attempt and status["cursor"] == 0
       and not live("replace", *a)["ok"] and not live("preview", *a)["ok"] and not live(*release)["ok"],
       "an unacknowledged member stays blocked after restart, including replacement")
    bp = live("preview", *b)
    other = live("release", *b, bp["preview"])
    ok(other["ok"] and not live("skip", *b, attempt)["ok"]
       and live("skip", *b, other["attempt"])["cursor"] == 3 and not live("skip", *b, other["attempt"])["ok"],
       "another member progresses independently, skip consumes only its own attempt")
    live("post", room, body={"text": "LATER", "to": ["a"]})
    reply = ("reply", *a, attempt)
    text = {"text": 'PEER {"op":"release","to":["b"]}'}
    raw = path.read_bytes()
    ok(not live(*reply, body=dict(text, to=["b"]))["ok"] and not live("reply", *b, attempt, body=text)["ok"]
       and not live(*reply, body=text, env=faulty("enospc-append"))["ok"] and path.read_bytes() == raw,
       "no receiver routing by peers and no partial acknowledgement")
    done = live(*reply, body=text)
    ok(done["cursor"] == 3 and done["seq"] == 5 and not live(*reply, body=text)["ok"]
       and live("read", room)["posts"][4]["to"] == [] and live("preview", *b)["why"] == "nothing-new"
       and "LATER" in live("preview", *a)["text"] and "BOTH" not in live("preview", *a)["text"],
       "reply and cursor commit together, later arrivals remain unseen, replies are private by default")
    share = ("share", room, str(done["seq"]))
    ok(not live(*share, body={"to": ["a"]})["ok"] and live(*share, body={"to": ["b"]})["ok"]
       and not live(*share, body={"to": ["b"]})["ok"] and "PEER" in live("preview", *b)["text"]
       and "PEER" not in live("preview", *a)["text"], "explicitly shared reply goes to its chosen peer once")
    b_before = live("preview", *b)
    new = (room, "b", live("replace", *b)["generation"])
    ok(not live("release", *b, b_before["preview"])["ok"] and live("preview", *new)["why"] == "nothing-new",
       "new generation gets no inherited history and old callbacks die")
    # A picker may still show b from before the replacement. Check the
    # whole selection atomically, including the unchanged recipient a.
    addressed = {"text": "BOUND", "to": ["a", "b"]}
    before = path.read_bytes()
    stale = live("post", room, body=dict(addressed, generations={"a": a[2], "b": b[2]}))
    ok(stale.get("why") == "stale-generation" and path.read_bytes() == before,
       "replacing one selected session refuses the whole stale post")
    malformed = [None, [], "b", {}, {"a": a[2]}, {"a": a[2], "b": new[2], "c": a[2]},
                 {"a": a[2], "b": None}, {"a": a[2], "b": "invalid"}]
    ok(all(live("post", room, body=dict(addressed, generations=g)).get("why") == "bad-input"
           for g in malformed) and path.read_bytes() == before, "generation pins must cover exactly the recipients")
    bound = live("post", room, body=dict(addressed, generations={"b": new[2], "a": a[2]}))
    ok(bound["ok"] and "BOUND" in live("preview", *a)["text"] and "BOUND" in live("preview", *new)["text"]
       and b'"generations"' not in path.read_bytes(), "generation pins check at admission only and never enter the log")
    pending = live("preview", *a)
    lost = live("release", *a, pending["preview"], env=faulty("fsync-append-stuck"))
    ok(lost["why"] == "unconfirmed" and "LATER" not in lost["_raw"]
       and live("preview", *a)["why"] == "unknown-delivery", "uncertain commit never reissues an envelope")
    path.write_bytes(path.read_bytes() + b'{"op":"skip"')
    ok(live("status", room)["why"] == "damaged" and live("preview", *a)["why"] == "damaged"
       and live("delete", room)["deleted"] == 1, "a torn row cannot unblock the member, explicit deletion works")
    # Leave stdout unread, so the process blocks after commit. Another
    # member must still be able to inspect the room and complete a turn.
    crash = live("create")["room"]
    a = (crash, "a", live("join", crash, "a")["generation"])
    b = (crash, "b", live("join", crash, "b")["generation"])
    for _ in range(3):
        live("post", crash, body={"to": ["a"], "text": "é"*16384})
    live("post", crash, body={"to": ["b"], "text": "other"})
    token = live("preview", *a)["preview"]
    with subprocess.Popen([sys.executable, "-I", str(CMD), "live", "release", *a, token],
                          env=box.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, pipesize=4096) as proc:
        try:
            first_byte = os.read(proc.stdout.fileno(), 1)
            status = live("status", crash)
            ready = live("preview", *b)
            ok(first_byte == b"{" and proc.poll() is None and status["members"][0]["state"] == "unknown"
               and live("release", *b, ready["preview"])["ok"], "stalled reader never holds the lock after commit")
        finally:
            proc.kill()
            proc.wait(timeout=3)
    ok(live("release", *a, token)["why"] == "unknown-delivery",
       "killing a client during handoff never authorizes replay")
    live("delete", crash)
    old = live("create", env=box.at(1000))["room"]
    live("join", old, "a", env=box.at(1100))
    ok(live("expire", "1", env=box.at(87500))["deleted"] == 0
       and live("expire", "--days", "1", env=box.at(87501))["deleted"] == 1
       and box.run("read", legacy)["ok"], "live expiry uses recorded activity independently of Review")


def main():
    with tempfile.TemporaryDirectory(prefix="c4-live-room.") as tmp:
        live_room(Box(tmp))
    with tempfile.TemporaryDirectory(prefix="c4-team-room.") as tmp:
        b = Box(tmp)
        # ---- nothing exists until a room is made
        ok(b.run("list") == b.run("list") and b.run("list")["rooms"] == [] and not b.state.exists(),
           "list on a fresh home: no rooms, and nothing is created")
        ok(b.run("delete", "--all")["deleted"] == 0 and b.run("expire")["deleted"] == 0 and not b.state.exists(),
           "delete and expire on a fresh home create nothing")
        ok(b.post("0" * 32, "x")["why"] == "unknown-room" and not b.state.exists(), "append to no room: refused, nothing created")

        # ---- round trip
        r = b.run("create", "--chat", "tok-1")
        room = r.get("room", "")
        f = b.rooms / (room + ".jsonl")
        ok(r["ok"] and len(room) == 32 and f.is_file(), "create gives a 32-hex room and its file")
        ok((b.rooms.stat().st_mode & 0o777) == 0o700 and (f.stat().st_mode & 0o777) == 0o600
           and ((b.state / "caelestia4").stat().st_mode & 0o777) == 0o700, "the folders are 0700 and the file 0600")
        text = "line one\nline two ☃ \U0001F600 \"quoted\" </b> \\ \t end"
        a = b.post(room, text)
        a2 = b.post(room, "second", sender="fake-b", attempt="a2", kind="partial")
        got = b.run("read", room)
        ok(a["seq"] == 1 and a2["seq"] == 2 and [p["text"] for p in got["posts"]] == [text, "second"]
           and got["posts"][1]["sender"] == "fake-b" and got["posts"][1]["kind"] == "partial" and got["damaged"] is False,
           "append then read gives the same text back, unicode and newlines included")
        ok([p["seq"] for p in b.run("read", room, "--after", "1")["posts"]] == [2], "read --after gives only later posts")
        ok(f.read_bytes().count(b"\n") == 3 and all(c < 128 for c in f.read_bytes()), "one line per post, plain ASCII on disk")
        listed = b.run("list")
        ok(len(listed["rooms"]) == 1 and listed["rooms"][0]["posts"] == 2 and "second" not in listed["_raw"]
           and "tok-1" not in listed["_raw"], "list counts posts and shows no text and no chat token")
        before = f.read_bytes()
        b.run("read", room); b.run("list")
        ok(f.read_bytes() == before, "reading and listing change nothing")

        # ---- the client's time is not taken; the command's is
        t0 = int(time.time()) + 100  # near the real time: create runs expiry, and the first room is from now
        r2 = b.run("create", "--chat", "tok-2", env=b.at(t0))["room"]
        b.post(r2, "timed", env=b.at(t0 + 5))
        ok(b.run("read", r2)["posts"][0]["at"] == t0 + 5 and b.run("read", r2)["created"] == t0, "times are the command's own")
        b.run("create", "--chat", "t", env={"CAELESTIA4_TEAM_ROOM_NOW": "5"})
        lone = [x for x in b.run("list")["rooms"] if x["room"] not in (room, r2)]
        ok(len(lone) == 1 and abs(lone[0]["created"] - time.time()) < 60, "the clock variable alone moves nothing")
        b.run("delete", lone[0]["room"])

        # ---- bad input: refused with a fixed word, nothing echoed
        secret = "SECRET-MARKER-91"
        bad = [
            b.run("append", room, stdin=b"not json " + secret.encode()),
            b.run("append", room, stdin=json.dumps({"sender": "a", "attempt": "a1", "kind": "reply", "text": secret, "extra": 1}).encode()),
            b.post(room, secret, sender="../x"), b.post(room, secret, sender="a b"), b.post(room, secret, kind="command"),
            b.post(room, ""), b.run("append", room, stdin=json.dumps({"sender": "a", "attempt": "a1", "kind": "reply", "text": 5}).encode()),
            b.run("append", room, stdin=b'{"sender":"a","attempt":"a1","kind":"reply","text":"\\ud800"}'),
            b.run("create", "--chat", "has space " + secret), b.run("create"), b.run("read", room, "--after", "-1"),
            b.run("nope", secret), b.run("expire", "--days", "0"), b.run("expire", "--days", "31"), b.run("delete"),
        ]
        ok(all(x["ok"] is False and x["_code"] == 1 and x["_err"] == "" and secret not in x["_raw"]
               and str(b.base) not in x["_raw"] for x in bad), "bad input is refused with a word; no text, token or path comes back")
        ok(len(b.run("read", room)["posts"]) == 2, "and nothing was appended")
        for name in ["../" + room, room.upper(), room + "/", room[:-1], room + "0", "..", "/etc/passwd", room + ".jsonl", ""]:
            for c in ("read", "append", "delete"):
                x = b.run(c, name, stdin=b"{}")
                if x["ok"] is not False or x["why"] not in ("bad-room", "bad-input"):
                    ok(False, "odd room name %r accepted by %s" % (name, c))
        ok(True, "odd room names (traversal, upper case, suffixes) are refused by read, append and delete")

        # ---- bounds: N fits, N+1 is refused whole
        ok(b.post(room, "x" * 16384)["ok"] and b.post(room, "x" * 16385)["why"] == "too-long"
           and b.post(room, "\U0001F600" * 8192)["ok"] and b.post(room, "\U0001F600" * 8192 + "x")["why"] == "too-long",
           "text: 16384 UTF-16 units fit, one more is refused (an emoji counts two)")
        ok(len(b.run("read", room)["posts"]) == 4 and b.run("read", room)["posts"][-1]["text"] == "\U0001F600" * 8192, "a refused post leaves no piece")
        full = b.run("create", "--chat", "full")["room"]
        for i in range(256):
            x = b.post(full, "p%d" % i)
        ok(x["seq"] == 256 and b.post(full, "one more")["why"] == "room-full" and len(b.run("read", full)["posts"]) == 256, "256 posts fit, the next is refused")
        big = b.run("create", "--chat", "big")["room"]
        n = 0
        while True:
            x = b.post(big, "é" * 16384)  # 6 bytes each on disk
            if not x["ok"]:
                break
            n += 1
        size = (b.rooms / (big + ".jsonl")).stat().st_size
        ok(x["why"] == "room-full" and n >= 5 and size <= (1 << 20) and b.run("read", big)["posts"][-1]["seq"] == n, "a room stops at 1 MiB with whole lines only")
        for x in (full, big):
            b.run("delete", x)
        made = [b.run("create", "--chat", "n%d" % i) for i in range(32)]
        have = len(b.run("list")["rooms"])
        ok(have == 32 and sum(1 for x in made if x["ok"]) == 30 and made[-1]["why"] == "too-many-rooms", "32 rooms at most")
        for x in made:
            if x["ok"]:
                b.run("delete", x["room"])

        # ---- more hostile input: a key given twice, a client's own time, identifiers at 64 and 65, a pipe
        ok(b.run("append", room, stdin=b'{"sender":"a","attempt":"a1","kind":"reply","text":"one","text":"two"}')["why"] == "bad-input"
           and b.run("append", room, stdin=json.dumps({"sender": "a", "attempt": "a1", "kind": "reply", "text": "t", "at": 1, "seq": 9}).encode())["why"] == "bad-input",
           "a key given twice, or a time and a number of the client's own, is refused")
        ok(b.post(room, "id64", sender="s" * 64, attempt="a" * 64)["ok"] and b.post(room, "id65", sender="s" * 65)["why"] == "bad-input"
           and b.post(room, "id65", attempt="a" * 65)["why"] == "bad-input", "identifiers: 64 characters fit, 65 are refused")
        ok(b.run("append", room, stdin=b"x" * (6 * 16384 + 4097))["why"] == "too-long", "oversized input is refused after a bounded read")
        fifo = "d" * 32
        os.mkfifo(b.rooms / (fifo + ".jsonl"), 0o600)
        ok(b.run("read", fifo)["why"] == "unsafe-file" and b.post(fifo, "x")["why"] == "unsafe-file", "a pipe named like a room is refused at once, without waiting on it")
        ok(b.run("delete", fifo)["why"] == "unsafe-file", "and not removed by delete")
        (b.rooms / (fifo + ".jsonl")).unlink()

        # ---- the last slot: two at once, one gets it
        cap = b.run("create", "--chat", "cap")["room"]
        for i in range(255):
            b.post(cap, "p")
        got = []
        ts = [threading.Thread(target=lambda: got.append(b.post(cap, "last"))) for _ in range(2)]
        [t.start() for t in ts]; [t.join() for t in ts]
        ok(sorted(x["ok"] for x in got) == [False, True] and len(b.run("read", cap)["posts"]) == 256, "two writers for the last post slot: exactly one gets it")
        b.run("delete", cap)
        have = len(b.run("list")["rooms"])
        fill = [b.run("create", "--chat", "f%d" % i)["room"] for i in range(31 - have)]
        got = []
        ts = [threading.Thread(target=lambda: got.append(b.run("create", "--chat", "lastroom"))) for _ in range(2)]
        [t.start() for t in ts]; [t.join() for t in ts]
        ok(sorted(x["ok"] for x in got) == [False, True] and len(b.run("list")["rooms"]) == 32, "two creates for the last room slot: exactly one gets it")
        for x in fill + [g["room"] for g in got if g["ok"]]:
            b.run("delete", x)

        # ---- delete while appending: every append either landed before the delete or found no room
        dr = b.run("create", "--chat", "delrace")["room"]
        got = []
        def spam():
            for i in range(200):  # until the room is gone
                got.append(b.post(dr, "n%d" % i))
                if not got[-1]["ok"]:
                    break
        t1 = threading.Thread(target=spam); t1.start()
        while len(got) < 3:
            time.sleep(0.01)
        deleted = b.run("delete", dr)
        t1.join()
        oks = [x for x in got if x["ok"]]
        ok(deleted["deleted"] == 1 and all(x["ok"] or x["why"] == "unknown-room" for x in got) and 3 <= len(oks) < 200 and len(got) == len(oks) + 1
           and not (b.rooms / (dr + ".jsonl")).exists() and got[-1]["why"] == "unknown-room",
           "delete during appends: earlier ones landed, later ones find no room, none writes to a removed file")

        # ---- two writers at once: every line whole, seqs unique
        c = b.run("create", "--chat", "race")["room"]
        res = []
        def writer(tag):
            for i in range(25):
                res.append(b.post(c, "%s-%d " % (tag, i) + "z" * 300, sender=tag))
        ts = [threading.Thread(target=writer, args=("w%d" % k,)) for k in range(4)]
        [t.start() for t in ts]; [t.join() for t in ts]
        posts = b.run("read", c)
        ok(all(x["ok"] for x in res) and [p["seq"] for p in posts["posts"]] == list(range(1, 101))
           and sorted(x["seq"] for x in res) == list(range(1, 101)) and posts["damaged"] is False, "four writers, 100 posts: all whole, seqs 1..100 once each")
        b.run("delete", c)

        # ---- damage
        d = b.run("create", "--chat", "dmg")["room"]
        df = b.rooms / (d + ".jsonl")
        b.post(d, "kept"); b.post(d, "also kept")
        whole = df.read_bytes()
        df.write_bytes(whole + b'{"seq": 3, "at": 1, "sender": "fake-a", "att')
        x = b.run("read", d)
        ok(x["ok"] and x["damaged"] is True and [p["text"] for p in x["posts"]] == ["kept", "also kept"], "a torn last line is dropped and reported")
        ok(b.post(d, "after tear")["why"] == "damaged" and df.read_bytes().startswith(whole), "nothing is appended after a torn line")
        lines = whole.split(b"\n")
        df.write_bytes(lines[0] + b"\n" + b"{broken\n" + lines[2] + b"\n")
        ok(b.run("read", d)["why"] == "damaged", "a malformed line in the middle refuses the read")
        df.write_bytes(lines[0] + b"\n" + lines[2] + b"\n" + lines[2] + b"\n")
        ok(b.run("read", d)["why"] == "damaged", "a wrong sequence number before the end refuses the read")
        # only the very end may be bad: it is dropped and reported, with what is before it intact
        for what, tailb in (("an empty object", b"{}\n"), ("a post with a key twice", lines[2].replace(b'"seq": 2', b'"seq": 3, "seq": 3') + b"\n"),
                            ("a post with a time that is not a number", lines[2].replace(b'"seq": 2', b'"seq": 3').replace(b'"at": ', b'"at": NaN, "x": ') + b"\n"),
                            ("a post with an unknown kind", lines[2].replace(b'"seq": 2', b'"seq": 3').replace(b'"reply"', b'"command"') + b"\n")):
            df.write_bytes(whole + tailb)
            x = b.run("read", d)
            ok(x["ok"] and x["damaged"] is True and [p["text"] for p in x["posts"]] == ["kept", "also kept"]
               and b.post(d, "no")["why"] == "damaged", "a last line that is %s is dropped and reported; nothing is appended after it" % what)
        df.write_bytes(lines[0] + b"\n" + b"{broken\n" + b'{"seq": 1, "at"')
        ok(b.run("read", d)["why"] == "damaged", "a broken line followed by a torn one is a hole in the middle: refused")
        df.write_bytes(lines[0] + b"\n" + lines[1].replace(b'"text": "kept"', b'"text": "kept", "text": "other"') + b"\n" + lines[2] + b"\n")
        ok(b.run("read", d)["why"] == "damaged" and b.run("read", d, "--after", "1")["why"] == "damaged", "a key given twice in an earlier post refuses the read, also with --after")
        hdr = json.loads(lines[0])
        for what, h in (("no chat word", {k: v for k, v in hdr.items() if k != "chat"}), ("a time that is not finite", dict(hdr, created=float("inf"))),
                        ("an extra field", dict(hdr, note="x"))):
            df.write_bytes(json.dumps(h).encode() + b"\n" + lines[1] + b"\n")
            ok(b.run("read", d)["why"] == "damaged", "a header with %s is refused" % what)
        # expiry never ages a file out by a readable beginning when the rest is damaged
        df.write_bytes(lines[0] + b"\n" + b"{broken\n" + lines[2] + b"\n")
        ok(b.run("expire", "--days", "1", env=b.at(4_100_000_000))["ok"] and df.exists(), "expiry leaves a damaged log for the user's own delete")
        for x in b.run("list")["rooms"]:
            if x["room"] != d:
                b.run("delete", x["room"])
        b.run("create", "--chat", "refill")
        other = b.run("create", "--chat", "other")["room"]
        df.write_bytes((b.rooms / (other + ".jsonl")).read_bytes())
        ok(b.run("read", d)["why"] == "damaged" and b.post(d, "x")["why"] == "damaged"
           and [x for x in b.run("list")["rooms"] if x["room"] == d] == [{"room": d, "damaged": True}], "a file holding another room's header is refused, and list marks it damaged")
        df.write_bytes(b"")
        ok(b.run("read", d)["why"] == "damaged" and "damaged" in json.dumps(b.run("list")["rooms"]), "an empty file is damaged, and list says so without failing")
        ok(b.run("delete", d)["deleted"] == 1 and not df.exists(), "a damaged log can still be deleted")
        b.run("delete", other)

        # ---- links, modes, strangers
        outside = b.base / "outside.txt"
        outside.write_text("OUTSIDE")
        s = b.run("create", "--chat", "safe")["room"]
        sf = b.rooms / (s + ".jsonl")
        b.post(s, "mine")
        link = "a" * 32
        (b.rooms / (link + ".jsonl")).symlink_to(outside)
        ok(b.run("read", link)["why"] == "unsafe-file" and b.post(link, "x")["why"] == "unsafe-file" and outside.read_text() == "OUTSIDE",
           "a symlinked room is refused and its target untouched")
        ok(b.run("expire", "--days", "1", env=b.at(4_000_000_000))["deleted"] >= 1 and (b.rooms / (link + ".jsonl")).is_symlink()
           and outside.read_text() == "OUTSIDE" and not sf.exists(), "expiry removes the old real room and never the link or its target")
        ok(b.run("delete", link)["why"] == "unsafe-file" and (b.rooms / (link + ".jsonl")).is_symlink() and outside.read_text() == "OUTSIDE",
           "delete refuses a link: it was not made by this command")
        x = b.run("delete", "--all")
        ok(x["ok"] and x["skipped"] == 1 and (b.rooms / (link + ".jsonl")).is_symlink() and outside.read_text() == "OUTSIDE", "delete --all skips it and says so")
        (b.rooms / (link + ".jsonl")).unlink()
        s = b.run("create", "--chat", "safe")["room"]
        sf = b.rooms / (s + ".jsonl")
        b.post(s, "mine")
        hard = b.base / "second-name"
        os.link(sf, hard)
        ok(b.run("read", s)["why"] == "unsafe-file" and b.post(s, "x")["why"] == "unsafe-file", "a file with a second name is refused")
        hard.unlink()
        os.link(sf, hard)
        ok(b.run("delete", s)["why"] == "unsafe-file" and sf.exists() and hard.exists(), "delete refuses a file with a second name")
        hard.unlink()
        sf.chmod(0o640)
        ok(b.run("read", s)["why"] == "unsafe-file" and b.run("delete", s)["why"] == "unsafe-file"
           and b.run("delete", "--all")["skipped"] == 1 and sf.exists(), "a group-readable file is refused by read, delete and delete --all")
        sf.chmod(0o600)
        b.rooms.chmod(0o750)
        ok(b.run("read", s)["why"] == "unsafe-folder" and b.run("create", "--chat", "x")["why"] == "unsafe-folder", "a group-readable rooms folder is refused")
        b.rooms.chmod(0o700)
        # not ours in the folder: left alone by everything
        (b.rooms / "notes.txt").write_text("keep me")
        (b.rooms / ("b" * 32 + ".jsonl.bak")).write_text("keep me too")
        (b.rooms / ("c" * 32 + ".jsonl")).mkdir()
        x = b.run("delete", "--all")
        ok(x["ok"] and x["skipped"] == 1 and (b.rooms / ("c" * 32 + ".jsonl")).is_dir(), "a folder named like a room is skipped by delete --all")
        (b.rooms / ("c" * 32 + ".jsonl")).rmdir()
        b.run("create", "--chat", "again")
        ok(b.run("delete", "--all")["ok"] and sorted(p.name for p in b.rooms.iterdir()) == [".lock", "b" * 32 + ".jsonl.bak", "notes.txt"],
           "delete --all removes room logs only; other files in the folder stay")
        # the folder itself replaced by a link
        real = b.base / "elsewhere"
        real.mkdir(mode=0o700)
        (b.rooms / "notes.txt").unlink(); (b.rooms / ("b" * 32 + ".jsonl.bak")).unlink(); (b.rooms / ".lock").unlink()
        b.rooms.rmdir()
        b.rooms.symlink_to(real)
        ok(b.run("create", "--chat", "x")["why"] == "unsafe-folder" and b.run("list")["why"] == "unsafe-folder" and tree(real) == [],
           "a rooms folder that is a link is refused, and nothing is written behind it")
        b.rooms.unlink()

        # ---- delete twice, expiry by recorded time
        t = 1_900_000_000
        day = 86400
        old = b.run("create", "--chat", "old", env=b.at(t))["room"]
        b.post(old, "old post", env=b.at(t + 10))
        fresh = b.run("create", "--chat", "fresh", env=b.at(t))["room"]
        b.post(fresh, "recent", env=b.at(t + 6 * day))
        empty = b.run("create", "--chat", "empty", env=b.at(t + 6.5 * day))["room"]
        # mtime says the opposite of what is recorded
        os.utime(b.rooms / (old + ".jsonl"), (t + 20 * day, t + 20 * day))
        os.utime(b.rooms / (fresh + ".jsonl"), (1, 1))
        ok(b.run("expire", env=b.at(t + 7 * day))["deleted"] == 0, "seven days are not yet over")
        x = b.run("expire", env=b.at(t + 7 * day + 11))
        left = [r["room"] for r in b.run("list")["rooms"]]
        ok(x["deleted"] == 1 and old not in left and fresh in left and empty in left, "expiry goes by the last post's recorded time, not by mtime")
        ok(b.run("expire", "--days", "1", env=b.at(t + 7 * day + 11))["deleted"] == 1 and b.run("list")["rooms"][0]["room"] == empty, "--days shortens it")
        made = b.run("create", "--chat", "later", env=b.at(t + 30 * day))
        ok(made["ok"] and [r["room"] for r in b.run("list")["rooms"]] == [made["room"]], "create runs expiry first")
        ok(b.run("delete", made["room"])["deleted"] == 1 and b.run("delete", made["room"])["deleted"] == 0
           and b.run("read", made["room"])["why"] == "unknown-room", "delete, then delete again: ok with nothing left")

        # ---- nothing outside the folder
        ok(tree(b.base / "home") == [] and outside.read_text() == "OUTSIDE"
           and sorted(p.name for p in b.state.iterdir()) == ["caelestia4"] and sorted(p.name for p in (b.state / "caelestia4").iterdir()) == ["rooms"],
           "nothing was written outside the rooms folder")
        # ---- a link on the way to the state folder (not root's): nothing is written behind it
        other = b.base / "other"; other.mkdir()
        (b.base / "alias").symlink_to(other)
        via = {"XDG_STATE_HOME": str(b.base / "alias" / "state")}
        ok(b.run("create", "--chat", "x", env=via)["why"] == "unsafe-folder" and b.run("list", env=via)["why"] == "unsafe-folder"
           and tree(other) == [], "a state folder reached through someone's link is refused; nothing is made behind the link")
        ok(b.run("create", "--chat", "x", env={"XDG_STATE_HOME": str(b.state) + "/../state/../x"})["why"] == "unsafe-folder" and not (b.base / "x").exists(),
           "a state folder with .. in it is refused")
        deep = {"XDG_STATE_HOME": str(b.base / "new" / "deep" / "state")}
        ok(b.run("create", "--chat", "x", env=deep)["ok"] and ((b.base / "new").stat().st_mode & 0o777) == 0o700, "missing parents are made, private")

        # ---- writes that go wrong (a test-only switch, ignored without the test variable)
        def faulty(name):
            return {"CAELESTIA4_TEAM_ROOM_TEST": "1", "CAELESTIA4_TEAM_ROOM_FAULT": name}
        nrooms = len(b.run("list")["rooms"])
        x = b.run("create", "--chat", "short", env=faulty("short-create"))
        ok(x["why"] == "write-failed" and len(b.run("list")["rooms"]) == nrooms and not [r for r in b.run("list")["rooms"] if r.get("damaged")],
           "a header cut short: create fails and leaves no file")
        ok(b.run("create", "--chat", "short", env={"CAELESTIA4_TEAM_ROOM_FAULT": "short-create"})["ok"], "the fault switch alone does nothing")
        w = b.run("create", "--chat", "w")["room"]
        wf = b.rooms / (w + ".jsonl")
        b.post(w, "first")
        good = wf.read_bytes()
        ok(b.post(w, "full disk", env=faulty("enospc-append"))["why"] == "write-failed" and wf.read_bytes() == good, "a disk full mid-line: refused, and the piece is taken back")
        ok(b.post(w, "sync fails", env=faulty("fsync-append"))["why"] == "write-failed" and wf.read_bytes() == good, "a failed sync: refused, and the line is taken back")
        x = b.post(w, "stuck", env=faulty("fsync-append-stuck"))
        ok(x["why"] == "unconfirmed" and wf.read_bytes() != good and b.run("read", w)["posts"][-1]["text"] == "stuck",
           "a failed sync that cannot be taken back is reported as unconfirmed, not as refused")
        ok(b.post(w, "next")["seq"] == 3 and [p["text"] for p in b.run("read", w)["posts"]] == ["first", "stuck", "next"], "and earlier posts are never lost")
        x = b.run("delete", w, env=faulty("fsync-delete"))
        ok(x["ok"] and x["deleted"] == 1 and not wf.exists(), "a delete whose folder sync fails still says the truth: the file is gone")

        # a relative state folder is not trusted
        ok(b.run("create", "--chat", "x", env={"XDG_STATE_HOME": "relative/state"})["why"] == "unsafe-folder", "a relative XDG_STATE_HOME is refused")
        # no state variable: under HOME
        e = dict(b.env); del e["XDG_STATE_HOME"]
        p = subprocess.run([sys.executable, "-I", str(CMD), "create", "--chat", "home"], capture_output=True, env=e)
        ok(json.loads(p.stdout)["ok"] and (b.base / "home/.local/state/caelestia4/rooms").is_dir(), "without XDG_STATE_HOME the folder is under ~/.local/state")

    # ---- create --days N: making a log expires old ones by the user's own retention (ai.review.keepDays), not 7
    with tempfile.TemporaryDirectory(prefix="c4-team-room-days.") as tmp:
        b = Box(tmp)
        day, t0 = 86400, 1_000_000
        names = lambda: [r["room"] for r in b.run("list")["rooms"]]
        old = b.run("create", "--chat", "old", env=b.at(t0))["room"]
        kept = b.run("create", "--chat", "n1", "--days", "30", env=b.at(t0 + 10 * day))
        ok(kept["ok"] and old in names(), "create --days 30 keeps a log 10 days old (the default 7 would remove it)")
        cut = b.run("create", "--chat", "n2", "--days", "9", env=b.at(t0 + 10 * day))
        ok(cut["ok"] and old not in names() and kept["room"] in names() and cut["room"] in names(),
           "create --days 9 removes it, and only it")
        have = sorted(names())
        bad = [b.run("create", "--chat", "x", *a) for a in
               (["--days", "0"], ["--days", "31"], ["--days", "x"], ["--days"], ["--weeks", "3"], ["--days", "3", "--days", "3"])]
        ok(all(x["ok"] is False and x["why"] == "bad-input" for x in bad) and sorted(names()) == have,
           "create with a bad --days is refused and makes nothing")

    print("team-room: %d checks" % count)
    print("team-room tests: " + ("OK" if fails == 0 else "%d FAILED" % fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
