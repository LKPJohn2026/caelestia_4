#!/usr/bin/env python3
"""caelestia4: offline test of tools/vm/memreport.py, the host analysis of a VM memory-test run.

  python3 -I tools/tests/vm-memreport/run.py

Writes synthetic runs (the CSV files the guest sampler and scenario produce) into a temporary directory, with
the same pseudo-noise every time (fixed seed), and checks the verdict and the exit code of each; checks the
statistics on bare number series; and runs the guest sampler over a fake /proc and cgroup tree, which is the only
place where the CSV columns the sampler writes meet the ones the analysis reads. Starts no VM, touches nothing
outside that directory.
"""
import importlib.util
import json
import math
import random
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
REPORT = REPO / "tools/vm/memreport.py"
SAMPLER = REPO / "tools/vm/guest/memtest/sampler.py"
SHELL_UNIT = "caelestia4-shell.service"
QS_KB, CG_KB, COMP_KB = 150 * 1024, 180 * 1024, 90 * 1024      # idle levels of the synthetic session
NOISE_KB = 150
STEP_KB = 60 * 1024         # a step that always costs this much (the IRREGULAR check)
FAKE_UID = 1000             # of the fake cgroup tree
FAKE_STARTTIME = 500
failures = []


def load(path):
    # -I keeps the script's directory off sys.path, so the two files are loaded by path; no __pycache__ left behind
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(path.stem, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def check(ok, what):
    print(f"  {'ok:  ' if ok else 'FAIL:'} {what}")
    if not ok:
        failures.append(what)


def synth(root, name, cycles=20, grow=lambda c: 0, spike_at=None, pid_change=False, swap=0, fd_per_cycle=0,
          fail_steps=False, garbage=False, idle_grow=0, oom=False, meta=None, drop=(), same_cycle=False):
    """One run directory. grow(c) = kB the shell holds on to after measured cycle c of the 'drawers' block;
    idle_grow = kB more per mark of the 'idle' block; meta = keys of meta.json to override; drop = names and units
    left out of proc.csv and cg.csv; same_cycle = every mark of the idle blocks carries cycle 0."""
    rng = random.Random(4)
    run = root / name
    run.mkdir()
    events, marks = [], []          # marks: (t0, t1, extra kB, fds, spike kB) in time order
    t = 1_700_000_000.0

    def cycle(block, c, steps, settle, extra, fds, spike=0):
        nonlocal t
        for step, dur in steps:
            events.append((t, block, c, step, "begin", ""))
            marks.append((t, t + dur, extra, fds, spike if step == "open" else 0))
            t += dur
            events.append((t, block, c, step, "end", 1 if fail_steps and block == "drawers" else 0))
        if same_cycle and not steps:
            c = 0
        events.append((t, block, c, "settle", "begin", ""))
        marks.append((t, t + settle, extra, fds, 0))
        t += settle
        events.append((t, block, c, "settle", "idle", 0))

    def block(name_, first, last, steps, settle, level):
        events.append((t, name_, "", "block", "begin", ""))
        for c in range(first, last):
            extra, fds = level(max(c, 0))
            cycle(name_, c, steps, settle, extra, fds, 200 * 1024 if (name_, c) == spike_at else 0)
        events.append((t, name_, "", "block", "end", 0))

    steps = [("open", 3), ("close", 2)]
    events.append((t, "drawers", "", "dashNext", "skipped", ""))        # the preflight: no cycle yet
    block("idle", 0, 8, [], 15, lambda c: (idle_grow * c, 40))
    events.append((t, "drawers", -1, "warm", "skipped", ""))
    block("drawers", -2, cycles, steps, 12, lambda c: (grow(c), 40 + fd_per_cycle * c))
    events.append((t, "drawers", 0, "osd", "skipped", ""))
    kept = (grow(cycles - 1), 40 + fd_per_cycle * (cycles - 1))
    block("final-idle", 0, 6, [], 15, lambda c: kept)

    def at(now):
        for t0, t1, extra, fds, spike in marks:
            if t0 <= now < t1:
                return extra, fds, spike
        return marks[-1][2], marks[-1][3], 0

    noise = lambda: rng.uniform(-NOISE_KB, NOISE_KB)
    proc = ["t,name,pid,starttime,rss,pss,pss_anon,pss_file,pss_shmem,swap_pss,threads,fds"]
    cg = ["t,unit,current,peak,anon,file,shmem,kernel,swap,oom_kill,pids"]
    sysc = ["t,mem_available,anon_pages,shmem,slab,swap_free,psi_some_avg10,psi_full_avg10"]
    start, end, peak = marks[0][0] - 20, t + 5, 0
    for i in range(int(end - start)):
        now = start + i
        extra, fds, spike = at(now)
        anon = int((CG_KB + extra + spike + noise()) * 1024)
        peak = max(peak, anon + 60 * 2 ** 20)
        if SHELL_UNIT not in drop:
            cg.append(f"{now:.3f},{SHELL_UNIT},{anon + 60 * 2 ** 20},{peak},{anon - 2 ** 20},{50 * 2 ** 20},"
                      f"{2 ** 20},{8 * 2 ** 20},0,{int(oom and now > marks[len(marks) // 2][0])},12")
        cg.append(f"{now:.3f},app-graphical.slice,{30 * 2 ** 20},{40 * 2 ** 20},{20 * 2 ** 20},{2 ** 20},0,0,0,0,3")
        if i % 5:
            continue
        pid = 4321 if pid_change and now > marks[len(marks) // 2][0] else 1234
        qs = QS_KB + extra + noise()
        if "qs" not in drop:
            proc.append(f"{now:.3f},qs,{pid},{pid * 7},{qs + 90000:.0f},{qs + 40000:.0f},{qs:.0f},35000,5000,{swap},"
                        f"61,{fds}")
        proc.append(f"{now:.3f},hyprland,900,5000,{COMP_KB + 60000},{COMP_KB + 20000},{COMP_KB + noise():.0f},"
                    f"15000,5000,0,9,55")
        proc.append(f"{now:.3f},pipewire,950,5100,9000,6000,{3000 + noise() / 10:.0f},2500,500,0,3,")      # no fds
        sysc.append(f"{now:.3f},6000000,900000,120000,150000,0,0.00,0.00")
    if garbage:
        proc[7] = proc[7].replace(",61,", ",many,")
    (run / "proc.csv").write_text("\n".join(proc) + "\n")
    (run / "cg.csv").write_text("\n".join(cg) + "\n")
    (run / "sys.csv").write_text("\n".join(sysc) + "\n")
    (run / "events.csv").write_text("t,block,cycle,step,phase,rc\n"
                                    + "".join(f"{e[0]:.3f},{','.join(str(x) for x in e[1:])}\n" for e in events))
    (run / "host-qemu.csv").write_text("t,rss,pss\n" + "".join(f"{start + i:.0f},{3000000 + i},{2900000 + i}\n"
                                                              for i in range(0, int(end - start), 10)))
    (run / "meta.json").write_text(json.dumps({"gpu": "soft", "shell_pid_start": 1234, "shell_pid_end": 1234,
                                               "shell_restarts_start": 0, "shell_restarts_end": 0, **(meta or {})}))
    return run


def fake_stat(pid, comm, threads=3, starttime=FAKE_STARTTIME):
    rest = ["0"] * 50                                   # fields 3.. of /proc/PID/stat
    rest[0], rest[20 - 3], rest[22 - 3] = "S", str(threads), str(starttime)
    return f"{pid} ({comm}) {' '.join(rest)}\n"


def fake_tree(root):
    """A /proc and a cgroup tree as the sampler reads them: the shell, the compositor, a text watcher with a forked
    child that sorts before it, a process whose comm holds spaces and brackets, a PID directory that is already
    empty, and a shell unit without memory.peak."""
    proc, cgs = root / "proc", root / "cgroup/user.slice" / f"user-{FAKE_UID}.slice" / f"user@{FAKE_UID}.service"
    people = [(100, "qs", "qs -c ii", 100), (200, "Hyprland", "Hyprland", 90), (300, "wl-paste", "wl-paste", 300),
              (250, "wl-paste", "wl-paste", 900), (400, "a b) (c", "odd", 50)]
    for pid, comm, cmdline, starttime in people:
        d = proc / str(pid)
        (d / "fd").mkdir(parents=True)
        for n in range(4):
            (d / "fd" / str(n)).write_text("")
        (d / "stat").write_text(fake_stat(pid, comm, starttime=starttime))
        (d / "cmdline").write_text(cmdline.replace(" ", "\0") + "\0")
        (d / "smaps_rollup").write_text("00400000-7ffd000 ---p 00000000 00:00 0 [rollup]\nRss: 900 kB\nPss: 800 kB\n"
                                        "Pss_Dirty: 5 kB\nPss_Anon: 700 kB\nPss_File: 90 kB\nPss_Shmem: 10 kB\n"
                                        "SwapPss: 0 kB\n")
    (proc / "999").mkdir()                              # gone between the listing and the read
    (proc / "meminfo").write_text("MemAvailable: 6000000 kB\nAnonPages: 900000 kB\nShmem: 120000 kB\n"
                                  "Slab: 150000 kB\nSwapFree: 0 kB\n")
    (proc / "pressure").mkdir()
    (proc / "pressure/memory").write_text("some avg10=0.50 avg60=0.00 avg300=0.00 total=1\n"
                                          "full avg10=0.25 avg60=0.00 avg300=0.00 total=1\n")
    units = {"session.slice/caelestia4-shell.service": [100, 400],
             "app.slice/app-graphical.slice/caelestia4-cliphist@text.service": [250, 300],
             "session.slice/wayland-wm@hyprland.desktop.service": [200]}
    for unit, pids in units.items():
        d = cgs / unit
        d.mkdir(parents=True)
        (d / "cgroup.procs").write_text("".join(f"{p}\n" for p in pids))
        (d / "memory.current").write_text("1048576\n")
        (d / "memory.stat").write_text("anon 524288\nfile 262144\nshmem 4096\nkernel 8192\nsock 0\n")
        (d / "memory.events").write_text("low 0\nhigh 0\nmax 0\noom 0\noom_kill 0\n")
        (d / "memory.swap.current").write_text("0\n")
        (d / "pids.current").write_text("2\n")
        if "shell" not in unit:
            (d / "memory.peak").write_text("2097152\n")
    return proc, root / "cgroup"


def report(run, *extra):
    p = subprocess.run([sys.executable, "-I", str(REPORT), str(run), *extra], capture_output=True, text=True)
    try:
        rep = json.loads((run / "report.json").read_text())
    except (OSError, ValueError):
        rep = None
    return p, rep


def verdicts(rep, block="drawers", kind="mem"):
    return {s["name"]: s["verdict"] for s in rep["blocks"][block]["series"] if s["kind"] == kind}


root = Path(tempfile.mkdtemp(prefix="vm-memreport-"))
try:
    print("== flat")
    p, rep = report(synth(root, "flat"))
    check(p.returncode == 0 and rep and rep["verdict"] == "ok", f"flat run: ok, exit 0 (got {p.returncode})")
    check(rep and set(verdicts(rep).values()) == {"ok"} and all(b["verdict"] == "ok" for b in rep["blocks"].values()),
          "every judged series and every block is ok")
    check(rep and rep["blocks"]["drawers"]["cycles"] == 20, "warm-up cycles are not counted")
    check(rep and rep["skipped"] == {"drawers/dashNext": 0, "drawers/warm": 0, "drawers/osd": 1},
          f"skipped steps are listed, also from the preflight and a warm-up cycle (got {rep and rep['skipped']})")
    md = (root / "flat/report.md").read_text()
    check(all(w in md for w in ("| Series | Start |", "## Top spikes", "## Caveats", "llvmpipe", "NVIDIA",
                                "sealed layer", '"gpu": "soft"')), "report.md has the tables, the caveats and the meta")
    check("memreport: ok" in p.stdout and "drawers" in p.stdout, "the summary names each block and the overall verdict")
    p2, _ = report(root / "flat", "--json")
    check(p2.returncode == 0 and json.loads(p2.stdout)["verdict"] == "ok", "--json prints the report as JSON")

    print("== plateau (a cache filling, then flat)")
    p, rep = report(synth(root, "plateau", grow=lambda c: 12 * 1024 * (1 - math.exp(-c / 2))))
    v = verdicts(rep)["qs pss_anon+swap_pss"] if rep else None
    check(p.returncode == 0 and v == "plateau", f"plateau, exit 0 (got {v}, {p.returncode})")
    check(rep and rep["blocks"]["drawers"]["verdict"] == "plateau", "the block says plateau")
    check(rep and "LEAK" not in verdicts(rep).values(), "no series of the plateau run is a LEAK")

    print("== linear leak, 200 kB per cycle")
    p, rep = report(synth(root, "leak", cycles=30, grow=lambda c: 200 * c))
    v = verdicts(rep) if rep else {}
    check(p.returncode == 1 and v.get("qs pss_anon+swap_pss") == "LEAK" and v.get("shell cgroup anon+shmem") == "LEAK",
          f"LEAK on the shell process and its cgroup, exit 1 (got {v.get('qs pss_anon+swap_pss')}, {p.returncode})")
    check(v.get("hyprland pss_anon") == "ok" and v.get("pipewire pss_anon") == "ok", "the other processes stay ok")
    s = next((s for s in rep["blocks"]["drawers"]["series"] if s["name"] == "qs pss_anon+swap_pss"), {}) if rep else {}
    check(170 < s.get("slope_cycle", 0) < 230 and s.get("p", 1) < 0.01, "Theil-Sen finds about 200 kB/cycle, p < 0.01")
    check(rep and rep["blocks"]["idle"]["verdict"] == "ok" and "LEAK" in rep["verdict"], "only the leaking block")

    print("== one spike")
    p, rep = report(synth(root, "spike", spike_at=("drawers", 7)))
    top = rep["spikes"][0] if rep and rep["spikes"] else {}
    check(p.returncode == 1 and "SPIKE" in top.get("flags", []) and (top.get("cycle"), top.get("step")) == (7, "open"),
          f"SPIKE in cycle 7, step open, exit 1 (got {top.get('flags')}, {p.returncode})")
    check("IRREGULAR" in top.get("flags", []) and sum(1 for s in rep["spikes"] if s["flags"]) == 1,
          "the same step is IRREGULAR, no other step is flagged")
    check(rep and set(verdicts(rep).values()) == {"ok"}, "a spike is not a leak: the idle points stay ok")

    print("== slow trend, 50 kB per cycle")
    p, rep = report(synth(root, "warn", cycles=60, grow=lambda c: 50 * c))
    v = verdicts(rep).get("qs pss_anon+swap_pss") if rep else None
    check(p.returncode == 0 and v == "WARN" and rep["blocks"]["drawers"]["verdict"] == "WARN",
          f"WARN below the leak slope, exit 0 (got {v}, {p.returncode})")

    print("== too few idle points")
    p, rep = report(synth(root, "few", cycles=5, grow=lambda c: 3000 * c))
    b = rep["blocks"]["drawers"] if rep else {}
    check(b and set(verdicts(rep).values()) == {"n/a"} and b["verdict"].startswith("n/a") and "5" in b["verdict"],
          f"5 cycles: every series and the block are n/a, not ok (got {b.get('verdict')})")
    check(p.returncode == 0 and rep and rep["verdict"] == "ok (not judged: drawers)" and "not judged" in p.stdout,
          f"the overall verdict names the block that was not judged (got {rep and rep['verdict']}, {p.returncode})")

    print("== idle drift, retained memory")
    p, rep = report(synth(root, "drift", idle_grow=500))
    check(p.returncode == 1 and rep and [d["series"] for d in rep["idle_drift"]][:1] == ["qs pss_anon+swap_pss"]
          and "idle drift" in rep["blocks"]["idle"]["findings"] and "idle drift" in rep["verdict"],
          f"idle drift on the idle block, exit 1 (got {rep and rep['verdict']}, {p.returncode})")
    p, rep = report(synth(root, "drift-same-cycle", idle_grow=500, same_cycle=True))
    v = verdicts(rep, "idle").get("qs pss_anon+swap_pss") if rep else None
    check(v == "WARN", f"marks that all carry cycle 0 are still judged, by their order (got {v})")
    p, rep = report(synth(root, "retained", grow=lambda c: 3 * 1024 * c))
    check(p.returncode == 1 and rep and "retained" in rep["blocks"]["final-idle"]["findings"]
          and any(r["series"] == "shell cgroup anon+shmem" for r in rep["retained"]),
          f"retained in final-idle, exit 1 (got {rep and rep['blocks']['final-idle']['findings']}, {p.returncode})")

    print("== invalid runs")
    p, rep = report(synth(root, "pid", pid_change=True))
    check(p.returncode == 3 and rep and rep["verdict"] == "INVALID"
          and any(w.startswith("qs: PID or start time changed") for w in rep["invalid"])
          and not any(w.startswith("meta:") for w in rep["invalid"]),
          f"shell PID change in proc.csv: INVALID, exit 3 (got {p.returncode}, {rep and rep['invalid']})")
    p, rep = report(synth(root, "pid-meta", meta={"shell_pid_end": 4321}))
    check(p.returncode == 3 and rep and rep["invalid"] == ["meta: shell MainPID changed (1234 -> 4321)"],
          f"shell MainPID change in the meta: INVALID, exit 3 (got {p.returncode}, {rep and rep['invalid']})")
    p, rep = report(synth(root, "restarts", meta={"shell_restarts_end": 1}))
    check(p.returncode == 3 and rep and rep["invalid"] == ["meta: shell NRestarts rose (0 -> 1)"],
          f"NRestarts rose: INVALID, exit 3 (got {p.returncode}, {rep and rep['invalid']})")
    p, rep = report(synth(root, "oom", oom=True))
    check(p.returncode == 3 and rep and rep["invalid"] == [f"{SHELL_UNIT}: oom_kill rose (0 -> 1)"],
          f"oom_kill rose: INVALID, exit 3 (got {p.returncode}, {rep and rep['invalid']})")
    p, rep = report(synth(root, "no-qs", spike_at=("drawers", 7), drop=("qs",)))
    check(p.returncode == 3 and rep and "proc.csv: no rows for qs" in rep["invalid"],
          f"no qs rows: INVALID, exit 3 (got {p.returncode}, {rep and rep['invalid']})")
    check(rep and rep["spikes"] and "SPIKE" in rep["spikes"][0]["flags"], "the spikes need the cgroup only")
    p, rep = report(synth(root, "no-cg", drop=(SHELL_UNIT,)))
    check(p.returncode == 3 and rep and f"cg.csv: no rows for {SHELL_UNIT}" in rep["invalid"],
          f"no shell cgroup rows: INVALID, exit 3 (got {p.returncode}, {rep and rep['invalid']})")
    p, rep = report(synth(root, "swap", swap=2048))
    check(p.returncode == 3 and rep and rep["verdict"] == "INVALID" and any("swap" in w for w in rep["invalid"]),
          f"swap in use: INVALID, exit 3 (got {p.returncode})")
    p, rep = report(synth(root, "garbage", garbage=True))
    check(p.returncode == 3 and rep and any("not a number" in w for w in rep["invalid"]),
          f"a non-numeric CSV field: INVALID, exit 3 (got {p.returncode})")
    p, rep = report(synth(root, "failed", fail_steps=True))
    check(p.returncode == 1 and rep and rep["blocks"]["drawers"]["verdict"] == "INVALID"
          and rep["blocks"]["idle"]["verdict"] == "ok", f"failed steps: that block only is INVALID (got {p.returncode})")

    print("== skipped and unfinished blocks")
    run = synth(root, "skipped")
    with open(run / "events.csv", "a") as f:
        f.write("1700009000.000,windows,,kitty,skipped,\n")
    p, rep = report(run)
    check(p.returncode == 1 and rep and rep["skipped_blocks"] == ["windows"] and rep["verdict"] == "skipped: windows"
          and "windows            skipped (missing: kitty)" in p.stdout,
          f"a block the preflight skipped: named, exit 1 (got {rep and rep['verdict']}, {p.returncode})")
    run = synth(root, "cut")
    lines = (run / "events.csv").read_text().splitlines(keepends=True)
    cut = next(i for i, line in enumerate(lines) if ",drawers,14,open,begin," in line)
    (run / "events.csv").write_text("".join(lines[:cut + 1]))
    p, rep = report(run)
    check(p.returncode == 3 and rep and rep["invalid"] == ["block drawers: begun, never ended"],
          f"events that stop inside a block: INVALID, exit 3 (got {p.returncode}, {rep and rep['invalid']})")
    p, rep = report(synth(root, "early", meta={"complete": False, "blocks": ["idle", "drawers", "theme", "final-idle"]}))
    check(p.returncode == 3 and rep and rep["invalid"] == ["the scenario ended early", "block theme: asked for, never ran"],
          f"a run the meta calls incomplete, a block that never ran: INVALID (got {p.returncode}, {rep and rep['invalid']})")
    p, rep = report(synth(root, "whole", meta={"complete": True, "blocks": ["idle", "drawers", "final-idle"]}))
    check(p.returncode == 0 and rep and not rep["invalid"], f"complete, every block ran: ok (got {p.returncode})")
    run = synth(root, "escape")
    with open(run / "events.csv", "a") as f:
        f.write("1700009000.000,ev\x1b]0;title\x07il,,x,skipped,\n")
    p, rep = report(run)
    check(p.returncode == 3 and rep and any("not a plain name" in w for w in rep["invalid"])
          and "\x1b" not in p.stdout and "\x1b" not in (run / "report.md").read_text(),
          f"a name with control characters: INVALID, and not printed as it is (got {p.returncode})")

    print("== fd leak")
    p, rep = report(synth(root, "fds", fd_per_cycle=2))
    v = verdicts(rep, kind="count") if rep else {}
    check(p.returncode == 1 and v.get("qs fds") == "count leak" and v.get("qs threads") == "ok",
          f"count leak on the fds only, exit 1 (got {v.get('qs fds')}, {p.returncode})")
    check(rep and set(verdicts(rep).values()) == {"ok"}, "memory stays ok")

    print("== statistics")
    mr = load(REPORT)
    rng = random.Random(7)
    wobble = lambda: rng.uniform(-NOISE_KB, NOISE_KB)
    pts = lambda ys: [(c, 17.0 * c, y) for c, y in enumerate(ys)]
    for rate in (300, 500):
        s = mr.trend(pts([2048 * min(c, 10) + rate * max(c - 10, 0) + wobble() for c in range(20)]))
        v = mr.memory_verdict(s, mr.LEAK_SLOPE_QS_KB)
        check(v == "LEAK" and s["noise_floor"] == mr.NOISE_FLOOR_KB,
              f"a fast fill, then a steady {rate} kB/cycle: LEAK, the bend is not noise (got {v}, "
              f"floor {s['noise_floor']:.0f} kB)")
    s = mr.trend(pts([1000 * c for c in range(6)]))
    v = mr.memory_verdict(s, mr.LEAK_SLOPE_QS_KB)
    check(s["growth"] == 5000 and v == "LEAK",
          f"6 points, 1000 kB/cycle: growth 5000 kB, LEAK (got {s['growth']}, {v})")
    s = mr.trend(pts([400 * c for c in range(8)]))
    v = mr.memory_verdict(s, mr.LEAK_SLOPE_QS_KB)
    check(s["growth"] == 2800 and v == "WARN",
          f"8 points, 400 kB/cycle: growth 2800 kB, not ok (got {s['growth']}, {v})")
    s = mr.trend([(0, 30.0 * i, 200 * i + wobble() / 10) for i in range(20)])
    v = mr.memory_verdict(s, mr.LEAK_SLOPE_QS_KB)
    cv = mr.count_verdict(mr.trend([(0, 30.0 * i, 2 * i) for i in range(20)]))
    check(v == "WARN" and cv == "count leak" and 190 < s["slope_cycle"] < 210,
          f"20 points with the same cycle number: judged by their order (got {v}, {cv})")
    # IRREGULAR: a step that costs 60 MiB every cycle, 3 MiB more in one of them
    cost = lambda c: STEP_KB + (3 * 1024 if c == 5 else 0)
    samples, blocks, idle = [], {"b": {"steps": []}}, []
    for c in range(10):
        t0 = 100.0 * c
        samples += [(t0 + i, CG_KB + rng.uniform(-20, 20) + (cost(c) if 20 <= i < 25 else 0)) for i in range(100)]
        idle.append(t0 + 15)
        blocks["b"]["steps"].append((c, "open", t0 + 20, t0 + 25, 0))
    got = mr.spikes_of(blocks, idle, mr.Series(samples))
    check(len(got) == 10 and got[0]["cycle"] == 5 and not any(r["flags"] for r in got),
          f"a constant 60 MiB step with one +3 MiB cycle is not IRREGULAR (got {[r['flags'] for r in got[:2]]})")
    blocks["b"]["steps"][5] = (5, "open", 520.0, 525.0, 0)
    samples = [(t, v + (40 * 1024 if 520 <= t < 525 else 0)) for t, v in samples]
    got = mr.spikes_of(blocks, idle, mr.Series(samples))
    check(got[0]["cycle"] == 5 and got[0]["flags"] == ["IRREGULAR"] and not any(r["flags"] for r in got[1:]),
          "the same step 43 MiB above its usual cost in one cycle is IRREGULAR")

    print("== sampler")
    sm = load(SAMPLER)
    check({"proc.csv": sm.PROC_HEADER, "cg.csv": sm.CG_HEADER, "sys.csv": sm.SYS_HEADER}
          == {k: mr.HEADERS[k] for k in ("proc.csv", "cg.csv", "sys.csv")}, "sampler and report agree on the headers")
    fproc, fcg = fake_tree(root / "fake")
    odd = sm.scan_procs(str(fproc)).get(400)
    check(odd is not None and (odd.comm, odd.starttime, odd.threads) == ("a b) (c", 50, "3"),
          "a comm with spaces and brackets is parsed whole")
    out = root / "sampled"
    p = subprocess.run([sys.executable, "-I", str(SAMPLER), "--out", str(out), "--proc-root", str(fproc),
                        "--cgroup-root", str(fcg), "--uid", str(FAKE_UID), "--duration", "1", "--proc-interval", "0.4",
                        "--cg-interval", "0.2"], capture_output=True, text=True, timeout=60)
    bad = []
    rows = {n: mr.read_csv(out / n, bad) for n in ("proc.csv", "cg.csv", "sys.csv")} if p.returncode == 0 else {}
    check(p.returncode == 0 and not bad and all(rows.values()),
          f"the report reads all three sampler files without a bad field (got {p.returncode}, {bad[:2]}, "
          f"{p.stderr[-200:]})")
    names = {(r["name"], r["pid"]) for r in rows.get("proc.csv", [])}
    check(names == {("qs", 100), ("hyprland", 200), ("wl-paste-text", 300)},
          f"the shell, the compositor and the watcher by its unit instance, not its forked child (got {sorted(names)})")
    first = rows["proc.csv"][0] if rows.get("proc.csv") else {}
    check((first.get("pss_anon"), first.get("swap_pss"), first.get("threads"), first.get("fds")) == (700, 0, 3, 4),
          "smaps_rollup, threads and fds land in their columns")
    cgr = {r["unit"]: r for r in rows.get("cg.csv", [])}
    check(set(cgr) == {SHELL_UNIT, "caelestia4-cliphist@text.service", "wayland-wm@hyprland.desktop.service"}
          and cgr[SHELL_UNIT]["peak"] is None and cgr[SHELL_UNIT]["anon"] == 524288
          and cgr["caelestia4-cliphist@text.service"]["peak"] == 2097152,
          "the three units are found; a unit without memory.peak has an empty field")
    sysr = rows["sys.csv"][0] if rows.get("sys.csv") else {}
    check((sysr.get("mem_available"), sysr.get("psi_some_avg10"), sysr.get("psi_full_avg10")) == (6000000, 0.5, 0.25),
          "meminfo and PSI land in their columns")

    print("== usage")
    p, _ = report(root / "nowhere")
    check(p.returncode == 2, f"a missing run directory: exit 2 (got {p.returncode})")
    p = subprocess.run([sys.executable, "-I", str(REPORT)], capture_output=True, text=True)
    check(p.returncode == 2, f"no argument: exit 2 (got {p.returncode})")
finally:
    shutil.rmtree(root, ignore_errors=True)

if failures:
    print(f"vm-memreport tests: {len(failures)} FAILED")
    sys.exit(1)
print("vm-memreport tests: OK")
