#!/usr/bin/env python3
"""caelestia4: runs an ACP agent for the sidebar (services/acp/AcpClient.qml) and sits between the two.

Usage: acp-relay.py --max-line BYTES [--] ARGV...

Why a relay: Quickshell's SplitParser keeps a whole line in memory with no limit, and on a shell reload only the
direct child is killed. So:
- ARGV runs in a process group of its own (no shell, argv as given). Exit code: the agent's (127 when ARGV cannot
  be found, 126 when it cannot be run: the sidebar reads those as "not installed").
- Our stdin goes to the agent's stdin as it comes.
- The agent's stdout is read in 64 KiB blocks. A line that ends within --max-line bytes is passed on whole. A longer
  one is never held past the cap: its first and last 512 bytes are kept, the rest is thrown away up to the newline,
  and one line is written in its place:
    {"jsonrpc":"2.0","method":"_caelestia4/dropped","params":{"bytes":N,"id":<id or null>,"method":<name or null>}}
  id and method are the top-level ones found in those first 512 bytes, or else as the last member of the object (a
  writer that puts "id" after a large "result"), so the client can fail its request or answer the agent's. A string
  id is passed on decoded, up to 128 characters.
- The agent's stderr is drained (an agent that writes a lot must not block on a full pipe) and thrown away, except
  the last 20 lines, each cut to 300 characters. When the agent ends by itself within 10 s of its start, those lines
  go to our stderr with anything that looks like an email address replaced by [email]: they say why it did not
  start. The agent's stderr can hold the account email and org, so nothing else of it is ever printed.
- stdin EOF (the shell closed its end: a reload, a crash, a stop), or TERM, INT or HUP to the relay: TERM to the
  agent's group, KILL to whatever is left of it after 1.5 s, then exit. 1.5 s is well before the KILL of the relay's
  own group by the client (4 s) or by the timeout it runs under (6 s): the relay is never killed before it has
  ended the agent's group. When the agent ends, what is left of its group
  is ended the same way, so nothing it started outlives it.
Standard library only; run as python3 -I.
"""
import collections
import json
import os
import re
import select
import signal
import subprocess
import sys
import threading
import time

BLOCK = 64 * 1024
HEAD = 512                 # bytes of a dropped line kept to find its id and method
MIN_LINE = 1024            # a smaller cap would drop the agent's normal replies
MAX_LINE = 1 << 30
STDERR_LINES = 20
STDERR_CHARS = 300
EARLY_EXIT = 10.0          # seconds: an exit sooner than this prints the stderr tail
KILL_AFTER = 1.5           # well under the client's KILL (4 s) and timeout's --kill-after (6 s): see present.js
# Anything with an @ inside a run of non-space characters, wider than the spec's \S+@\S+ so a line cut at 300
# characters right after the @ still hides the name before it
EMAIL = re.compile(r"\S*@\S*")
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]")
ID_MAX = 128
JSON_STRING = re.compile(r'"((?:[^"\\]|\\.)*)"')
METHOD_NAME = re.compile(r"[A-Za-z0-9_$./-]{1,128}\Z")


def usage(msg):
    print(f"acp-relay.py: {msg}\nusage: acp-relay.py --max-line BYTES [--] ARGV...", file=sys.stderr)
    sys.exit(2)


def parse_args(argv):
    if len(argv) < 2 or argv[0] != "--max-line":
        usage("--max-line comes first")
    try:
        cap = int(argv[1])
    except ValueError:
        usage("--max-line needs a whole number of bytes")
    if not MIN_LINE <= cap <= MAX_LINE:
        usage(f"--max-line must be between {MIN_LINE} and {MAX_LINE}")
    rest = argv[2:]
    if rest[:1] == ["--"]:
        rest = rest[1:]
    if not rest:
        usage("no agent command")
    return cap, rest


def top_level_fields(head):
    """The top-level "id" and "method" values in the start of a JSON object, or None for each.

    A small scanner, not a regex over the whole text: a dropped session/update can hold "id" keys deeper down (a
    config option, a tool call), and those must not be read as a request id. Only plain values count: a number, or
    a short string with no escapes; anything else is None.
    """
    found = {"id": None, "method": None}
    text = head.decode("utf-8", "replace")
    i, n, depth = 0, len(text), 0
    expect_key = False
    while i < n:
        c = text[i]
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            if j >= n:
                break                                   # the string runs past the head
            s = text[i + 1:j]
            i = j + 1
            if depth == 1 and expect_key:
                k = i
                while k < n and text[k] in " \t\r\n":
                    k += 1
                if k < n and text[k] == ":" and s in found:
                    k += 1
                    while k < n and text[k] in " \t\r\n":
                        k += 1
                    found[s] = plain_value(s, text[k:])
                expect_key = False
            continue
        if c in "{[":
            depth += 1
            expect_key = c == "{"
        elif c in "}]":
            depth -= 1
        elif c == "," and depth == 1:
            expect_key = True
        i += 1
    return found["id"], found["method"]


def plain_value(key, text):
    """The value at the start of text for a top-level "id" or "method": a number (id only) or a string, else None."""
    m = re.match(r'-?\d{1,15}(?=[,}\s])', text)
    if m:
        return int(m.group(0)) if key == "id" else None
    m = JSON_STRING.match(text)
    if not m:
        return None
    try:
        v = json.loads(m.group(0))
    except ValueError:
        return None
    if key == "id":
        return v if 0 < len(v) <= ID_MAX else None
    return v if METHOD_NAME.match(v) else None


def last_member(tail):
    """(key, value) of the top-level object's last member when that value is a plain number or string, from the
    end of the line: right before the closing brace no nested value can end, so that member is a top-level one."""
    text = tail.decode("utf-8", "replace").rstrip(" \t\r\n")
    if not text.endswith("}"):
        return None, None
    text = text[:-1].rstrip(" \t\r\n")
    m = re.search(r'"((?:[^"\\]|\\.)*)"\s*:\s*(-?\d{1,15}|"(?:[^"\\]|\\.)*")$', text)
    if not m:
        return None, None
    # The key's opening quote must not be an escaped one inside a longer string
    before = text[:m.start()].rstrip(" \t\r\n")
    if not before.endswith((",", "{")):
        return None, None
    key = m.group(1)
    if key not in ("id", "method"):
        return None, None
    return key, plain_value(key, m.group(2) + "}")


def dropped_line(size, head, tail=b""):
    ident, method = top_level_fields(head)
    key, value = last_member(tail)
    if key == "id" and ident is None:
        ident = value
    elif key == "method" and method is None:
        method = value
    msg = {"jsonrpc": "2.0", "method": "_caelestia4/dropped", "params": {"bytes": size, "id": ident, "method": method}}
    return (json.dumps(msg, separators=(",", ":")) + "\n").encode()


class LineCap:
    """Splits the agent's stdout into lines; passes those within the cap, replaces longer ones by a marker."""

    def __init__(self, cap):
        self.cap = cap
        self.buf = bytearray()
        self.dropping = False
        self.head = b""
        self.tail = b""
        self.size = 0

    def feed(self, chunk):
        out = []
        start, n = 0, len(chunk)
        view = memoryview(chunk)
        while start < n:
            nl = chunk.find(b"\n", start)
            end = nl if nl >= 0 else n
            piece = view[start:end]
            if self.dropping:
                self.size += len(piece)
                self.tail = (self.tail + bytes(piece[-HEAD:]))[-HEAD:]
            elif len(self.buf) + len(piece) > self.cap:
                # Over the cap: keep only the head, never the rest
                need = HEAD - len(self.buf)
                self.head = bytes(self.buf[:HEAD]) + (bytes(piece[:need]) if need > 0 else b"")
                self.tail = (bytes(self.buf[-HEAD:]) + bytes(piece[-HEAD:]))[-HEAD:]
                self.size = len(self.buf) + len(piece)
                self.buf = bytearray()
                self.dropping = True
            else:
                self.buf += piece
            if nl < 0:
                break
            out.append(self.end_line())
            start = nl + 1
        return b"".join(out)

    def end_line(self):
        if self.dropping:
            line = dropped_line(self.size, self.head, self.tail)
            self.dropping, self.head, self.tail, self.size = False, b"", b"", 0
        else:
            line = bytes(self.buf) + b"\n"
        self.buf = bytearray()
        return line

    def flush(self):
        """At the agent's EOF: a last line with no newline is passed on as if it had one."""
        if self.dropping or self.buf:
            return self.end_line()
        return b""


class StderrTail:
    """Reads the agent's stderr to the end, keeping only its last lines, each cut short."""

    def __init__(self, fd):
        self.fd = fd
        self.lines = collections.deque(maxlen=STDERR_LINES)
        self.partial = bytearray()
        self.lock = threading.Lock()
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()

    def add(self, raw):
        # Kept raw: the redaction runs in text(), on the few lines kept. Run here on every line it would cost far more
        # than the reading (EMAIL backtracks on a long line with no "@": 50 MiB of such lines took about 25 s)
        with self.lock:
            self.lines.append(raw)

    @staticmethod
    def clean(raw):
        text = raw.decode("utf-8", "replace")
        text = EMAIL.sub("[email]", text)               # before the cut: a cut can't split an address open
        return CONTROL.sub("?", text)[:STDERR_CHARS]

    def run(self):
        keep = STDERR_CHARS * 4                         # room for the redaction to see a whole address
        while True:
            try:
                chunk = os.read(self.fd, BLOCK)
            except OSError:
                break
            if not chunk:
                break
            start = 0
            while True:
                nl = chunk.find(b"\n", start)
                part = chunk[start:] if nl < 0 else chunk[start:nl]
                room = keep - len(self.partial)
                if room > 0:
                    self.partial += part[:room]
                if nl < 0:
                    break
                self.add(bytes(self.partial))
                self.partial = bytearray()
                start = nl + 1
        if self.partial:
            self.add(bytes(self.partial))
            self.partial = bytearray()

    def text(self):
        with self.lock:
            kept = list(self.lines)
        return "\n".join(self.clean(raw) for raw in kept)


class Relay:
    def __init__(self, cap, argv):
        self.cap = cap
        self.argv = argv
        self.proc = None
        self.pgid = None
        self.stopping = False
        # A signal can interrupt another signal or Popen itself. Buffer the
        # notification without locking or starting threads in the handler.
        self.stop_read, self.stop_write = os.pipe()
        os.set_blocking(self.stop_write, False)

    def start(self):
        try:
            self.proc = subprocess.Popen(self.argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                         stderr=subprocess.PIPE, start_new_session=True, bufsize=0)
        except FileNotFoundError:
            print(f"acp-relay.py: {os.path.basename(self.argv[0])}: not found", file=sys.stderr)
            sys.exit(127)
        except (PermissionError, OSError) as e:
            print(f"acp-relay.py: {os.path.basename(self.argv[0])}: cannot run ({e.strerror or 'error'})",
                  file=sys.stderr)
            sys.exit(126)
        self.pgid = self.proc.pid          # start_new_session: the agent leads its own group
        self.started = time.monotonic()

    def group_alive(self):
        if self.proc.poll() is None:
            return True
        try:
            os.killpg(self.pgid, 0)
            return True
        except (ProcessLookupError, PermissionError):
            return False

    def signal_group(self, sig):
        try:
            os.killpg(self.pgid, sig)
        except (ProcessLookupError, PermissionError):
            pass

    def end_group(self):
        """TERM to the agent's group; KILL to what is left after KILL_AFTER. Returns when the group is gone."""
        self.signal_group(signal.SIGTERM)
        deadline = time.monotonic() + KILL_AFTER
        while time.monotonic() < deadline:
            if not self.group_alive():
                return
            time.sleep(0.05)
        self.signal_group(signal.SIGKILL)
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline and self.group_alive():
            time.sleep(0.05)

    def stop(self):
        self.stopping = True
        try:
            os.write(self.stop_write, b"x")
        except BlockingIOError:
            pass  # A full pipe already contains a stop request.

    def await_stop(self):
        # One reader owns cleanup, even if EOF and several signals coincide.
        os.read(self.stop_read, 1)
        self.end_group()

    def pump_stdin(self):
        """Our stdin to the agent's. EOF means the shell's end is gone: end the agent."""
        dest = self.proc.stdin.fileno()
        while True:
            try:
                chunk = os.read(0, BLOCK)
            except OSError:
                chunk = b""
            if not chunk:
                break
            try:
                view = memoryview(chunk)
                while view:
                    view = view[os.write(dest, view):]
            except OSError:
                break                       # the agent closed its stdin or ended: stdout tells the rest
        try:
            self.proc.stdin.close()
        except OSError:
            pass
        self.stop()

    def write_out(self, data):
        if not data:
            return True
        try:
            view = memoryview(data)
            while view:
                view = view[os.write(1, view):]
            return True
        except OSError:
            self.stop()                     # nobody reads us any more
            return False

    def pump_stdout(self):
        fd = self.proc.stdout.fileno()
        lines = LineCap(self.cap)
        exited_at = None
        while True:
            if exited_at is None and self.proc.poll() is not None:
                exited_at = time.monotonic()
            # Once the agent has ended, something it started may still hold the pipe open: read what is there for
            # a short while, not until that one ends
            if exited_at is not None and time.monotonic() - exited_at > 0.5:
                break
            try:
                ready, _, _ = select.select([fd], [], [], 0.2)
            except InterruptedError:
                continue
            if not ready:
                continue
            try:
                chunk = os.read(fd, BLOCK)
            except OSError:
                chunk = b""
            if not chunk:
                break
            self.write_out(lines.feed(chunk))
        self.write_out(lines.flush())

    def run(self):
        self.start()
        # Consume even a request received during spawn, once pgid is known.
        threading.Thread(target=self.await_stop, daemon=True).start()
        tail = StderrTail(self.proc.stderr.fileno())
        threading.Thread(target=self.pump_stdin, daemon=True).start()
        self.pump_stdout()
        code = self.proc.wait()
        by_itself = not self.stopping
        if self.group_alive():
            self.stop()
        # Wait for the group to be gone (the cleanup thread, or the agent's own exit), at most TERM + KILL time
        deadline = time.monotonic() + KILL_AFTER + 2.5
        while time.monotonic() < deadline and self.group_alive():
            time.sleep(0.05)
        tail.thread.join(0.5)
        if by_itself and time.monotonic() - self.started < EARLY_EXIT:
            text = tail.text()
            if text:
                print(f"acp-relay.py: the agent ended with code {code}; its last lines:\n{text}", file=sys.stderr)
        if code < 0:
            return 128 - code               # killed by a signal: the shell's convention
        return code


def main():
    cap, argv = parse_args(sys.argv[1:])
    relay = Relay(cap, argv)

    def on_signal(signum, frame):
        relay.stop()

    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, on_signal)
    sys.exit(relay.run())


if __name__ == "__main__":
    main()
