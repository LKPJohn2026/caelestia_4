#!/usr/bin/env python3
"""caelestia4: file and folder names for the launcher's list (modules/caelestia/launcher/services/Files.qml runs it while
the launcher is open and ends it when that closes).

  python3 -I launcher-files.py [--max-entries N] FOLDER...

Each line on stdin is a question, {"id": n, "q": "text"}; each line on stdout an answer to the latest one:
  {"id": n, "done": bool, "rows": [{"path", "name", "dir", "folder": bool}, ...]}       best first, at most 8
A question that comes while the folders are still being read gets what is known so far, once there is something, with
done false, and one last answer when all are read. The end of stdin ends it.

It reads the names in the folders and keeps them in memory: nothing is written, no file is opened and no network is used.
Hidden names and folders full of a program's own files (SKIP) are left out, links are not followed and other file systems
not entered. The folders are read level by level, so a tree over the limits (MAX_ENTRIES, MAX_DEPTH) loses its depths.
"""
import argparse
import collections
import heapq
import json
import os
import re
import select
import sys
import unicodedata

MAX_ENTRIES = 200_000
MAX_DEPTH = 12
BATCH = 500 # names between two looks at stdin
ROWS = 8
STAT = 50 # how many of the best are asked when they changed, for the order of equals
SKIP = {"node_modules", "__pycache__", "target", "build", "venv", "vendor"}
WIDE = re.compile("[\uff01-\uff9f]+")
WORD_END = re.compile(r"[\W_]")


def fold(s):
    """As launcher/services/unified.js: lowercase, accents off, đ to d, full-width letters as the usual ones."""
    if s.isascii():
        return s.lower()
    s = unicodedata.normalize("NFD", WIDE.sub(lambda m: unicodedata.normalize("NFKC", m[0]), s))
    s = "".join(c for c in s if not "\u0300" <= c <= "\u036f").replace("đ", "d").replace("Đ", "d")
    return unicodedata.normalize("NFC", s).lower()


def printable(name):
    """False for a name that is not UTF-8: it can't be sent."""
    try:
        name.encode()
    except UnicodeEncodeError:
        return False
    return True


def skipped(name):
    return name.startswith(".") or name in SKIP


def roots(folders):
    """The folders to read: real paths ("~" is the home folder), each once, without one that another one covers."""
    found = []
    for folder in folders:
        path = os.path.realpath(os.path.expanduser(folder))
        if os.path.isdir(path) and printable(path) and path not in found:
            found.append(path)

    def covered(path):
        for other in found:
            if path != other and path.startswith(other.rstrip("/") + "/"):
                if not any(skipped(part) for part in path[len(other.rstrip("/")) + 1:].split("/")):
                    return True
        return False
    return [path for path in found if not covered(path)]


class Names:
    """The names read so far. An entry is (folded name, name, index of its folder or -1, is it a folder, depth)."""

    def __init__(self, folders, max_entries):
        self.max_entries = max_entries
        self.entries = []
        self.tops = {} # index of a folder given as an argument -> its path
        self.queue = collections.deque()
        for path in folders:
            self.tops[len(self.entries)] = path
            name = os.path.basename(path) or path
            self.queue.append((len(self.entries), path, os.stat(path).st_dev))
            self.entries.append((fold(name), name, -1, True, 0))

    def path(self, index):
        parts = []
        while index not in self.tops:
            parts.append(self.entries[index][1])
            index = self.entries[index][2]
        return os.path.join(self.tops[index], *reversed(parts))

    def read(self):
        """Reads the folders; a generator that stops for a moment after each BATCH names."""
        count = 0
        while self.queue:
            at, path, device = self.queue.popleft()
            depth = self.entries[at][4] + 1
            try:
                listing = os.scandir(path)
            except OSError:
                continue
            with listing:
                while True:
                    try:
                        entry = next(listing, None)
                    except OSError:
                        break
                    if entry is None:
                        break
                    if len(self.entries) >= self.max_entries:
                        self.queue.clear()
                        return
                    name = entry.name
                    if name.startswith(".") or not printable(name):
                        continue
                    try:
                        folder = entry.is_dir(follow_symlinks=False)
                        if folder and name in SKIP:
                            continue
                        if folder and depth < MAX_DEPTH and entry.stat(follow_symlinks=False).st_dev == device:
                            self.queue.append((len(self.entries), entry.path, device))
                    except OSError:
                        continue
                    self.entries.append((fold(name), name, at, folder, depth))
                    count += 1
                    if count % BATCH == 0:
                        yield


def rank(name, query, words):
    """How well a folded name matches, best 0; None: not at all."""
    for word in words:
        if word not in name:
            return None
    if name == query:
        return 0
    if name.rpartition(".")[0] == query:
        return 1
    if name.startswith(query):
        return 2
    starts = WORD_END.split(name)
    if all(any(part.startswith(word) for part in starts) or name.startswith(word) for word in words):
        return 3
    return 4


def search(names, text):
    query = " ".join(fold(text).split())
    words = query.split()
    if not words:
        return []

    def matches():
        for index, entry in enumerate(names.entries):
            r = rank(entry[0], query, words)
            if r is not None:
                yield r, entry[4], index
    best = []
    for r, depth, index in heapq.nsmallest(STAT, matches()):
        path = names.path(index)
        try:
            changed = os.stat(path, follow_symlinks=False).st_mtime
        except OSError: # gone since it was read
            continue
        best.append((r, depth, -changed, names.entries[index][1], path, names.entries[index][3]))
    best.sort()
    return [{"path": path, "name": name, "dir": os.path.dirname(path), "folder": folder}
            for _, _, _, name, path, folder in best[:ROWS]]


class Questions:
    """The lines on stdin, read without waiting for a whole one."""

    def __init__(self):
        self.rest = b""

    def latest(self, wait):
        """The last question that has come, None when there is none (with wait: waits for one). EOFError: stdin ended."""
        found = None
        while select.select([0], [], [], None if wait and found is None else 0)[0]:
            data = os.read(0, 65536)
            if not data:
                raise EOFError
            *lines, self.rest = (self.rest + data).split(b"\n")
            for line in lines:
                try:
                    question = json.loads(line)
                    if isinstance(question["id"], int) and isinstance(question["q"], str):
                        found = question["id"], question["q"][:200]
                except (ValueError, KeyError, TypeError):
                    pass
        return found


def answer(question, rows, done):
    print(json.dumps({"id": question[0], "done": done, "rows": rows}), flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--max-entries", type=int, default=MAX_ENTRIES)
    parser.add_argument("folders", nargs="*")
    args = parser.parse_args()
    names, questions = Names(roots(args.folders), args.max_entries), Questions()
    question, looked = None, 0 # looked: the names before this one hold nothing for the question. -1: it had its answer
    for _ in names.read():
        new = questions.latest(False)
        if new:
            question, looked = new, 0
        if question and looked >= 0:
            query = fold(question[1]).split()
            if query and any(all(word in e[0] for word in query) for e in names.entries[looked:]):
                answer(question, search(names, question[1]), False)
                looked = -1
            else:
                looked = len(names.entries)
    while True:
        question = questions.latest(question is None) or question
        answer(question, search(names, question[1]), True)
        question = None


if __name__ == "__main__":
    try:
        main()
    except (EOFError, BrokenPipeError):
        # nobody is there any more; without this Python would complain about the closed stdout at its end
        os.dup2(os.open(os.devnull, os.O_WRONLY), 1)
