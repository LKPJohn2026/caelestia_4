# Troubleshooting

Look first, change last. Most problems are answered by the facts of the machine and one log.

## Collect

```bash
~/.config/quickshell/ii/scripts/caelestia4/system-check.py --text
~/.config/quickshell/ii/scripts/caelestia4/machine-map.py
systemctl --user status caelestia4-shell.service
journalctl --user -u caelestia4-shell.service -b --no-pager | tail -n 100
~/.config/quickshell/ii/scripts/caelestia4/settings.py list --changed
```

`system-check.py` looks for the known problems (Nexus > System check shows the same) and only reads.
Its `--repair` restarts services and ends processes: leave that to the user, who has the buttons in Nexus.

For a bug report, this writes one text file with versions, the changed settings and the last log lines, with
secrets replaced and the home folder shown as `~`. It only reads. It prints the path it wrote:

```bash
~/.config/quickshell/ii/scripts/caelestia4/nexus-diagnostics.sh
```

Do not run `./diagnose` from the clone. It asks questions and offers to upload its result to a public paste site.

When you quote a log to anyone, leave out lines that hold tokens, keys, addresses or the user's name.

## Journal commands

| What | Command |
|---|---|
| The shell, this boot | `journalctl --user -u caelestia4-shell.service -b` |
| The shell, live | `journalctl --user -u caelestia4-shell.service -f` |
| The lock screen | `journalctl -t hyprlock -t hyprlock-guard -b` |
| Every caelestia4 unit | `systemctl --user list-units 'caelestia4-*'` |
| Ordering cycles at login (must be empty) | `journalctl --user -b \| grep -i "ordering cycle"` |
| Apps, one unit each | `systemctl --user list-units 'app-*' --type=scope` |
| Is this a uwsm session | `uwsm check is-active` |
| The session's environment | `systemctl --user show-environment` |

Hyprland's own log is `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.log`. After a lock screen
failure a copy is kept at `~/.local/state/caelestia4/hyprland-lockfail.log`. The updater's log is
`~/.local/state/caelestia4/update.log`.

## Common failures

**The bar and panels are gone.** The shell is not running or hangs.
Check `systemctl --user status caelestia4-shell.service` and its journal. The unit restarts itself after a crash.
A new version that fails to start three times is replaced by the last good one. This shows what happened, in one line:
`~/.local/lib/caelestia4/shell-guard.sh status`. Its `restore` command replaces the shell's files: only the user runs it.
If it is stopped, follow the restart rules in [shell.md](shell.md) and ask first.

**A setting did not apply.**
Run `settings.py describe ID`. Look at when it applies: some need the next lock, an app restart or a new login.
Run `settings.py get ID` to see whether the value is in the file. An end-4 key that follows a Caelestia key is
copied from it by the shell: the command refuses that key and names the `c:` id to use (see
[settings.md](settings.md)).

**The shell reports config problems after a change.**
A hand edit left an unknown or invalid key in `~/.config/caelestia/shell.json`. Show the user the key. Do not
delete parts of the file on your own.

**A Hyprland change did nothing.**
Was it written in `~/.config/hypr/custom/`? Was `hyprctl reload` run? Is the same option set later by
`hyprland/shellOverrides/main.lua` (Nexus)? The shell's overrides are loaded last and win. Environment variables
need a new login.

**A keybind does nothing or does the wrong thing.**
Run `nexus-keybinds.py list` (see [hyprland.md](hyprland.md)) and look for the keys and the `conflict` field.
`hyprctl -j binds` shows what Hyprland has loaded.

**Colours are wrong or mixed after a wallpaper change.**
Run `scheme.py get` (see [theming.md](theming.md)). Do not repair generated colour files by hand. Setting the
wallpaper or the mode again runs the whole pipeline.

**The lock screen died or the screen stays black after resume.**
Read `journalctl -t hyprlock -t hyprlock-guard -b` and the saved Hyprland log. Do not try to fix a lock problem by
running lock, unlock or suspend commands. The recovery steps for the user are in the clone's `docs/install.md`,
section "Lock screen and suspend".

**The idle lock or suspend never happens.**
`~/.config/hypr/hypridle-timeouts.conf` is missing or empty, or Keep awake is on
(`qs -c ii ipc call idleInhibitor isEnabled`). The timers are set in Nexus > Power & idle. Check
`systemctl --user status hypridle.service`.

**Tray icons are missing.**
Check `systemctl --user status caelestia4-sni-watcher.service`. Apps register with the watcher once, so an app
started while it was down needs to be started again by the user.

**Screen sharing shows no picker.**
`~/.config/hypr/xdph.conf` must point at the shell's picker
(`~/.config/quickshell/ii/scripts/caelestia4/share-picker.py`). Check
`systemctl --user status xdg-desktop-portal-hyprland.service`.

**An update failed.**
Read `~/.local/state/caelestia4/update.log`. Do not run the updater or the install scripts yourself. Report what
the log says.

## When you are not sure

Stop and say what you found. Give the user the command to run or the Nexus page to open. A wrong guess here can
lock them out of their session.
