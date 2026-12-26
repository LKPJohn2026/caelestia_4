#!/usr/bin/env python3
"""caelestia4: host analysis of one memory-test run of the VM sandbox (tools/vm/vm.sh memtest).

  memreport.py RUN_DIR [--json]

Reads RUN_DIR/{proc.csv,cg.csv,sys.csv,events.csv,meta.json} (host-qemu.csv and shell.log if present), writes
RUN_DIR/report.md and RUN_DIR/report.json and prints a short summary (--json: the JSON instead).
Exit code: 0 nothing found, 1 findings, 3 the run is INVALID, 2 usage or unreadable input.

Every series is judged at the idle points only (the median of its samples in the last seconds of each cycle's
settle), so what a step allocates and frees again does not count; what one step costs at its worst is the spike
report, from the 1 s cgroup samples. Standard library only; must run under python3 -I.
"""
import bisect
import csv
import json
import math
import re
import sys
from pathlib import Path
from statistics import median

# All thresholds below are STARTING VALUES, not calibrated: adjust them once a few real runs on the same sealed
# layer show how noisy a healthy shell is.
MIB = 1024                      # kB
IDLE_WINDOW_S = 10              # idle point = median of the samples this long before the settle's idle event
MIN_POINTS = 6                  # fewer idle points than this: no verdict
END_POINTS = 3                  # start / end level = median of this many first / last idle points
P_TREND = 0.05                  # Mann-Kendall p below this: a trend
P_LEAK = 0.01                   # ... below this: strong enough for LEAK, count leak and idle drift
NOISE_FLOOR_KB = 2 * MIB        # noise floor = max(this, NOISE_MAD_FACTOR x MAD of the point-to-point noise)
NOISE_MAD_FACTOR = 3
PLATEAU_RATIO = 0.25            # second-half slope below this share of the first-half slope: a cache filling
LEAK_SLOPE_QS_KB = 64           # second-half slope per cycle, the shell process and its cgroup
LEAK_SLOPE_OTHER_KB = 32        # ... every other process
LEAK_MIN_GROWTH_KB = 4 * MIB
LEAK_MIN_FRACTION = 0.02        # ... and this share of the block's start level
COUNT_LEAK_PER_CYCLE = 1        # fds / threads / pids
SPIKE_MIN_KB = 150 * MIB        # SPIKE: step maximum minus the idle point before it > max(this, SPIKE_FRACTION)
SPIKE_FRACTION = 0.5
SPIKE_PAD_S = 1                 # a step shorter than the 1 s cadence still gets a sample
IRREGULAR_MAD_FACTOR = 5        # IRREGULAR: excess above the median for that step label by more than this x MAD
IRREGULAR_MIN_KB = 32 * MIB     # ... and by more than this
IRREGULAR_MIN_SAMPLES = 4
TOP_SPIKES = 10
IDLE_DRIFT_KB_MIN = 100
RETAINED_MIN_KB = 30 * MIB
RETAINED_FRACTION = 0.10
MAX_FAILED_STEPS = 0.20         # more of a block's steps failed than this: the block is INVALID

SHELL_PROC, COMPOSITOR_PROC = "qs", "hyprland"      # names the sampler writes
SHELL_UNIT, APP_SLICE = "caelestia4-shell.service", "app-graphical.slice"
IDLE_BLOCK, FINAL_BLOCK = "idle", "final-idle"
NO_LEAK_GATE = {"wallpaper-fit"}                    # upscayl on software Vulkan: spike report only
PHASES = {"begin", "end", "idle", "skipped"}
LOG_ERRORS = re.compile(r"WARN|ERROR|TypeError|ReferenceError")
HEADERS = {
    "proc.csv": "t,name,pid,starttime,rss,pss,pss_anon,pss_file,pss_shmem,swap_pss,threads,fds",
    "cg.csv": "t,unit,current,peak,anon,file,shmem,kernel,swap,oom_kill,pids",
    "sys.csv": "t,mem_available,anon_pages,shmem,slab,swap_free,psi_some_avg10,psi_full_avg10",
    "events.csv": "t,block,cycle,step,phase,rc",
    "host-qemu.csv": "t,rss,pss",
}
TEXT = {"name", "unit", "block", "step", "phase"}
# What a name in a CSV may be made of. The files come from the guest and the names are printed on the host's
# terminal and into report.md: no control characters, no markup.
PLAIN = re.compile(r"[A-Za-z0-9 ._:@/+\\-]{0,64}")
FINDINGS = ("LEAK", "count leak", "SPIKE", "IRREGULAR", "idle drift", "retained")
CAVEATS = (
    "Absolute sizes are higher than on real hardware: llvmpipe keeps every texture in ordinary memory.",
    "NVIDIA-driver memory behaviour is not reproduced.",
    "Runs are comparable only on the same sealed layer (the manifest hash in the meta).",
    "A LEAK should be confirmed by hand with --blocks X --cycles 40.",
    "All thresholds are uncalibrated starting values.",
)


class Unreadable(Exception):
    pass


# ---- statistics

def mad(v):
    m = median(v)
    return median(abs(x - m) for x in v)


def theil_sen(xs, ys):
    """Median of the slopes between every pair of points: a few outliers do not move it."""
    s = [(ys[j] - ys[i]) / (xs[j] - xs[i]) for i in range(len(xs)) for j in range(i + 1, len(xs)) if xs[j] != xs[i]]
    return median(s) if s else 0.0


def mann_kendall_p(ys):
    """Two-sided p of the Mann-Kendall trend test: normal approximation, tie and continuity correction."""
    n = len(ys)
    s = sum((ys[j] > ys[i]) - (ys[j] < ys[i]) for i in range(n) for j in range(i + 1, n))
    ties = {}
    for y in ys:
        ties[y] = ties.get(y, 0) + 1
    var = (n * (n - 1) * (2 * n + 5) - sum(t * (t - 1) * (2 * t + 5) for t in ties.values())) / 18
    if var <= 0 or s == 0:
        return 1.0
    return math.erfc(abs(s - (1 if s > 0 else -1)) / math.sqrt(var) / math.sqrt(2))


def r_squared(xs, ys):
    mx, my = sum(xs) / len(xs), sum(ys) / len(ys)
    sxx, syy = sum((x - mx) ** 2 for x in xs), sum((y - my) ** 2 for y in ys)
    sxy = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    return (sxy * sxy) / (sxx * syy) if sxx and syy else 0.0


def ends(ys):
    """(start level, end level): medians of the first and last few points, so one noisy point is not the growth"""
    k = max(1, min(END_POINTS, len(ys) // 2))
    return median(ys[:k]), median(ys[-k:])


def noise(ys):
    """MAD of the noise of one point, from the differences between neighbours around their median. A bend in the
    curve (a cache filling, then a slow leak) shifts a few differences but not their spread; the residuals of one
    straight line through the block would count the bend as noise and hide what comes after it."""
    d = [b - a for a, b in zip(ys, ys[1:])]
    return mad(d) / math.sqrt(2)


def trend(points):
    """points: [(cycle, t, value)] at the idle points of one block, in order."""
    xs, ts, ys = [p[0] for p in points], [p[1] / 60 for p in points], [p[2] for p in points]
    if len(set(xs)) < len(xs):      # marks without a cycle number of their own: there is one idle point per cycle
        xs = list(range(len(ys)))
    out = {"n": len(ys)}
    if len(ys) < MIN_POINTS:
        if ys:
            out["start"], out["end"] = ends(ys)
            out["growth"] = out["end"] - out["start"]
        return out
    slope, h = theil_sen(xs, ys), len(ys) // 2
    half2 = theil_sen(xs[h:], ys[h:])
    start, end = ends(ys)
    s2, e2 = ends(ys[h:])
    # Growth is the larger of two robust estimates. End minus start (medians of a few points) leaves out the cycles
    # inside those medians, which at few cycles is a large share of a steady rise; the fitted slope times the span
    # has no such gap but is near zero for a curve that rose early and then stayed flat.
    out.update(start=start, end=end, growth=max(end - start, slope * (xs[-1] - xs[0])), slope_cycle=slope,
               slope_min=theil_sen(ts, ys), p=mann_kendall_p(ys), r2=r_squared(xs, ys),
               slope_half1=theil_sen(xs[:h], ys[:h]), slope_half2=half2,
               growth_half2=max(e2 - s2, half2 * (xs[-1] - xs[h])),
               noise_floor=max(NOISE_FLOOR_KB, NOISE_MAD_FACTOR * noise(ys)))
    return out


def memory_verdict(s, leak_slope):
    if s["n"] < MIN_POINTS:
        return "n/a"
    if not (s["p"] < P_TREND and s["slope_cycle"] > 0) or s["growth"] < s["noise_floor"]:
        return "ok"
    # A second half that still rises at the leak slope is not a filled cache, however steep the first half was.
    if (s["slope_half2"] < PLATEAU_RATIO * s["slope_half1"] and s["growth_half2"] < s["noise_floor"]
            and s["slope_half2"] < leak_slope):
        return "plateau"
    if (s["p"] < P_LEAK and s["slope_half2"] >= leak_slope and s["growth"] >= LEAK_MIN_GROWTH_KB
            and s["growth"] >= LEAK_MIN_FRACTION * s["start"]):
        return "LEAK"
    return "WARN"


def count_verdict(s):
    if s["n"] < MIN_POINTS:
        return "n/a"
    return "count leak" if s["slope_cycle"] >= COUNT_LEAK_PER_CYCLE and s["p"] < P_LEAK else "ok"


# ---- input

def read_csv(path, bad, optional=False):
    """Rows as dicts, numbers as float, an empty field as None. A field that is not a finite number goes to
    `bad` (the run is INVALID: nothing computed from a damaged file can be trusted)."""
    cols = HEADERS[path.name].split(",")
    try:
        with open(path, newline="") as f:
            lines = list(csv.reader(f))
    except FileNotFoundError:
        if optional:
            return []
        raise Unreadable(f"{path}: missing")
    except (OSError, UnicodeDecodeError, csv.Error) as e:
        raise Unreadable(f"{path}: {e}")
    if not lines or lines[0] != cols:
        raise Unreadable(f"{path.name}: header is not '{HEADERS[path.name]}'")
    rows = []
    for no, line in enumerate(lines[1:], 2):
        if not line:
            continue
        row, err = {}, None if len(line) == len(cols) else f"{len(line)} fields"
        for c, v in zip(cols, line):
            if c in TEXT:
                row[c] = v
                if not PLAIN.fullmatch(v):
                    err = f"{c}={v[:40]!r} is not a plain name"
                continue
            try:
                row[c] = float(v) if v.strip() else None
                if row[c] is not None and not math.isfinite(row[c]):
                    raise ValueError
            except ValueError:
                err = f"{c}={v!r} is not a number"
        if not err and row["t"] is None:
            err = "no time"
        if not err and path.name == "events.csv" and row["phase"] not in PHASES:
            err = f"phase {row['phase']!r}"
        if err:
            bad.append(f"{path.name} line {no}: {err}")
        else:
            rows.append(row)
    rows.sort(key=lambda r: r["t"])
    return rows


class Series:
    """(t, value) samples in time order."""

    def __init__(self, pairs):
        pairs = sorted(p for p in pairs if p[1] is not None)
        self.t, self.v = [p[0] for p in pairs], [p[1] for p in pairs]

    def window(self, t0, t1):
        return self.v[bisect.bisect_left(self.t, t0):bisect.bisect_right(self.t, t1)]

    def idle(self, t):
        w = self.window(t - IDLE_WINDOW_S, t)
        return median(w) if w else None


def total(row, *keys):
    vals = [row[k] for k in keys]
    return None if vals[0] is None else sum(v or 0 for v in vals)


def group(rows, key):
    out = {}
    for r in rows:
        out.setdefault(r[key], []).append(r)
    return out


def parse_events(rows):
    """{block: {t0, t1, idle: [(cycle, t)], steps: [(cycle, step, t0, t1, rc)]}}, measured cycles only (warm-up
    cycles are negative), plus the time of every idle point of the run, the skipped steps: {"block/step":
    measured cycles it was skipped in}, 0 for a step marked by the preflight or in a warm-up cycle only, and the
    blocks that began and never ended (the scenario died in them)."""
    blocks, opened, all_idle, skipped, unended = {}, {}, [], {}, []
    for r in rows:
        cycle = None if r["cycle"] is None else int(r["cycle"])
        if r["step"] == "block" and r["phase"] in ("begin", "end"):
            if r["phase"] == "begin":
                unended.append(r["block"])
            elif r["block"] in unended:
                unended.remove(r["block"])
        if r["phase"] == "skipped":     # before the cycle filter: the preflight marks a step before any cycle exists
            key = f"{r['block']}/{r['step']}"
            skipped[key] = skipped.get(key, 0) + (cycle is not None and cycle >= 0)
            continue
        b = blocks.setdefault(r["block"], {"t0": r["t"], "t1": r["t"], "idle": [], "steps": []})
        b["t1"] = max(b["t1"], r["t"])
        if r["step"] == "settle":
            if r["phase"] == "idle":
                all_idle.append(r["t"])
                if cycle is not None and cycle >= 0:
                    b["idle"].append((cycle, r["t"]))
            continue
        if r["step"] == "block" or cycle is None or cycle < 0:
            continue
        key = (r["block"], cycle, r["step"])
        if r["phase"] == "begin":
            opened.setdefault(key, []).append(r["t"])
        elif r["phase"] == "end" and opened.get(key):
            b["steps"].append((cycle, r["step"], opened[key].pop(), r["t"], r["rc"] or 0))
    for (block, cycle, step), starts in opened.items():     # begun, never ended: the scenario died in it
        blocks[block]["steps"] += [(cycle, step, t, None, -1) for t in starts]
    return blocks, sorted(all_idle), skipped, unended


# ---- analysis

def judged_series(proc, cg):
    """[(label, Series, kind, leak slope or None)]; kind: mem (judged), count (judged) or shown."""
    out = []
    kb = lambda rows, *keys: Series((r["t"], None if total(r, *keys) is None else total(r, *keys) / 1024) for r in rows)
    shell_cg = cg.get(SHELL_UNIT, [])
    if SHELL_PROC in proc:
        rows = proc[SHELL_PROC]
        out.append((f"{SHELL_PROC} pss_anon+swap_pss", Series((r["t"], total(r, "pss_anon", "swap_pss")) for r in rows),
                    "mem", LEAK_SLOPE_QS_KB))
    if shell_cg:
        out.append(("shell cgroup anon+shmem", kb(shell_cg, "anon", "shmem"), "mem", LEAK_SLOPE_QS_KB))
    for name in sorted(proc, key=lambda n: (n != COMPOSITOR_PROC, n)):
        if name != SHELL_PROC:
            out.append((f"{name} pss_anon", Series((r["t"], r["pss_anon"]) for r in proc[name]), "mem",
                        LEAK_SLOPE_OTHER_KB))
    for col in ("fds", "threads"):
        if SHELL_PROC in proc:
            out.append((f"{SHELL_PROC} {col}", Series((r["t"], r[col]) for r in proc[SHELL_PROC]), "count", None))
    if shell_cg:
        out.append(("shell cgroup pids", Series((r["t"], r["pids"]) for r in shell_cg), "count", None))
    # Shown only: Rss and memory.current include shared libraries, page cache and lazily returned allocator pages.
    if SHELL_PROC in proc:
        out.append((f"{SHELL_PROC} rss", Series((r["t"], r["rss"]) for r in proc[SHELL_PROC]), "shown", None))
    if shell_cg:
        out.append(("shell cgroup memory.current", kb(shell_cg, "current"), "shown", None))
    return out


def run_invalid(proc, cg, sysrows, meta):
    why = []
    # Nothing recorded for a judged target is not a clean run: the sampler did not find it.
    why += [f"proc.csv: no rows for {n}" for n in (SHELL_PROC, COMPOSITOR_PROC) if n not in proc]
    if SHELL_UNIT not in cg:
        why.append(f"cg.csv: no rows for {SHELL_UNIT}")
    for name in (SHELL_PROC, COMPOSITOR_PROC):
        ids = {(r["pid"], r["starttime"]) for r in proc.get(name, [])}
        if len(ids) > 1:
            why.append(f"{name}: PID or start time changed during the run ({len(ids)} processes seen)")
    a, b = meta.get("shell_pid_start"), meta.get("shell_pid_end")
    if a is not None and b is not None and a != b:
        why.append(f"meta: shell MainPID changed ({a} -> {b})")
    a, b = meta.get("shell_restarts_start"), meta.get("shell_restarts_end")
    try:
        if a is not None and b is not None and float(b) > float(a):
            why.append(f"meta: shell NRestarts rose ({a} -> {b})")
    except (TypeError, ValueError):
        why.append("meta: shell_restarts_* is not a number")
    for unit, rows in cg.items():
        kills = [r["oom_kill"] for r in rows if r["oom_kill"] is not None]
        if kills and max(kills) > kills[0]:
            why.append(f"{unit}: oom_kill rose ({kills[0]:.0f} -> {max(kills):.0f})")
        if any(r["swap"] for r in rows):
            why.append(f"{unit}: swap in use")
    for name, rows in proc.items():
        if any(r["swap_pss"] for r in rows):
            why.append(f"{name}: swap in use (SwapPss > 0)")
    free = [r["swap_free"] for r in sysrows if r["swap_free"] is not None]
    if free and min(free) < free[0]:
        why.append("system: swap in use (SwapFree fell)")
    return why


def spikes_of(blocks, all_idle, series):
    """Every measured step's worst 1 s sample above the idle point before it, flagged SPIKE / IRREGULAR."""
    out = []
    for name, b in blocks.items():
        for cycle, step, t0, t1, _rc in b["steps"]:
            if t1 is None:
                continue
            i = bisect.bisect_right(all_idle, t0)
            base = series.idle(all_idle[i - 1]) if i else series.idle(t0)
            peak = series.window(t0, t1 + SPIKE_PAD_S)
            if base is None or not peak:
                continue
            excess = max(peak) - base
            flags = ["SPIKE"] if excess > max(SPIKE_MIN_KB, SPIKE_FRACTION * base) else []
            out.append({"block": name, "cycle": cycle, "step": step, "excess_kb": excess, "idle_kb": base,
                        "flags": flags})
    for same in group(out, "block").values():
        for rows in group(same, "step").values():
            ex = [r["excess_kb"] for r in rows]
            if len(ex) < IRREGULAR_MIN_SAMPLES:
                continue
            # The minimum is a distance from the usual cost, not a size: a step that always costs a lot is regular.
            limit = median(ex) + max(IRREGULAR_MAD_FACTOR * mad(ex), IRREGULAR_MIN_KB)
            for r in rows:
                if r["excess_kb"] > limit:
                    r["flags"].append("IRREGULAR")
    return sorted(out, key=lambda r: -r["excess_kb"])


def analyse(run):
    bad = []
    proc_rows, cg_rows, sys_rows, ev_rows = (read_csv(run / n, bad) for n in ("proc.csv", "cg.csv", "sys.csv",
                                                                                 "events.csv"))
    host = read_csv(run / "host-qemu.csv", bad, optional=True)
    try:
        meta = json.loads((run / "meta.json").read_text())
    except (OSError, ValueError) as e:
        raise Unreadable(f"meta.json: {e}")
    if not isinstance(meta, dict):
        raise Unreadable("meta.json: not an object")
    rep = {"run": str(run), "invalid": [], "blocks": {}, "spikes": [], "idle_drift": [], "retained": [],
           "skipped": {}, "skipped_blocks": [], "extras": {}, "meta": meta}
    if bad:
        rep["invalid"] = bad[:10] + ([f"... and {len(bad) - 10} more"] if len(bad) > 10 else [])
        return rep
    proc, cg = group(proc_rows, "name"), group(cg_rows, "unit")
    blocks, all_idle, rep["skipped"], unended = parse_events(ev_rows)
    # A block the preflight skipped (a missing IPC target, a missing program) has skipped rows and nothing else.
    rep["skipped_blocks"] = sorted({k.split("/")[0] for k in rep["skipped"]} - set(blocks))
    rep["invalid"] = run_invalid(proc, cg, sys_rows, meta)
    if not blocks:
        rep["invalid"].append("events.csv: no blocks")
    # A run that was cut short is not a shorter run: what it did not reach was not tested.
    if meta.get("complete") is False:
        rep["invalid"].append("the scenario ended early")
    rep["invalid"] += [f"block {b}: begun, never ended" for b in unended]
    asked = meta.get("blocks")
    rep["invalid"] += [f"block {b}: asked for, never ran" for b in (asked if isinstance(asked, list) else [])
                       if b not in blocks and b not in rep["skipped_blocks"]]
    series = judged_series(proc, cg)
    shell_cg = cg.get(SHELL_UNIT, [])
    spikes = spikes_of(blocks, all_idle, Series((r["t"], None if total(r, "anon", "shmem") is None
                                                 else total(r, "anon", "shmem") / 1024) for r in shell_cg))
    shell_labels = {s[0] for s in series[:(SHELL_PROC in proc) + bool(shell_cg)]}
    levels = {}
    for name, b in blocks.items():
        failed = sum(1 for s in b["steps"] if s[4] != 0)
        out = {"cycles": len(b["idle"]), "steps": len(b["steps"]), "failed_steps": failed, "invalid": [],
               "findings": [], "series": []}
        if b["steps"] and failed / len(b["steps"]) > MAX_FAILED_STEPS:
            out["invalid"].append(f"{failed} of {len(b['steps'])} steps failed")
            if name == IDLE_BLOCK:
                rep["invalid"].append(f"block {name}: {out['invalid'][0]}")
        for label, ser, kind, leak_slope in series:
            pts = [(c, t, v) for c, t in sorted(b["idle"], key=lambda x: x[1]) if (v := ser.idle(t)) is not None]
            if not pts:
                continue
            s = trend(pts)
            s.update(name=label, kind=kind)
            if kind == "shown" or (name in NO_LEAK_GATE and kind == "mem"):
                s["verdict"] = "shown"
            elif kind == "count":
                s["verdict"] = count_verdict(s)
            else:
                s["verdict"] = memory_verdict(s, leak_slope)
                levels.setdefault(label, {})[name] = median(p[2] for p in pts)
                if name == IDLE_BLOCK and s["n"] >= MIN_POINTS and s["slope_min"] >= IDLE_DRIFT_KB_MIN \
                        and s["p"] < P_LEAK:
                    rep["idle_drift"].append({"series": label, "slope_min": s["slope_min"], "p": s["p"]})
                    out["findings"].append("idle drift")
            out["series"].append(s)
            if s["verdict"] in FINDINGS:
                out["findings"].append(s["verdict"])
        for sp in spikes:
            if sp["block"] == name:
                out["findings"] += sp["flags"]
        missing = sorted(shell_labels - {s["name"] for s in out["series"]})
        if b["idle"] and missing:
            out["invalid"].append(f"no sample at any idle point for {', '.join(missing)}")
        # Too few idle points to test anything is not a pass: the block says so instead of "ok".
        out["judged"] = name in NO_LEAK_GATE or any(s["kind"] in ("mem", "count") and s["verdict"] != "n/a"
                                                    for s in out["series"])
        rep["blocks"][name] = out
    for label, lv in levels.items():
        if IDLE_BLOCK in lv and FINAL_BLOCK in lv:
            diff = lv[FINAL_BLOCK] - lv[IDLE_BLOCK]
            if diff > max(RETAINED_MIN_KB, RETAINED_FRACTION * lv[IDLE_BLOCK]):
                rep["retained"].append({"series": label, "idle_kb": lv[IDLE_BLOCK], "final_kb": lv[FINAL_BLOCK],
                                        "retained_kb": diff})
                rep["blocks"][FINAL_BLOCK]["findings"].append("retained")
    for name, out in rep["blocks"].items():
        out["findings"] = [f for f in FINDINGS if f in out["findings"]]
        worst = [v for v in ("WARN", "plateau") if any(s["verdict"] == v for s in out["series"])]
        rest = worst[0] if worst else "ok" if out["judged"] else f"n/a (too few idle points: {out['cycles']})"
        out["verdict"] = "INVALID" if out["invalid"] else ", ".join(out["findings"]) or rest
    # A flagged step is always listed, however many there are; the rest fill the list up to the top ten.
    rep["spikes"] = [s for i, s in enumerate(spikes) if s["flags"] or i < TOP_SPIKES]
    ex = rep["extras"]
    ex["memory_peak_mib"] = {u: max(p) / 1024 / 1024 for u, rows in sorted(cg.items())
                             if (p := [r["peak"] for r in rows if r["peak"] is not None])}
    for col in ("psi_some_avg10", "psi_full_avg10"):
        ex[f"{col}_max"] = max((r[col] for r in sys_rows if r[col] is not None), default=None)
    app = [total(r, "anon", "shmem") / 1024 for r in cg.get(APP_SLICE, []) if r["anon"] is not None]
    if app:     # detached colour jobs live here, outside the shell's own cgroup
        ex["app_slice_anon_shmem_kb"] = {"median": median(app), "max": max(app)}
    rss = [(r["t"] / 60, r["rss"]) for r in host if r["rss"] is not None]
    if len(rss) > 1:
        step = max(1, len(rss) // 400)      # Theil-Sen is quadratic; a long run is thinned, not truncated
        ex["host_qemu_rss_slope_kb_min"] = theil_sen([p[0] for p in rss[::step]], [p[1] for p in rss[::step]])
    try:
        ex["shell_log_error_lines"] = sum(1 for line in (run / "shell.log").read_text(errors="replace").splitlines()
                                          if LOG_ERRORS.search(line))
    except OSError:
        pass
    return rep


def conclude(rep):
    """Overall verdict and exit code. A block that is INVALID on its own is not a clean pass either. Blocks with
    too few idle points for a verdict are named in the overall verdict; a run with no judged block at all found
    nothing because it tested nothing, which is not exit 0. Nor is a run with a skipped block: it was asked for."""
    found = [f for f in FINDINGS if any(f in b["findings"] and not b["invalid"] for b in rep["blocks"].values())]
    bad_blocks = [n for n, b in rep["blocks"].items() if b["invalid"]]
    unjudged = [n for n, b in rep["blocks"].items() if not b["judged"] and not b["invalid"]]
    note = f"not judged: {' '.join(unjudged)}" if unjudged else ""
    skipped = rep["skipped_blocks"]
    if rep["invalid"]:
        rep["verdict"], rep["exit_code"] = "INVALID", 3
    elif found or bad_blocks or skipped:
        rep["verdict"] = ", ".join(found + ([f"INVALID block: {' '.join(bad_blocks)}"] if bad_blocks else [])
                                   + ([f"skipped: {' '.join(skipped)}"] if skipped else []) + ([note] if note else []))
        rep["exit_code"] = 1
    elif len(unjudged) == len(rep["blocks"]):
        rep["verdict"], rep["exit_code"] = f"nothing judged ({note})", 1
    else:
        rep["verdict"], rep["exit_code"] = f"ok ({note})" if note else "ok", 0


# ---- output

def num(s, key, kind, digits=1):
    v = s.get(key)
    if v is None:
        return "-"
    if key == "p":
        return f"{v:.4f}"
    if kind == "count":
        return f"{v:.2f}" if key == "slope_cycle" else f"{v:.0f}"
    return f"{v:.0f} kB" if key == "slope_cycle" else f"{v / MIB:.{digits}f}"


def markdown(rep):
    out = ["# Memory test report", "", f"Run: `{rep['run']}`", "", f"**Overall: {rep['verdict']}**", ""]
    if rep["invalid"]:
        out += ["## INVALID", ""] + [f"- {w}" for w in rep["invalid"]] + [""]
    out += ["Memory in MiB (slopes in kB per cycle), counts as they are. Verdict `shown` = not judged, `n/a` = too "
            f"few idle points (fewer than {MIN_POINTS}). Growth is the larger of end minus start and the fitted slope "
            "times the cycles.", ""]
    for name, b in rep["blocks"].items():
        out += [f"## Block `{name}`: {b['verdict']}", "",
                f"{b['cycles']} idle points, {b['steps']} steps, {b['failed_steps']} failed."]
        out += [f"INVALID: {w}." for w in b["invalid"]]
        out += ["", "| Series | Start | End | Growth | Slope/cycle | p | Verdict |", "|---|---:|---:|---:|---:|---:|---|"]
        for s in b["series"]:
            k = s["kind"]
            out.append(f"| {s['name']} | {num(s, 'start', k)} | {num(s, 'end', k)} | {num(s, 'growth', k, 2)} | "
                       f"{num(s, 'slope_cycle', k)} | {num(s, 'p', k)} | {s['verdict']} |")
        out.append("")
    out += ["## Top spikes", "", "Shell cgroup anon+shmem, worst 1 s sample of a step above the idle point before it.",
            ""]
    if rep["spikes"]:
        out += ["| Block | Cycle | Step | Excess MiB | Idle MiB | Flags |", "|---|---:|---|---:|---:|---|"]
        out += [f"| {s['block']} | {s['cycle']} | {s['step']} | {s['excess_kb'] / MIB:.1f} | {s['idle_kb'] / MIB:.1f} | "
                f"{' '.join(s['flags'])} |" for s in rep["spikes"]]
    else:
        out.append("No steps measured.")
    out += ["", "## Idle drift and retained memory", ""]
    out += [f"- idle drift: {d['series']} rises {d['slope_min']:.0f} kB/min (p {d['p']:.4f})" for d in rep["idle_drift"]]
    out += [f"- retained: {r['series']} is {r['retained_kb'] / MIB:.1f} MiB above the idle block "
            f"({r['idle_kb'] / MIB:.1f} -> {r['final_kb'] / MIB:.1f} MiB)" for r in rep["retained"]]
    if not rep["idle_drift"] and not rep["retained"]:
        out.append("None.")
    out += ["", "## Also", ""]
    out += [f"- skipped step `{k}`: " + (f"in {n} measured cycles" if n else "before the measured cycles")
            for k, n in rep["skipped"].items()]
    for k, v in rep["extras"].items():
        if isinstance(v, dict):
            v = ", ".join(f"{a} {b:.1f}" for a, b in v.items())
        out.append(f"- {k}: {v if v is not None else '-'}")
    out += ["", "## Caveats", ""] + [f"- {c}" for c in CAVEATS]
    out += ["", "## Meta", "", "```json", json.dumps(rep["meta"], indent=2, sort_keys=True), "```", ""]
    return "\n".join(out)


def summary(rep):
    lines = [f"  {name:<18} {b['verdict']}" for name, b in rep["blocks"].items()]
    lines += [f"  {name:<18} skipped (missing: "
              + ", ".join(k.split("/", 1)[1] for k in rep["skipped"] if k.split("/")[0] == name) + ")"
              for name in rep["skipped_blocks"]]
    lines += [f"  INVALID: {w}" for w in rep["invalid"]]
    return "\n".join(lines + [f"memreport: {rep['verdict']}"])


def main(argv):
    args = [a for a in argv if a != "--json"]
    if len(args) != 1 or args[0].startswith("-"):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    run = Path(args[0])
    try:
        rep = analyse(run)
        conclude(rep)
        (run / "report.json").write_text(json.dumps(rep, indent=2) + "\n")
        (run / "report.md").write_text(markdown(rep))
    except (Unreadable, OSError) as e:
        print(f"memreport: {e}", file=sys.stderr)
        return 2
    print(json.dumps(rep, indent=2) if "--json" in argv else summary(rep) + f"\nreport: {run / 'report.md'}")
    return rep["exit_code"]


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
