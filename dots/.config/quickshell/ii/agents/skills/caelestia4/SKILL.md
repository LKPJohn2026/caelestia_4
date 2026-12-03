---
name: caelestia4
description: How the caelestia_4 desktop is put together and how to change it safely. It is a Hyprland session (Lua config, uwsm) with a Quickshell shell, the Nexus settings app, hyprlock and hypridle. Use this before reading or changing anything about this desktop - shell settings, the bar and panels, Hyprland config and keybinds, wallpaper and colours, the lock screen, idle timers - and when the shell or the session misbehaves and you need the right logs, units and commands.
---

# The caelestia_4 desktop

This desktop is caelestia_4: Hyprland with a Lua config, started by uwsm, and a Quickshell shell (config name `ii`)
that draws the bar, panels, launcher, notifications and lock screen. The settings app is called Nexus (Super+I).

Most files here are either replaced at every update or written by the shell. Editing the wrong one loses the change
or breaks the session. Follow the steps below instead of guessing.

## Start here

1. Get the facts of this machine. Nothing about it is written in this skill.

   ```bash
   ~/.config/quickshell/ii/scripts/caelestia4/machine-map.py
   ```

   It prints versions, the session, the monitors, where each part's files are, who owns them, how to apply a change
   and how to inspect it, the `caelestia4-*` units and the shell's IPC targets. Add `--json` for JSON. It only reads.

2. Read the guide for the area you are about to touch (table below).

3. Change shell settings with the settings command, never by editing the JSON files by hand.

   ```bash
   ~/.config/quickshell/ii/scripts/caelestia4/settings.py list TEXT
   ~/.config/quickshell/ii/scripts/caelestia4/settings.py describe ID
   ~/.config/quickshell/ii/scripts/caelestia4/settings.py set ID VALUE --dry-run
   ~/.config/quickshell/ii/scripts/caelestia4/settings.py set ID VALUE
   ```

4. Say what you changed and how to undo it (`settings.py reset ID`, or the file you edited).

## Guides

| Read | When |
|---|---|
| [references/settings.md](references/settings.md) | Any shell option: bar, panels, launcher, notifications, clock, weather, fonts |
| [references/hyprland.md](references/hyprland.md) | Hyprland config, keybinds, window rules, monitors, autostart |
| [references/theming.md](references/theming.md) | Wallpaper, colour scheme, light or dark, accent colour |
| [references/shell.md](references/shell.md) | The shell's unit, restarting it, IPC calls, logs |
| [references/troubleshooting.md](references/troubleshooting.md) | Something is broken: what to look at and what to collect |
| [references/safety.md](references/safety.md) | The do-not list. Read it before the first change |

## The rules in short

- Ask before any change. Show the command or the diff first.
- `~/.config/quickshell/ii/` and most of `~/.config/hypr/` are replaced at every update. Do not edit them.
  Your own Hyprland changes go in `~/.config/hypr/custom/`.
- Files a tool generates (colours, shell overrides, idle timers, Nexus keybinds, the monitor layout) are changed
  through that tool or through Nexus, not by hand.
- `settings.py` refuses options that hold a command, a path or an address, and the safeguards: the lock screen
  (`e4:lock.*`), idle and auto-lock (`e4:caelestia.idle.*`), suspend on low battery, volume protection. Those are
  the user's to change in Nexus (Super+I); the refusal names the page. Do not work around a refusal by editing the
  file.
- Do not restart the shell while an app is fullscreen or the session is locked.
- Do not lock, suspend, log out or power off the machine, and do not run the install scripts or the `sudo` tools.
- Never read or print secrets: the keyring, API keys, anything under `~/.config/caelestia4/`.
- Never write a monitor's name, model or mode into a file. Read them at run time (`machine-map.py`).

The full list with reasons is in [references/safety.md](references/safety.md).

## Where things are

| Part | Files | Apply a change |
|---|---|---|
| Shell code | `~/.config/quickshell/ii/` (replaced at every update) | Not edited here; changes belong in the clone |
| Shell settings | `~/.config/caelestia/shell.json`, `~/.config/illogical-impulse/config.json` | `settings.py set`; applies by itself |
| Hyprland, yours | `~/.config/hypr/custom/` | `hyprctl reload` |
| Hyprland, defaults | `~/.config/hypr/hyprland.lua`, `~/.config/hypr/hyprland/` (replaced at every update) | Not edited |
| Colours | generated from the wallpaper or a scheme | see [references/theming.md](references/theming.md) |
| Lock and idle | hyprlock, hypridle; set by the user in Nexus | see [references/shell.md](references/shell.md) |

The clone this desktop was installed from is at the path in `~/.config/caelestia4/repo` (read only that one file in
that folder). Its `docs/install.md` has the full list of who owns which file.

## How this skill got here

The user turned it on with `agent-setup.py enable`. That linked this folder into the agents' skill folders and added
a short block, between `<!-- caelestia4:begin ... -->` and `<!-- caelestia4:end -->`, to their instruction files.
Do not edit that block or the links. To see the state, this only reads:

```bash
~/.config/quickshell/ii/scripts/caelestia4/agent-setup.py status
```

Turning it on or off is the user's call (`agent-setup.py enable`, `agent-setup.py disable`).
