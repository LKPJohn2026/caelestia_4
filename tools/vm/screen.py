#!/usr/bin/env python3
"""caelestia4: the keyboard and the screen of a VM, from outside it (tools/vm/smoke.sh), through QEMU's QMP socket.

  screen.py SOCK type TEXT             TEXT as key presses on a US keyboard
  screen.py SOCK key COMBO...          each COMBO pressed once: ret, ctrl-alt-f2, tab
  screen.py SOCK shot OUT.ppm [SECS]   the screen as it is, once it has stopped changing (waited for at most SECS)
  screen.py SOCK await OUT.ppm OLD.ppm REGION PERCENT SECS   the same, after at least PERCENT of REGION differs from OLD
                                       (or SECS have passed: "changed" tells which)
  screen.py png IN.ppm OUT.png
  screen.py picture OUT.png            a dark picture larger than any screen here, for a wallpaper (coloured waves)
  screen.py changed A.ppm B.ppm [REGION]   how much of the screen differs, in percent
  screen.py detail A.ppm [REGION]          how much of it has something drawn on it (not one flat colour), in percent
  screen.py white A.ppm [REGION]           how much of it is plain white: on the dark theme, a box that nothing coloured
REGION: left,top,right,bottom as fractions of the screen (0,0,1,1), so that no resolution is written down here.

The guest can't tell these key presses from a person's, and what the screen shows is what its graphics card was given:
neither goes through a program in the guest that a bug there could make lie. Only the standard library is used.
"""
import json
import math
import os
import socket
import struct
import sys
import time
import zlib

BLOCK = 16  # pixels: the screen is compared in squares of this size
SHIFTED = dict(zip('~!@#$%^&*()_+{}|:"<>?', "`1234567890-=[]\\;',./"))
NAMES = {" ": "spc", "\n": "ret", "\t": "tab", "`": "grave_accent", "-": "minus", "=": "equal", "[": "bracket_left",
         "]": "bracket_right", "\\": "backslash", ";": "semicolon", "'": "apostrophe", ",": "comma", ".": "dot", "/": "slash"}


def keys_for(char):
    """The keys of one character on a US keyboard"""
    shift = char in SHIFTED or char.isupper()
    base = SHIFTED.get(char, char.lower())
    name = NAMES.get(base, base)
    if len(name) == 1 and not ("a" <= name <= "z" or "0" <= name <= "9"):
        raise SystemExit(f"screen.py: no key for {char!r}")
    return ["shift", name] if shift else [name]


class Qmp:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(20)
        self.sock.connect(path)
        self.file = self.sock.makefile("rw", encoding="utf-8")
        json.loads(self.file.readline())  # the greeting
        self.run("qmp_capabilities")

    def run(self, command, **arguments):
        self.file.write(json.dumps({"execute": command, "arguments": arguments}) + "\n")
        self.file.flush()
        while True:
            line = self.file.readline()
            if not line:
                raise SystemExit("screen.py: QEMU closed the connection")
            answer = json.loads(line)
            if "error" in answer:
                raise SystemExit(f"screen.py: {command}: {answer['error'].get('desc')}")
            if "return" in answer:  # (anything else is an event)
                return answer["return"]

    def press(self, keys):
        self.run("send-key", **{"keys": [{"type": "qcode", "data": k} for k in keys], "hold-time": 40})
        time.sleep(0.09)  # (longer than the key is held: the next one never overlaps it)


def read_ppm(path):
    data = open(path, "rb").read()
    fields, at = [], 0
    while len(fields) < 4:
        end = at
        while data[end] not in b" \n\t\r":
            end += 1
        if data[at:at + 1] == b"#":
            at = data.index(b"\n", at) + 1
            continue
        fields.append(data[at:end])
        at = end + 1
    if fields[0] != b"P6" or fields[3] != b"255":
        raise SystemExit(f"screen.py: {path}: not a picture from QEMU")
    return int(fields[1]), int(fields[2]), memoryview(data)[at:]


def blocks(width, height, region):
    left, top, right, bottom = (float(v) for v in region.split(","))
    for y in range(int(height * top), max(int(height * bottom) - BLOCK + 1, 0), BLOCK):
        for x in range(int(width * left), max(int(width * right) - BLOCK + 1, 0), BLOCK):
            yield x, y


def changed(a, b, region="0,0,1,1"):
    width, height, one = read_ppm(a)
    width2, height2, two = read_ppm(b)
    if (width, height) != (width2, height2):
        return 100.0
    total = different = 0
    for x, y in blocks(width, height, region):
        total += 1
        for row in range(y, y + BLOCK):
            at = (row * width + x) * 3
            if one[at:at + BLOCK * 3] != two[at:at + BLOCK * 3]:
                different += 1
                break
    return 100 * different / max(total, 1)


def detail(path, region="0,0,1,1"):
    """Squares whose brightness varies by more than a gradient's or the noise's few steps"""
    width, height, pixels = read_ppm(path)
    total = drawn = 0
    for x, y in blocks(width, height, region):
        total += 1
        low, high = 255, 0
        for row in range(y, y + BLOCK, 2):
            at = (row * width + x) * 3
            green = pixels[at + 1:at + BLOCK * 3:3].tolist()
            low, high = min(low, *green), max(high, *green)
        drawn += high - low > 40
    return 100 * drawn / max(total, 1)


def white(path, region="0,0,1,1"):
    width, height, pixels = read_ppm(path)
    total = found = 0
    for x, y in blocks(width, height, region):
        total += 1
        plain = sum(bytes(pixels[(row * width + x) * 3:(row * width + x + BLOCK) * 3]).count(b"\xff") for row in range(y, y + BLOCK, 4))
        found += plain > BLOCK // 4 * BLOCK * 3 * 0.6
    return 100 * found / max(total, 1)


def png(source, target):
    write_png(target, *read_ppm(source))


def picture(target):
    width, height = 3840, 2160
    wave = [int(80 + 50 * math.sin(i / 170) + 20 * math.sin(i / 37)) for i in range(width + height)]
    rows = (b"".join(bytes((wave[x + y] // 3, wave[x + y], wave[x + height - y])) * 8 for x in range(0, width, 8)) for y in range(0, height, 8))
    write_png(target, width, height, memoryview(b"".join(row * 8 for row in rows)))


def write_png(target, width, height, pixels):
    row = width * 3
    raw = b"".join(b"\0" + bytes(pixels[y * row:(y + 1) * row]) for y in range(height))

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    with open(target, "wb") as out:
        out.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                  + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def shot(qmp, out, seconds):
    """The screen once two pictures 0.4 s apart are nearly the same (a clock or a cursor may go on changing)"""
    end = time.monotonic() + seconds
    qmp.run("screendump", filename=out)
    while time.monotonic() < end:
        time.sleep(0.4)
        qmp.run("screendump", filename=out + ".next")
        still = changed(out, out + ".next") < 0.15
        os.replace(out + ".next", out)
        if still:
            return


def main(args):
    if args[0] == "png":
        png(args[1], args[2])
    elif args[0] == "picture":
        picture(args[1])
    elif args[0] in ("changed", "detail", "white"):
        print(f"{ {'changed': changed, 'detail': detail, 'white': white}[args[0]](*args[1:]):.2f}")
    else:
        qmp, action, rest = Qmp(args[0]), args[1], args[2:]
        if action == "type":
            for char in rest[0]:
                qmp.press(keys_for(char))
        elif action == "key":
            for combo in rest:
                qmp.press(combo.split("-"))
        elif action == "shot":
            shot(qmp, rest[0], float(rest[1]) if len(rest) > 1 else 0)
        elif action == "await":
            out, old, region, percent, seconds = rest
            end = time.monotonic() + float(seconds)
            qmp.run("screendump", filename=out)
            while changed(old, out, region) < float(percent) and time.monotonic() < end:
                time.sleep(0.3)
                qmp.run("screendump", filename=out)
            shot(qmp, out, 4)
        else:
            raise SystemExit(f"screen.py: no action {action!r}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    main(sys.argv[1:])
