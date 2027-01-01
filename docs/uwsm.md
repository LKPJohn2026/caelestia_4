# uwsm-managed Hyprland session (2026-10-11)

"Hyprland (uwsm-managed)" at the login screen runs Hyprland under [uwsm](https://github.com/Vladimir-csp/uwsm):
the compositor, the shell and every app are systemd user units. **uwsm-only since 2026-10-12**: the plain-session
branches are gone (env.lua is empty, execs.lua starts nothing without uwsm and shows a critical notification asking
for the uwsm session; `CAELESTIA4_UWSM` is only used for that check). The plain login entry is hidden.

## Setup
```
sudo pacman -S --needed uwsm
tools/uwsm-setup.sh        # idempotent
```
Then log out and pick **Hyprland (uwsm-managed)**.

## What changes under uwsm
| | plain Hyprland | uwsm |
|---|---|---|
| Environment | `hypr/hyprland/env.lua`, `hypr/custom/env.lua` (`hl.env`) | `~/.config/uwsm/env-hyprland` (repo: `dots/.config/uwsm/`) + `env-hyprland.d/caelestia4-local.sh` (repo: `dots-extra/uwsm/`), exported to systemd/D-Bus |
| Shell | child of Hyprland | `caelestia4-shell.service` (Restart=on-failure, journald, session-graphical.slice); Ctrl+Super+R restarts the unit. Three failed starts of a new version bring the last good one back (`shell-guard.sh`, install.md > Updating) |
| Clipboard history, GeoClue agent | exec in `execs.lua` | `caelestia4-cliphist@{text,image}`, `caelestia4-geoclue-agent` |
| Copied text after its app closes | gone | stays: `caelestia4-clip-persist` (if `wl-clip-persist` is installed), see below |
| EasyEffects | exec in `execs.lua` (if installed) | `caelestia4-easyeffects` (if installed), background-graphical.slice |
| Memory pressure | systemd-oomd watches the whole user slice (swap) | also `app-graphical.slice` (drop-in, 60 % pressure for 30 s): kills the one app scope causing it; the shell is in session-graphical.slice and is spared |
| Settings app, task manager, mixer, Bluetooth/network apps, recordings, `$` run commands | children of the shell | own unit each via `AppLauncher.exec` (survive a shell restart) |
| fcitx5, KDE Connect (+ indicator) | `custom/execs.lua` | `caelestia4-fcitx5`, `caelestia4-kdeconnectd`, `caelestia4-kdeconnect-indicator` |
| hypridle, ydotoold | exec | packaged `hypridle`, `ydotool` units, started by `execs.lua` |
| One heavy app at a time on the graphics card (install.md) | not there | `caelestia4-gpu-turn`, only while its switch in Nexus > Power & idle is on: the shell starts and stops it, session-graphical.slice |
| Apps (keybinds via `launch_first_available.sh`, launcher, session restore) | children of Hyprland / the shell | own unit each (`uwsm-app --`), app-graphical.slice |
| XDG autostart | not run | runs, except the entries of what's a unit here (`tools/uwsm-setup.sh` hides them in `~/.config/autostart`) |
| Logout | logind Terminate | same (Caelestia session menu uses logind; uwsm-compatible). Don't use Hyprland's `exit`. |

All caelestia4 units are `WantedBy=graphical-session.target` with `ConditionEnvironment=CAELESTIA4_UWSM=1`, so another
session that activates graphical-session.target (Plasma did, while it was installed) skips them. (`caelestia4-gpu-turn` has
the condition but no `[Install]` part: nothing but the shell starts it.) They must **not** be wanted
by uwsm's `wayland-session@hyprland.desktop.target` (the first version did this): a target is implicitly ordered after
what it wants, uwsm orders graphical-session.target after that target, and the units are `After=graphical-session.target`,
so systemd found an ordering cycle at login and deleted the start jobs (no shell, hypridle, fcitx5, clipboard…).
Packaged units (hypridle, ydotool) can't take the condition, so `execs.lua` starts them under uwsm. Earlier versions masked XDG
autostart (`wayland-session-xdg-autostart@hyprland.desktop.target`), while `XDG_CURRENT_DESKTOP` was `Hyprland:KDE`. An
account that has the mask keeps it until `systemctl --user unmask` of that target.

## Launching apps and terminals
Everything goes through `uwsm-app` (`services/AppLauncher.qml`, Hyprland `app()`/`bg()`, `launch_first_available.sh`):
desktop entries by id (`uwsm-app -- btop.desktop`: uwsm handles `Terminal=true`, field codes, `Path=`), commands as
their own unit, terminal commands with `uwsm-app -T` (`$` commands, the calculator, sudo commands, Super+Return,
`@term …` fallbacks). The terminal is the first entry of `~/.config/xdg-terminals.list` (xdg-terminal-exec spec; a
`Hyprland-xdg-terminals.list` there is read first; Settings > Apps > Terminal; installed with `kitty.desktop` if missing). Quickshell's `DesktopEntry.execute()` ignores
`Terminal=true`, which is why launches don't use it.

## The clipboard after an app closes
On Wayland an app hands over what it copied itself, so it used to be gone once the app closed (it was still in the
clipboard history). `caelestia4-clip-persist` runs [wl-clip-persist](https://github.com/Linus789/wl-clip-persist), which
takes over each copy of text or a picture. It leaves alone what only the app can serve in full, so that is still gone
with the app: a copy a password manager marks secret (KeePassXC and others also clear those themselves), office documents,
files cut or copied in a file manager, drawings from Inkscape, and anything over
32 MiB. The formats are listed in the unit. The primary selection (select, then middle click) is not touched, and the
history keeps one entry, not two.

A password manager that doesn't mark its copies can't be told apart from any other app: what it copies stays, as it does in
the clipboard history. To do without the unit, `systemctl --user edit caelestia4-clip-persist`, write `[Unit]` and
`ConditionPathExists=/off`, and log in again; an update keeps that.

## System tray
`caelestia4-sni-watcher` (scripts/caelestia4/sni-watcher.py) is started before the shell (`Wants=`/`After=` in
`caelestia4-shell`) and owns `org.kde.StatusNotifierWatcher`; the shell is only the tray host. Registrations live in
the watcher, so they survive shell restarts (Electron apps such as Claude never re-register). It must start first:
with no watcher, Quickshell takes the name itself, and a watcher started later fails (exit 1). It replaced kded6's
watcher module (2026-10-27, plasma-workspace goes with Plasma). Before that, kded6 had to
start first for the same reason: D-Bus-activated later by a KDE app, it took the watcher over mid-session.

## Login screen
greetd + ReGreet (`tools/greetd-setup.sh`, docs/install.md). Pick **Hyprland (uwsm-managed)**. The greeter lists every
file in `/usr/share/wayland-sessions`, and Hyprland's package brings a plain "Hyprland" too, which starts without the
shell: `install.sh` offers to hide it (`tools/plain-session.sh hide`: the file removed, and a `NoExtract` line in
`/etc/pacman.conf` that keeps updates from restoring it; `show` undoes both). uwsm still needs a `hyprland.desktop` to
start the compositor; it reads the private copy in `~/.local/share/wayland-sessions/` (repo: `dots-extra/uwsm/`), which
the login manager can't see. The plain session still starts from a TTY (`start-hyprland`); a window then says what is
missing and offers to log out.

## Handy commands
```
systemctl --user list-dependencies graphical-session.target | grep caelestia4
journalctl --user -b | grep -i "ordering cycle"   # must be empty
systemctl --user status caelestia4-shell        # or restart / stop
journalctl --user -u caelestia4-shell -f
systemctl --user list-units 'app-*' --type=scope # apps, one unit each
uwsm check is-active && echo "in uwsm"
oomctl                                           # app-graphical.slice should be listed under memory pressure
```
