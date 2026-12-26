# caelestia_4 in a virtual machine

`tools/vm/vm.sh` runs caelestia_4 in a QEMU/KVM virtual machine: a clean Arch Linux where the repo's own
`./install.sh` runs unattended, the same as on a real machine. Three uses:

- **Try it before installing it.** Nothing on your system changes, and `destroy` removes all of it.
- **Check that it installs and works on a machine that isn't yours.** The [smoke test](#smoke-test) installs a tree on a
  clean machine the way a person does, logs in, opens the shell's parts and locks the screen.
- **Test it.** The memory test uses the shell for a while in a VM and reports memory that keeps growing, and spikes.

It needs no root. The VM's files are outside the repo: the Arch Linux cloud image in `~/.cache/caelestia4/vm`
(about 550 MB) and each VM in `~/.local/state/caelestia4/vm` (about 10 GB once installed).

## What the host needs

Linux on x86_64 with hardware virtualisation on (`/dev/kvm`), and QEMU with a window and the virtio GPU. On Arch:

```bash
sudo pacman -S --needed qemu-desktop mtools openssh socat
```

`tools/vm/vm.sh doctor` says what is missing, if anything. About 45 GB free and 12 GB of RAM for the install (8 GB
to run it afterwards).

## Try it

```bash
git clone --recursive https://github.com/LKPJohn2026/caelestia_4.git
cd caelestia_4
tools/vm/vm.sh try
```

The first time, this downloads the Arch Linux cloud image, checks its signature (arch-boxes' key is in
`tools/vm/arch-boxes.asc`), installs caelestia_4 from GitHub's `main` inside the VM and opens the session in a window.
The install takes 10 minutes on a fast machine with 16 cores, and up to an hour on a slow one; `try` prints its steps.
Later, `tools/vm/vm.sh run` opens the installed VM in seconds.

In the window:

- **Ctrl+Alt+G** gives the keyboard to the VM, so that Super shortcuts reach it (Super+I: Nexus, the settings). The
  same keys release it.
- The password is `arch` (lock screen, sudo).
- The graphics are drawn by the CPU: it works on every host, but animations are slower than on a real machine, and
  blur and shadows cost more. `run --gpu virgl` uses the host's GPU through Mesa instead (Intel, AMD; with NVIDIA's
  own driver on the host it usually doesn't work). It is never chosen for you: the guest's drawing commands are then
  read by QEMU on the host, which makes the VM less of a wall around what runs in it.
- There is no Wi-Fi, Bluetooth or battery in a VM, and the network is the cloud image's `systemd-networkd`, so the
  bar and Nexus show no networks.

| Command | |
|---|---|
| `vm.sh try [--dev]` | image, install, then the window. `--dev`: this working tree as it is now, not GitHub's `main` |
| `vm.sh install [--dev] [--branch B] [--repo-url U]` | the same without the window. `-v` prints the installer's whole output, `--resume` goes on after a failure or an interruption (an install still running in the VM is followed, one that ended well isn't run again) |
| `vm.sh run [--headless] [--gpu soft\|virgl] [--res WxH] [--cpus N] [--mem G] [--net off]` | the installed VM |
| `vm.sh sync` | a `--dev` VM that is running: this working tree's configs again (`tools/install-main.sh`), the shell restarted |
| `vm.sh smoke [--from DIR] [--quick] [--keep]` | the [smoke test](#smoke-test), in a VM of its own |
| `vm.sh ssh [command]`, `status`, `logs [install\|console\|shell]`, `stop` | |
| `vm.sh reset` | back to freshly installed, in a second. `--pristine`: back to before the install |
| `vm.sh destroy` | removes the VM, also a half-made one. `--cache`: and the downloaded image, once no other VM uses it |
| `vm.sh --name N <command>` | another VM beside the default one |

How it is built: the downloaded image is never written to. The install goes into a layer over it, which is then
sealed; what you do in the VM goes into another layer over that one, which `reset` throws away.

### What the VM can reach

The guest has the network of an ordinary program of your account (QEMU's user-mode network): the internet, your local
network, and the services listening on the host's loopback. It downloads and builds AUR packages, as the installer
does on a real machine. `run --net off` cuts all of that and keeps the host's ssh into it. The host reaches the guest
by ssh on a `127.0.0.1` port, with a key made for that VM and nothing of your own ssh setup (no config file, no
agent, nothing forwarded); the guest's password login over ssh is off. Folders of the host are never shared with it:
`--dev` copies a snapshot of the working tree in. That snapshot is the history of the commit you are on and every
file that is tracked or untracked and not ignored, as it is now: a notes or `.env` file that git doesn't ignore goes
in too. Other branches, stashes and the repo's remotes don't.

## Smoke test

```bash
tools/vm/vm.sh smoke                      # this working tree, 15 minutes on a fast machine with 32 threads
tools/vm/vm.sh smoke --from ~/other-tree  # another checkout or git worktree, uncommitted files included
tools/vm/vm.sh smoke --quick              # 7 minutes: no install, only the tree's configs and login screen
```

"Does this tree install and work on a machine that isn't its author's?" It runs in a VM of its own, named `smoke` (an
existing VM is never used), with no window, and prints one line per check: `ok:`, `FAIL:` with what was seen, or
`skipped:` with the reason.

1. **Install.** An up-to-date Arch Linux with nothing of caelestia_4, nor anything it needs, put in for it. The tree is
   copied in, and `./install.sh` typed on the console. The account's sudo asks for its password, checked before and
   after; the password is typed when sudo asks on that console, and Enter given to the installer's own questions. Any
   other program that stands waiting for an answer is a finding (it gets a `y`, so that the test goes on), and so is a
   second password question or a warning at the installer's end.
2. **Login.** Powered off and started again; at the login screen, a wrong password, then the right one, which has to
   lead to a session where the shell answers. No failed service, no error in Hyprland's config, the keyring open.
3. **Panels, Nexus, windows.** Each drawer, dashboard tab, overlay, every page and sub-page of Nexus (read from the
   tree's own `PageRegistry.qml`), a notification, a toast, the bar, a wallpaper and its colours, a terminal, the window
   switcher. "The shell says it's open" isn't enough: the screen has to have changed where that part comes up, have
   something drawn on it, have no plain white box on the dark theme, and be as before once it is closed.
4. **Lock screen.** hyprlock (the default) and the shell's own lock: Hyprland has to say the session is locked, what is
   typed must not reach the window underneath, a wrong password is refused, the right one unlocks, and the shell is
   still the same process.
5. **After all of it.** The shell never restarted, nothing crashed, sudo still asks. Then logging out, and the plain
   "Hyprland" entry that Hyprland's package puts on the login screen: the shell doesn't run in it, so something has to
   say so.

After every part, the shell's journal is read as well: a new warning, error or failed script counts against the part
that caused it, unless `tools/vm/smoke-allow.txt` has the line, with its reason.

What the test types comes from outside the VM as key presses (QEMU), and the pictures it judges are what the VM's
graphics card shows. Its own work in the VM goes in as root over ssh, with a key made for that VM, so that nothing had
to be made easier for the account. While it looks at the panels, *Keep awake* is on: the idle lock would come in between.

Exit code 0: nothing found; 1: findings; 2: the test couldn't start; 3: cut short (Ctrl+C too), no verdict. The logs, a
screenshot of every part and `result.txt` are in `~/.local/state/caelestia4/vm/smoke/smoke-runs/<time>/` (the last ten runs, about 100 MB each). The
screenshots show the weather, so also the town the internet connection seems to be in. However the test ends, its VM is
stopped and the disk it used removed (`--keep` keeps it until the next run). Only `kill -9` on the test itself leaves
the VM running: the next run, or `vm.sh --name smoke stop`, ends it.

**What is kept between runs**: the clean, updated machine (image and updates) for a week at most (making it takes 1 to 2 minutes), and the last machine an
install ended well on, for `--quick`. The output names the age of both. `--quick` says that it wasn't a clean install:
packages, services and fonts are those of that last install, so a changed PKGBUILD or `install.sh` isn't tested by it.
`vm.sh --name smoke destroy` removes everything (about 12 GB).

**What it doesn't test**: a real GPU, more than one screen, scaling, sound, Wi-Fi, Bluetooth, a battery, suspend and
the idle timers, the session menu's buttons, screen capture and recording, video wallpapers, presets, updates of an
older install, the file manager and file picker, anything that needs an account or an API key, and whether what is drawn is *right*: look at the
screenshots. The submodule comes from its own repo at the recorded commit, not from the tree.

## Memory test

```bash
tools/vm/vm.sh install --dev      # once; again (after reset --pristine) to test other packages
tools/vm/vm.sh memtest --quick    # about 40 minutes; without --quick a little over 2 hours
```

`memtest` prints how long the run will take, worked out from its options.

`memtest` starts a throwaway copy of the installed VM, with no window, so every run begins in the same state. In it,
a driver (`tools/vm/guest/memtest/scenario.sh`) uses the shell in **blocks**, each one repeating one kind of action:

| Block | One cycle |
|---|---|
| `idle`, `final-idle` | nothing, for a while: what the session costs by itself, at the start and after everything |
| `drawers` | launcher, dashboard (and its tabs), sidebar, utilities, session menu, assistant: opened and closed; the volume OSD |
| `panels` | search, cheatsheet, on-screen keyboard, media controls, overlay; the bar hidden and shown |
| `nexus-window` | Nexus opened and its window closed |
| `nexus-pages` | Nexus on each of its pages, then closed |
| `wallpaper` | the next of 12 generated wallpapers, and the colours made from it |
| `wallpaper-picker` | the wallpaper picker opened and closed |
| `notifications` | 40 notifications, 4 toasts, the notification list opened, all cleared |
| `clipboard` | 20 copies, the clipboard view |
| `windows` | 3 terminals, search, the window switcher, all closed |
| `theme` | light, then dark again |

Meanwhile a sampler (`tools/vm/guest/memtest/sampler.py`) reads, every second, the memory of the shell's systemd unit
and, every 5 seconds, the memory (PSS), threads and open files of the shell, Hyprland and their helpers. After each
cycle the driver waits (the *settle*), and the report reads memory at the end of that wait.

`--cycles N`, `--settle S`, `--blocks a,b,c` change the run; `--net off` runs it with no network; `--keep` keeps the
copy's disk (until `reset`). The lock screen, the session menu's actions and screen capture are never used.

Without options a block has 20 cycles after 3 warm-up cycles, and the two idle blocks last 10 minutes each;
`--quick` is 8 cycles after 2, and 4 minutes. `theme` gets half the cycles, but 6 when that many were asked for. A
block needs 6 cycles for a verdict: with fewer it is reported as `n/a` and named as "not judged".

However the test ends (also with Ctrl+C or an error), its VM is stopped and the copy's disk removed (kept with
`--keep`).

### The report

`memtest` ends with a summary and writes `report.md` and `report.json` beside the raw numbers, in
`~/.local/state/caelestia4/vm/<name>/reports/<time>/`. `vm.sh report <that folder>` makes them again. Exit code 0:
nothing found; 1: findings; 2: the test couldn't start (a wrong option, no installed VM) or a run's files can't be
read; 3: the run can't be judged, which includes a test VM that failed on the way. Interrupted with Ctrl+C: 130.

| Verdict | Meaning |
|---|---|
| **ok** | no trend across the block's cycles, or one smaller than the noise |
| **plateau** | it grew at first and then stopped: a cache filling. Not a finding |
| **WARN** | a trend that isn't clearly a leak. Run that block longer (`--blocks X --cycles 40`) |
| **LEAK** | memory still growing in the second half of the block, by more per cycle than the threshold |
| **count leak** | threads, open files or processes growing by one or more per cycle |
| **SPIKE** | during one action, memory rose far above the level before it |
| **IRREGULAR** | the same action cost much more in one cycle than in the others |
| **idle drift** | memory growing while nothing is done |
| **retained** | after everything was closed, clearly more memory than at the start |
| **skipped** | a block didn't run: the shell lacks something it needs. A finding: the block was asked for |
| **INVALID** | the shell or Hyprland restarted, memory was swapped out, the kernel killed something for memory, too many steps failed, or the run ended before its last block |

The thresholds are constants at the top of `tools/vm/memreport.py`. They are starting values: two runs of the same
VM show how much the numbers vary by themselves.

How to read it:

- With the CPU drawing the graphics, every texture and buffer is ordinary memory of the process that owns it. That is
  why a texture that is never freed shows up here, and also why the sizes are larger than on a real machine, where
  that memory is the GPU's.
- What a GPU driver does with memory on a real machine (NVIDIA's above all) isn't reproduced.
- Two runs compare only when made from the same installed VM (the report names the packages).
- A LEAK is a reason to look, not a proof: repeat the block alone with more cycles, then look at what that block
  does in the shell.

## Tests

- `tools/tests/vm-memreport`: the report's verdicts on made-up runs (flat, a cache filling, a leak, a spike, a
  restart, a skipped block, a run cut short...). Part of `tools/ci-lint.sh`.
- `tools/tests/vm`: `vm.sh` without a VM (the cloud-init seed, the QEMU command line with a stub QEMU, ssh's options
  with a stub ssh, the snapshot `--dev` makes, a VM that can't be made, `memtest`'s options and time estimate). Part
  of `tools/ci-lint.sh`.
  `smoke-cases.sh` there has the smoke test's: its options, that nothing it does can reach the host, who types what on
  the console, what counts as strange in the log, how pictures are judged, and how it ends.
- A real boot isn't part of CI: `tools/vm/vm.sh smoke`, or `--name selftest install --dev`, then `memtest --quick`.
