# The shell

The shell is Quickshell with the config named `ii`. Its files are in `~/.config/quickshell/ii/`. That folder is
replaced at every update and files added to it are deleted, so nothing is edited there.

## The unit

The shell runs as the user unit `caelestia4-shell.service`. It starts the tray watcher
`caelestia4-sni-watcher.service` before itself. Apps started from the shell are their own uwsm units, so a shell
restart does not close them.

```bash
systemctl --user status caelestia4-shell.service
systemctl --user list-units 'caelestia4-*'
```

`machine-map.py` lists every `caelestia4-*` unit on this machine with its state, including installed units that are
not loaded.

## Restart rules

Shell settings apply by themselves. Hyprland changes need `hyprctl reload`. A restart is only needed after the
shell's own files changed (an update) or when the shell hangs.

There is no hot reload. The restart command is:

```bash
systemctl --user restart caelestia4-shell.service
```

Before you run it, all of these must hold:

1. The user agreed to it in this conversation.
2. No app is in real fullscreen. A restart under a game or a video is disruptive. Hyprland's `fullscreen` value is
   2 for real fullscreen and 1 for a maximised window; a maximised window does not block a restart. Check:

   ```bash
   hyprctl -j clients | jq '[.[] | select(.fullscreen == 2)] | length'
   ```

   It must print 0. If the command fails or prints nothing, do not restart.
3. The session is not locked. The shell can draw the lock screen itself, and restarting it then kills the lock.
   So never schedule or delay a restart: it could land in a locked session.

If one of them does not hold, tell the user to restart it when they can (Ctrl+Super+R).

Never start a second shell (`qs -c ii` by hand) and never stop or disable the unit.

## IPC

The shell answers calls on named targets. List them, with their functions, on this machine:

```bash
qs -c ii ipc show
```

Call one:

```bash
qs -c ii ipc call TARGET FUNCTION [ARGS]
```

Examples that only read or only open something the user can close:

```bash
qs -c ii ipc call nexus open
qs -c ii ipc call nexus openAt ROUTE
qs -c ii ipc call wallpaper get
qs -c ii ipc call notifs isDndEnabled
qs -c ii ipc call drawers list
```

Do not call the `lock` target, and do not call functions that clear, cancel or record (for example `notifs clear`,
the `region` target) unless the user asked for exactly that.

The `assistant` target has three functions only: `agent` opens the assistant on the coding agent, `reviews` opens the
assistant on its review request list (it answers no request and starts nothing), and `panic` stops the
agent, its computer-use tools and the built-in assistant's turn (the panic key, Super+Shift+Esc). Never call
`assistant panic` unless the user asked for exactly that: if you are that agent, it ends you mid-task. Dictation and
the terminal hand-off have no IPC call on purpose; do not look for another way to start them. When the user's agent is
Claude in the sidebar, a `qs` or `quickshell` command asks the user first.

There is no IPC target for settings. Settings go through `settings.py` (see [settings.md](settings.md)).

## Logs

```bash
journalctl --user -u caelestia4-shell.service -b --no-pager | tail -n 100
qs log -c ii -t 100
```

Follow it live while the user reproduces a problem:

```bash
journalctl --user -u caelestia4-shell.service -f
```

## Lock screen and idle

- Locking is `loginctl lock-session` (Super+L). hypridle calls the shell's lock. The shell either shows its own lock
  screen or hands over to hyprlock, depending on a setting on the Nexus lock page.
- hyprlock is run by `~/.config/quickshell/ii/scripts/caelestia4/hyprlock-guard.sh`, which starts it again if it
  dies while the session is locked.
- The idle timers (lock, screen off, suspend) are set in Nexus > Power & idle. They are written to
  `~/.config/hypr/hypridle-timeouts.conf`.
- `settings.py` refuses to set or reset the lock screen options (`e4:lock.*`), the idle timers and lock before
  sleep (`e4:caelestia.idle.*`), suspend on low battery (`e4:battery.automaticSuspend`, `e4:battery.suspend`) and
  volume protection (`e4:audio.protection.*`). It still lists and describes them. They are the user's to change in
  Nexus; the refusal names the page. `c:lock.*` and `c:general.idle.*` are not options on this desktop.
- Do not lock or suspend the machine yourself, and do not change these options or timers by any other route. See
  [safety.md](safety.md).

## Other helpers (read-only)

```bash
~/.config/quickshell/ii/scripts/caelestia4/nexus-export.sh --stdout
~/.config/quickshell/ii/scripts/caelestia4/nexus-diagnostics.sh
```

`nexus-export.sh --stdout` prints the settings that differ from their defaults as JSON, secrets removed.
`nexus-diagnostics.sh` writes a bug-report text (versions, changed settings, the last log lines, secrets replaced) to
a file under `/tmp` and prints its path.
