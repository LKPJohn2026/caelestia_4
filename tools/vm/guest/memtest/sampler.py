#!/usr/bin/env python3
# caelestia4 VM memory test (tools/vm/vm.sh memtest), in the guest as the user: samples the memory of the shell, the
# compositor and their helpers into proc.csv, cg.csv and sys.csv until SIGTERM. Reads /proc and the cgroup tree
# directly and never starts a process, so the sampler itself adds no noise to the cgroups it measures.
# Standard library only; runs under `python3 -I`.
import argparse
import fnmatch
import os
import signal
import sys
import time

PROC_HEADER = "t,name,pid,starttime,rss,pss,pss_anon,pss_file,pss_shmem,swap_pss,threads,fds"
CG_HEADER = "t,unit,current,peak,anon,file,shmem,kernel,swap,oom_kill,pids"
SYS_HEADER = "t,mem_available,anon_pages,shmem,slab,swap_free,psi_some_avg10,psi_full_avg10"

SHELL_UNIT = "caelestia4-shell.service"
SHELL_COMMS = ("qs", ".qs-wrapped", "quickshell")
COMPOSITOR_COMM = "Hyprland"
# name column -> comm. The kernel cuts comm to 15 characters, so the portal is matched by its cut form and then told
# apart from xdg-desktop-portal and its other backends (same cut form) by the command line.
COMM_LEN = 15
PORTAL = "xdg-desktop-portal-hyprland"
HELPER_COMMS = {
    "pipewire": "pipewire",
    "wireplumber": "wireplumber",
    "hypridle": "hypridle",
    "mpvpaper": "mpvpaper",
}
SNI_CMDLINE = "sni-watcher"
WL_PASTE_COMM = "wl-paste"

CG_UNITS = (
    SHELL_UNIT,
    "caelestia4-sni-watcher.service",
    "session-graphical.slice",
    "app-graphical.slice",
    "background-graphical.slice",
)
CLIPHIST_GLOB = "caelestia4-cliphist@*.service"
CG_UNIT_GLOBS = ("wayland-wm@*.service", CLIPHIST_GLOB)
# The tree is walked again this often (units appear and go, e.g. cliphist@image); in between only the files are read.
CG_RESCAN_S = 5.0

SMAPS_KEYS = ("Rss", "Pss", "Pss_Anon", "Pss_File", "Pss_Shmem", "SwapPss")
MEMINFO_KEYS = ("MemAvailable", "AnonPages", "Shmem", "Slab", "SwapFree")
MEMSTAT_KEYS = ("anon", "file", "shmem", "kernel")
# stat fields counted from the one after the closing ')' of comm (field 3 = index 0)
STAT_THREADS = 20 - 3
STAT_STARTTIME = 22 - 3
# The pacing sleep is cut into slices so that a signal ends the run at once.
SLEEP_SLICE_S = 0.2

stop = False


def on_signal(_sig, _frame):
    global stop
    stop = True


def read(path):
    # A process or unit can vanish between the listing and the read: every such error is "no value".
    try:
        with open(path, "rb") as f:
            return f.read().decode("utf-8", "replace")
    except OSError:
        return None


def keyed(text):
    """'Key: 12 kB' or 'key 12' lines -> {key: '12'}; only whole-number values are kept."""
    out = {}
    for line in (text or "").splitlines():
        parts = line.replace(":", " ", 1).split()
        if len(parts) >= 2 and parts[1].isdigit():
            out[parts[0]] = parts[1]
    return out


def number(text):
    s = (text or "").strip()
    return s if s.isdigit() else ""


class Proc:
    __slots__ = ("pid", "comm", "cmdline", "starttime", "threads")


def scan_procs(root):
    procs = {}
    try:
        names = os.listdir(root)
    except OSError:
        return procs
    me = os.getpid()
    for name in names:
        if not name.isdigit() or int(name) == me:
            continue
        stat = read(f"{root}/{name}/stat")
        if not stat:
            continue
        # comm may hold spaces and brackets: everything after the last ')' is the fixed part
        lpar, rpar = stat.find("("), stat.rfind(")")
        rest = stat[rpar + 1:].split()
        if lpar < 0 or rpar < 0 or len(rest) <= STAT_STARTTIME or not rest[STAT_STARTTIME].isdigit():
            continue
        p = Proc()
        p.pid = int(name)
        p.comm = stat[lpar + 1:rpar]
        p.starttime = int(rest[STAT_STARTTIME])
        p.threads = rest[STAT_THREADS] if rest[STAT_THREADS].isdigit() else ""
        p.cmdline = (read(f"{root}/{name}/cmdline") or "").replace("\0", " ").strip()
        procs[p.pid] = p
    return procs


def oldest(cands):
    # Several matches (a forked child with the same name): the one that started first is the main one.
    return min(cands, key=lambda p: (p.starttime, p.pid)) if cands else None


def members(procs, cg_dir, comms):
    """The processes of one cgroup whose comm is one of `comms`."""
    pids = {int(x) for x in (read(f"{cg_dir}/cgroup.procs") or "").split() if x.isdigit()}
    return [procs[pid] for pid in pids if pid in procs and procs[pid].comm in comms]


def resolve_targets(procs, units):
    """[(name, Proc)] for this sample; PIDs are looked up afresh every time. units: {unit name: cgroup directory}."""
    out = []
    qs = oldest(members(procs, units[SHELL_UNIT], SHELL_COMMS)) if SHELL_UNIT in units else None
    if qs:
        out.append(("qs", qs))
    by_comm = {}
    for p in procs.values():
        by_comm.setdefault(p.comm, []).append(p)
    comp = oldest(by_comm.get(COMPOSITOR_COMM, []))
    if comp:
        out.append(("hyprland", comp))
    sni = oldest([p for p in procs.values() if SNI_CMDLINE in p.cmdline])
    if sni:
        out.append(("sni-watcher", sni))
    # A watcher is named after its unit instance (text, image), not numbered: a number would move to the other
    # watcher while one restarts. `wl-paste --watch` forks for every clipboard change and the child keeps the comm
    # until it execs, so the oldest wl-paste of the unit's cgroup is the watcher.
    for unit in sorted(units):
        if fnmatch.fnmatchcase(unit, CLIPHIST_GLOB):
            p = oldest(members(procs, units[unit], (WL_PASTE_COMM,)))
            if p:
                out.append((f"{WL_PASTE_COMM}-{unit[unit.index('@') + 1:-len('.service')]}", p))
    portal = oldest([p for p in by_comm.get(PORTAL[:COMM_LEN], []) if not p.cmdline or PORTAL in p.cmdline])
    if portal:
        out.append(("portal-hyprland", portal))
    for name, comm in HELPER_COMMS.items():
        p = oldest(by_comm.get(comm[:COMM_LEN], []))
        if p:
            out.append((name, p))
    return out


def proc_rows(t, root, units):
    rows = []
    for name, p in resolve_targets(scan_procs(root), units):
        base = f"{root}/{p.pid}"
        smaps = read(f"{base}/smaps_rollup")
        if smaps is None:
            continue  # gone, or not ours to read
        mem = keyed(smaps)
        try:
            fds = str(len(os.listdir(f"{base}/fd")))
        except OSError:
            fds = ""
        rows.append([t, name, str(p.pid), str(p.starttime)] + [mem.get(k, "") for k in SMAPS_KEYS] + [p.threads, fds])
    return rows


def wanted_unit(name):
    return name in CG_UNITS or any(fnmatch.fnmatchcase(name, g) for g in CG_UNIT_GLOBS)


def scan_cgroups(top):
    """{unit name: directory} under the user manager's tree."""
    found = {}
    for path, dirs, _files in os.walk(top, onerror=lambda _e: None):
        dirs.sort()
        for d in list(dirs):
            if wanted_unit(d):
                found.setdefault(d, os.path.join(path, d))
                if d.endswith(".service"):
                    dirs.remove(d)  # nothing wanted lives inside a service
    return found


def cg_rows(t, units):
    rows = []
    for unit in sorted(units):
        d = units[unit]
        stat = keyed(read(f"{d}/memory.stat"))
        events = keyed(read(f"{d}/memory.events"))
        vals = (
            [number(read(f"{d}/memory.current")), number(read(f"{d}/memory.peak"))]
            + [stat.get(k, "") for k in MEMSTAT_KEYS]
            + [number(read(f"{d}/memory.swap.current")), events.get("oom_kill", ""), number(read(f"{d}/pids.current"))]
        )
        if any(vals):  # all empty = the unit is gone; the next rescan drops it
            rows.append([t, unit] + vals)
    return rows


def sys_row(t, root):
    mem = keyed(read(f"{root}/meminfo"))
    psi = {}
    for line in (read(f"{root}/pressure/memory") or "").splitlines():
        parts = line.split()
        for kv in parts[1:]:
            k, _, v = kv.partition("=")
            if k == "avg10":
                try:
                    psi[parts[0]] = repr(float(v))
                except ValueError:
                    pass
    return [t] + [mem.get(k, "") for k in MEMINFO_KEYS] + [psi.get("some", ""), psi.get("full", "")]


def open_csv(path, header):
    f = open(path, "a", encoding="utf-8", newline="")
    if f.tell() == 0:
        f.write(header + "\n")
        f.flush()
    return f


def emit(f, rows):
    if rows:
        f.write("".join(",".join(r) + "\n" for r in rows))
        f.flush()


def main():
    ap = argparse.ArgumentParser(description="caelestia4 VM memory sampler")
    ap.add_argument("--out", required=True, help="directory for proc.csv, cg.csv, sys.csv")
    ap.add_argument("--proc-interval", type=float, default=5.0)
    ap.add_argument("--cg-interval", type=float, default=1.0)
    ap.add_argument("--proc-root", default="/proc", help="test fixtures only")
    ap.add_argument("--cgroup-root", default="/sys/fs/cgroup", help="test fixtures only")
    ap.add_argument("--uid", type=int, default=os.getuid())
    ap.add_argument("--duration", type=float, default=0.0, help="seconds; 0 = until SIGTERM")
    a = ap.parse_args()
    if a.proc_interval <= 0 or a.cg_interval <= 0:
        ap.error("intervals must be > 0")

    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)

    proc_root = a.proc_root.rstrip("/") or "/"
    cg_top = os.path.join(a.cgroup_root, "user.slice", f"user-{a.uid}.slice", f"user@{a.uid}.service")
    os.makedirs(a.out, exist_ok=True)
    f_proc = open_csv(os.path.join(a.out, "proc.csv"), PROC_HEADER)
    f_cg = open_csv(os.path.join(a.out, "cg.csv"), CG_HEADER)
    f_sys = open_csv(os.path.join(a.out, "sys.csv"), SYS_HEADER)

    start = time.monotonic()
    end = start + a.duration if a.duration > 0 else None
    next_cg = next_proc = start
    units, scanned = {}, None
    try:
        while not stop:
            now = time.monotonic()
            if end is not None and now >= end:
                break
            if scanned is None or not units or now - scanned >= CG_RESCAN_S:
                units, scanned = scan_cgroups(cg_top), now
            if now >= next_cg:
                emit(f_cg, cg_rows(f"{time.time():.3f}", units))
                # a late tick is dropped, not made up for: the rows carry their own time
                next_cg += a.cg_interval * (int((now - next_cg) / a.cg_interval) + 1)
            if now >= next_proc:
                t = f"{time.time():.3f}"
                emit(f_proc, proc_rows(t, proc_root, units))
                emit(f_sys, [sys_row(t, proc_root)])
                next_proc += a.proc_interval * (int((now - next_proc) / a.proc_interval) + 1)
            wake = min(next_cg, next_proc) if end is None else min(next_cg, next_proc, end)
            while not stop:
                left = wake - time.monotonic()
                if left <= 0:
                    break
                time.sleep(min(left, SLEEP_SLICE_S))
    finally:
        for f in (f_proc, f_cg, f_sys):
            try:
                f.close()
            except OSError:
                pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
