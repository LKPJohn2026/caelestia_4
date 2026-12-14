#!/usr/bin/env python3
"""caelestia4: the review room's log. A standalone command that owns one private, append-only file per room.

The shell is one client of it (services/team/RoomStore.qml); nothing else writes these files. There is no daemon
and no network: every call opens the folder, does one thing under a lock, prints one JSON line and exits.

  team-room.py create --chat TOKEN      a new room                      {"ok": true, "room": ID}
  team-room.py append ROOM              one post, as JSON on stdin      {"ok": true, "seq": N}
  team-room.py read ROOM [--after N]    the posts                       {"ok": true, "posts": [...]}
  team-room.py list                     the rooms, without any text
  team-room.py delete ROOM | --all      remove a log (or every log)
  team-room.py expire [--days N]        remove logs older than N days (default 7)

Exit 0 with {"ok": true, ...}; exit 1 with {"ok": false, "why": WORD}. WORD is a fixed word: an error never
repeats the text, the token or a path it was given.

The folder is ${XDG_STATE_HOME:-~/.local/state}/caelestia4/rooms, mode 0700; each room is ID.jsonl, mode 0600,
ID being 32 hex digits this command chose. A file that is a link, has a second name, belongs to someone else or
can be read by others is refused and left as it is. Times are this command's own, never the client's.

What this protects against is a mistake or a planted file, not the user's own programs: anything running as the
user can read and change these files, as it can every other file of theirs. Commands that go through this script
are serialized by one lock on the folder, taken before a room is looked up and held until the change is done, so
an append never lands in a file a delete or the expiry has already removed.
"""
import errno
import fcntl
import json
import math
import os
import re
import secrets
import stat
import sys
import time

VERSION = 1
DAYS = 7
MAX_ROOMS = 32
MAX_POSTS = 256
MAX_BYTES = 1 << 20
MAX_TEXT = 16384  # UTF-16 units, as the shell counts a string's length
MAX_STDIN = 6 * MAX_TEXT + 4096  # a UTF-16 unit is at most six bytes as a JSON escape
KINDS = ("reply", "partial", "notice")
ROOM = re.compile(r"[0-9a-f]{32}\Z")
WORD = re.compile(r"[A-Za-z0-9._-]{1,64}\Z")
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
FILE_FLAGS = os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK


class Refuse(Exception):
    """A refusal with its fixed word."""


def now():
    # Tests move the clock; a plain environment variable alone must never do that for a user
    if os.environ.get("CAELESTIA4_TEAM_ROOM_TEST") == "1" and "CAELESTIA4_TEAM_ROOM_NOW" in os.environ:
        return float(os.environ["CAELESTIA4_TEAM_ROOM_NOW"])
    return time.time()


def owned_dir(fd):
    st = os.fstat(fd)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o077:
        raise Refuse("unsafe-folder")


def fault(name):
    """Tests break one step on purpose; a plain environment variable alone must never do that for a user."""
    return os.environ.get("CAELESTIA4_TEAM_ROOM_TEST") == "1" and os.environ.get("CAELESTIA4_TEAM_ROOM_FAULT") == name


def step(parent, name, create):
    """One path component, opened from its parent without following a link. None when missing and not made."""
    try:
        return os.open(name, DIR_FLAGS, dir_fd=parent)
    except FileNotFoundError:
        if not create:
            return None
        try:
            os.mkdir(name, 0o700, dir_fd=parent)
        except FileExistsError:
            pass
        try:
            return os.open(name, DIR_FLAGS, dir_fd=parent)
        except OSError:
            raise Refuse("unsafe-folder")
    except OSError:
        # A link. One the system made (root's, like /home on some systems) is part of the machine's layout and is
        # followed; anyone else's could send the log somewhere it does not belong
        try:
            st = os.stat(name, dir_fd=parent, follow_symlinks=False)
            if stat.S_ISLNK(st.st_mode) and st.st_uid == 0:
                return os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC, dir_fd=parent)
        except OSError:
            pass
        raise Refuse("unsafe-folder")


def open_folder(create):
    """The rooms folder as a descriptor. Every component of the path is opened from the one before it, from the
    root down; missing ones are made private. A link on the way is refused, with one exception (step): a link
    that root owns is followed, wherever it is on the path, and what it leads to still has to pass the owner and
    mode checks below. Room files and the lock never follow a link. None when the folder is not there and not made."""
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    if not os.path.isabs(base):
        raise Refuse("unsafe-folder")
    parts = [p for p in base.split("/") if p and p != "."]
    if ".." in parts:  # never collapsed as text: what it means depends on links
        raise Refuse("unsafe-folder")
    fd = os.open("/", DIR_FLAGS)
    try:
        for i, name in enumerate(parts + ["caelestia4", "rooms"]):
            nxt = step(fd, name, create)
            os.close(fd)
            fd = nxt
            if fd is None:
                return None
            if i >= len(parts) - 1:
                # The state folder is the user's own and may be 0755; nobody else may write in it or below
                st = os.fstat(fd)
                if st.st_uid != os.getuid() or st.st_mode & 0o022:
                    raise Refuse("unsafe-folder")
        owned_dir(fd)  # the rooms folder itself: nobody else may even list it
        return fd
    except BaseException:
        if fd is not None:
            try:
                os.close(fd)
            except OSError:
                pass
        raise


def lock(folder):
    """One lock for the folder: appends, deletes and expiry never interleave. Released when the process ends."""
    fd = os.open(".lock", os.O_RDWR | os.O_CREAT | FILE_FLAGS, 0o600, dir_fd=folder)
    check_file(fd)
    deadline = time.monotonic() + 5
    while True:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return fd
        except OSError as e:
            if e.errno not in (errno.EAGAIN, errno.EACCES):
                raise Refuse("busy")
            if time.monotonic() > deadline:
                raise Refuse("busy")
            time.sleep(0.02)


def check_file(fd):
    st = os.fstat(fd)
    if (not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o077
            or st.st_nlink != 1):
        raise Refuse("unsafe-file")
    return st


def open_room(folder, room, flags):
    if not isinstance(room, str) or not ROOM.match(room):
        raise Refuse("bad-room")
    try:
        fd = os.open(room + ".jsonl", flags | FILE_FLAGS, dir_fd=folder)
    except FileNotFoundError:
        raise Refuse("unknown-room")
    except OSError:
        raise Refuse("unsafe-file")  # a link (ELOOP), a folder, a device
    try:
        check_file(fd)
    except BaseException:
        os.close(fd)
        raise
    return fd


def units(text):
    return len(text.encode("utf-16-le", "surrogatepass")) // 2


def once(pairs):
    """A JSON object with a key given twice is refused: which value was meant?"""
    out = dict(pairs)
    if len(out) != len(pairs):
        raise ValueError
    return out


def a_time(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value >= 0


def a_header(row):
    return (isinstance(row, dict) and set(row) == {"v", "room", "created", "chat"} and row["v"] == VERSION
            and isinstance(row["room"], str) and ROOM.match(row["room"]) and a_time(row["created"])
            and isinstance(row["chat"], str) and WORD.match(row["chat"]))


def a_post(row, seq):
    if not (isinstance(row, dict) and set(row) == {"seq", "at", "sender", "attempt", "kind", "text"}
            and type(row["seq"]) is int and row["seq"] == seq and a_time(row["at"])
            and isinstance(row["sender"], str) and WORD.match(row["sender"])
            and isinstance(row["attempt"], str) and WORD.match(row["attempt"])
            and row["kind"] in KINDS and isinstance(row["text"], str) and row["text"] != ""):
        return False
    try:
        row["text"].encode("utf-8")
    except UnicodeEncodeError:
        return False
    return units(row["text"]) <= MAX_TEXT


def parse(fd, strict_tail=False):
    """(header, posts, damaged, size). Every line is checked in full, the header and each post. Only the very
    end of the file may be bad, a line cut off by a crash or a last post that does not hold: it is dropped and
    reported. Anything bad before that refuses the whole file: a log is not read around a hole."""
    st = os.fstat(fd)
    if st.st_size > MAX_BYTES + 65536:
        raise Refuse("damaged")
    os.lseek(fd, 0, os.SEEK_SET)
    data = b""
    while len(data) <= st.st_size:
        chunk = os.read(fd, 65536)
        if not chunk:
            break
        data += chunk
    lines = data.split(b"\n")
    tail = lines.pop()  # after the last newline: empty when the file is whole
    damaged = tail != b""
    head, posts = None, []
    for i, raw in enumerate(lines):
        try:
            row = json.loads(raw.decode("utf-8"), object_pairs_hook=once, parse_constant=lambda _c: None)
        except (ValueError, UnicodeDecodeError, RecursionError):
            row = None
        good = a_header(row) if i == 0 else a_post(row, len(posts) + 1)
        if not good:
            # the physical last thing in the file, and not the header
            if i > 0 and i == len(lines) - 1 and tail == b"":
                damaged = True
                break
            raise Refuse("damaged")
        if i == 0:
            head = row
        else:
            posts.append(row)
    if head is None:
        raise Refuse("damaged")
    if damaged and strict_tail:
        raise Refuse("damaged")
    return head, posts, damaged, st.st_size


def remove(folder, room, fd):
    """Unlink a room whose open descriptor passed check_file, only if the name still is that file."""
    try:
        there = os.stat(room + ".jsonl", dir_fd=folder, follow_symlinks=False)
    except FileNotFoundError:
        return False
    mine = os.fstat(fd)
    if (there.st_ino, there.st_dev) != (mine.st_ino, mine.st_dev):
        raise Refuse("unsafe-file")
    os.unlink(room + ".jsonl", dir_fd=folder)
    return True


def rooms(folder):
    """Names in the folder that are room files; anything else there is not ours and is left alone."""
    out = []
    for name in sorted(os.listdir(folder)):
        if name.endswith(".jsonl") and ROOM.match(name[:-6]):
            out.append(name[:-6])
    return out


def last_time(head, posts):
    return posts[-1]["at"] if posts else head["created"]


def expire_locked(folder, days):
    limit = now() - days * 86400
    gone = 0
    for room in rooms(folder):
        try:
            fd = open_room(folder, room, os.O_RDONLY)
        except Refuse:
            continue  # not safely ours: never removed by a timer
        try:
            head, posts, _damaged, _size = parse(fd)
            if head["room"] != room:
                continue
            old = last_time(head, posts) < limit
        except Refuse:
            continue  # unreadable: left for the user's own delete
        finally:
            os.close(fd)
        if old:
            try:
                fd = open_room(folder, room, os.O_RDONLY)
                try:
                    if remove(folder, room, fd):
                        gone += 1
                finally:
                    os.close(fd)
            except (Refuse, OSError):
                continue
    return gone


def cmd_create(args):
    if len(args) != 2 or args[0] != "--chat" or not WORD.match(args[1]):
        raise Refuse("bad-input")
    folder = open_folder(True)
    lock(folder)
    expire_locked(folder, DAYS)
    if len(rooms(folder)) >= MAX_ROOMS:
        raise Refuse("too-many-rooms")
    room = secrets.token_hex(16)
    fd = os.open(room + ".jsonl", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_APPEND | FILE_FLAGS, 0o600,
                 dir_fd=folder)
    try:
        os.fchmod(fd, 0o600)  # whatever the umask
        line = (json.dumps({"v": VERSION, "room": room, "created": now(), "chat": args[1]}, ensure_ascii=True)
                + "\n").encode()
        if os.write(fd, line[:4] if fault("short-create") else line) != len(line):
            raise OSError
        os.fsync(fd)
    except OSError:
        # A room without a whole header is no room: take the new file away again (it is ours, just made)
        try:
            os.unlink(room + ".jsonl", dir_fd=folder)
        except OSError:
            pass
        raise Refuse("write-failed")
    try:
        os.fsync(folder)
    except OSError:
        pass
    return {"room": room}


def cmd_append(args):
    if len(args) != 1:
        raise Refuse("bad-input")
    raw = sys.stdin.buffer.read(MAX_STDIN + 1)
    if len(raw) > MAX_STDIN:
        raise Refuse("too-long")
    try:
        post = json.loads(raw.decode("utf-8"), object_pairs_hook=once)
    except (ValueError, UnicodeDecodeError, RecursionError):
        raise Refuse("bad-input")
    if (not isinstance(post, dict) or set(post) != {"sender", "attempt", "kind", "text"}
            or not isinstance(post["sender"], str) or not WORD.match(post["sender"])
            or not isinstance(post["attempt"], str) or not WORD.match(post["attempt"])
            or post["kind"] not in KINDS or not isinstance(post["text"], str) or post["text"] == ""):
        raise Refuse("bad-input")
    try:
        post["text"].encode("utf-8")
    except UnicodeEncodeError:
        raise Refuse("bad-input")  # a lone surrogate: not text
    if units(post["text"]) > MAX_TEXT:
        raise Refuse("too-long")
    folder = open_folder(False)
    if folder is None:
        raise Refuse("unknown-room")
    lock(folder)
    fd = open_room(folder, args[0], os.O_RDWR | os.O_APPEND)
    head, posts, _damaged, size = parse(fd, strict_tail=True)  # never append after a torn line
    if head["room"] != args[0]:
        raise Refuse("damaged")
    if len(posts) >= MAX_POSTS:
        raise Refuse("room-full")
    seq = len(posts) + 1
    line = (json.dumps({"seq": seq, "at": now(), "sender": post["sender"], "attempt": post["attempt"],
                        "kind": post["kind"], "text": post["text"]}, ensure_ascii=True) + "\n").encode()
    if size + len(line) > MAX_BYTES:
        raise Refuse("room-full")
    try:
        if fault("enospc-append"):
            os.write(fd, line[:7])
            raise OSError(errno.ENOSPC, "test")
        if os.write(fd, line) != len(line):
            raise OSError
        if fault("fsync-append") or fault("fsync-append-stuck"):
            raise OSError(errno.EIO, "test")
        os.fsync(fd)
    except OSError:
        # A short write (disk full) or a failed sync: take the line back, so the log has whole, synced lines only.
        # If even that fails the line may be there or not: say so, and let nobody try again by themselves
        try:
            if fault("fsync-append-stuck"):
                raise OSError(errno.EIO, "test")
            os.ftruncate(fd, size)
            os.fsync(fd)
        except OSError:
            raise Refuse("unconfirmed")
        raise Refuse("write-failed")
    return {"seq": seq}


def cmd_read(args):
    after = 0
    if len(args) == 3 and args[1] == "--after" and re.match(r"[0-9]{1,6}\Z", args[2]):
        after = int(args[2])
    elif len(args) != 1:
        raise Refuse("bad-input")
    folder = open_folder(False)
    if folder is None:
        raise Refuse("unknown-room")
    lock(folder)
    fd = open_room(folder, args[0], os.O_RDONLY)
    head, posts, damaged, _size = parse(fd)
    if head["room"] != args[0]:
        raise Refuse("damaged")
    return {"room": args[0], "created": head["created"], "damaged": damaged,
            "posts": [p for p in posts if p["seq"] > after]}


def cmd_list(args):
    if args:
        raise Refuse("bad-input")
    folder = open_folder(False)
    out = []
    if folder is not None:
        lock(folder)
        for room in rooms(folder):
            try:
                fd = open_room(folder, room, os.O_RDONLY)
            except Refuse:
                continue
            try:
                head, posts, _damaged, size = parse(fd)
                if head["room"] != room:
                    raise Refuse("damaged")
                out.append({"room": room, "created": head["created"], "last": last_time(head, posts),
                            "posts": len(posts), "bytes": size})
            except Refuse:
                out.append({"room": room, "damaged": True})
            finally:
                os.close(fd)
    return {"rooms": out}


def cmd_delete(args):
    if len(args) != 1 or not (args[0] == "--all" or ROOM.match(args[0])):
        raise Refuse("bad-input")
    folder = open_folder(False)
    if folder is None:
        return {"deleted": 0, "skipped": 0}
    lock(folder)
    gone = skipped = 0
    # A log is removed whatever its content (a damaged one too), but only a plain private file of the user's with
    # one name. A link, a pipe, a file someone else can read: not made by this command, so not removed by it
    for room in (rooms(folder) if args[0] == "--all" else [args[0]]):
        try:
            fd = open_room(folder, room, os.O_RDONLY)
        except Refuse as e:
            if str(e) == "unknown-room":
                continue
            if args[0] != "--all":
                raise
            skipped += 1
            continue
        try:
            if remove(folder, room, fd):
                gone += 1
        except OSError:
            raise Refuse("delete-failed")
        finally:
            os.close(fd)
    try:
        if fault("fsync-delete"):
            raise OSError(errno.EIO, "test")
        os.fsync(folder)
    except OSError:
        pass  # the names are gone; that the folder is not yet synced does not bring them back
    return {"deleted": gone, "skipped": skipped}


def cmd_expire(args):
    days = DAYS
    if len(args) == 2 and args[0] == "--days" and re.match(r"[0-9]{1,2}\Z", args[1]) and 1 <= int(args[1]) <= 30:
        days = int(args[1])
    elif args:
        raise Refuse("bad-input")
    folder = open_folder(False)
    if folder is None:
        return {"deleted": 0}
    lock(folder)
    return {"deleted": expire_locked(folder, days)}


COMMANDS = {"create": cmd_create, "append": cmd_append, "read": cmd_read, "list": cmd_list,
            "delete": cmd_delete, "expire": cmd_expire}


def main(argv):
    try:
        if len(argv) < 2 or argv[1] not in COMMANDS:
            raise Refuse("bad-input")
        os.umask(0o077)
        out = COMMANDS[argv[1]](argv[2:])
        out["ok"] = True
        code = 0
    except Refuse as e:
        out, code = {"ok": False, "why": str(e)}, 1
    except Exception:  # never a traceback: it would name paths
        out, code = {"ok": False, "why": "failed"}, 1
    sys.stdout.write(json.dumps(out, ensure_ascii=True) + "\n")
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv))
