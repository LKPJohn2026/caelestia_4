# Hyprland

The config is Lua (Hyprland 0.55 or newer). Run `machine-map.py` for the version on this machine.

## Layout

`~/.config/hypr/hyprland.lua` is the loader. It loads, in this order:

1. `hyprland/lib`, `hyprland/services`, `hyprland/variables`, then `custom/variables.lua`
2. `hyprland/env`, then `custom/env.lua`
3. `hyprland/execs`, `hyprland/general` (look), `hyprland/input` (keyboard, mouse, touchpad, gestures, cursor),
   `hyprland/animations`, `hyprland/rules`, `hyprland/gaming` (the `game` tag, tearing, VRR), `hyprland/colors`
4. `custom/nexus-keybinds.lua` when it exists, then `hyprland/keybinds`, `hyprland/resizer`, `hyprland/session`
5. `custom/execs.lua`, `custom/general.lua`, `custom/rules.lua`, `custom/gaming.lua`, `custom/keybinds.lua`
6. `workspaces.lua` and `monitors.lua` when they exist
7. `hyprland/shellOverrides/main.lua`
8. the layouts Super+Y gave single workspaces (`hyprland/layouts.lua`), last

Later files win. So the user's `custom/` files override the defaults, and the shell's overrides win over both: a
setting changed in Nexus beats the same key in `custom/general.lua` until it is reset in Nexus.

## Who owns which file

All paths are under `~/.config/hypr/`.

| File | Owner | You may |
|---|---|---|
| `custom/execs.lua`, `custom/general.lua`, `custom/rules.lua`, `custom/gaming.lua`, `custom/keybinds.lua`, `custom/env.lua`, `custom/variables.lua` | the user | edit, after asking |
| `hyprland.lua`, `hyprland/` | the installer; replaced at every update | read only |
| `hypridle.conf`, `hyprlock.conf`, `hyprlock/` | the installer; replaced at every update | read only |
| `hyprland/shellOverrides/main.lua` | Nexus (the `h:` options) | read only |
| `custom/nexus-keybinds.lua` | Nexus > Hyprland > Keyboard shortcuts | read only |
| `monitors.lua` | Nexus > Display | read only |
| `hypridle-timeouts.conf` | Nexus > Power & idle | read only |
| `hyprland/colors.lua`, `hyprlock/colors.conf` | the colour scheme | read only |
| `hyprlock/strings.conf`, `hyprlock/layout.conf`, `hyprlock/lockwall.conf` | the lock screen scripts and settings | read only |
| `~/.local/state/caelestia4/workspace-layouts` (not under `~/.config/hypr/`) | Super+Y | read only |
| `workspaces.lua`, `xdph.conf` | created once, then the user's | edit, after asking |

An edit to a "replaced at every update" file is lost at the next update. An edit to a generated file is lost the
next time its tool writes it.

## Making a change

Put it in the matching file under `~/.config/hypr/custom/`:

- A setting: `custom/general.lua`.
- How windows and workspaces move: first offer Nexus > Hyprland > Windows & effects > Animation style (the setting
  `e4:caelestia.windowAnimations.style`, live). An animation of the user's own is an `hl.animation` in
  `custom/general.lua`; it wins over every style, so a style that seems to do nothing may be hidden by one there.
- A window or layer rule: `custom/rules.lua`.
- A game (one rule adding the `game` tag) or the game settings (`GAMING`, `GAMING_RULES`): `custom/gaming.lua`.
- Something to start with the session: `custom/execs.lua`.
- A keybind: `custom/keybinds.lua`.
- A different default app (terminal, browser, file manager): copy the variable from
  `~/.config/hypr/hyprland/variables.lua` into `custom/variables.lua` and change it there.

Copy the form of an existing line in the matching `hyprland/` file. A keybind looks like this:

```lua
hl.bind("SUPER + F9", hl.dsp.exec_cmd(app("kitty")), { description = "App: Terminal" })
```

`app(cmd)` starts the command as its own uwsm unit. Use it for anything that opens a window.

Then reload and check:

```bash
hyprctl reload
hyprctl -j binds
```

`hyprctl reload` starts a fresh Lua state and reads every file again. Environment variables are the exception: they
need the user to log out and in. Under uwsm they are set in `~/.config/uwsm/env-hyprland.d/`, not in the Lua files.

If the reload reports an error, undo your edit first, reload again, then look for the cause.

## Keybinds

- The defaults are in `~/.config/hypr/hyprland/keybinds.lua`. Do not edit it.
- The user's own are in `~/.config/hypr/custom/keybinds.lua`.
- Changes made in Nexus are in `custom/nexus-keybinds.lua`. Do not edit it.

List every shortcut as JSON, with the Nexus changes applied and conflicts marked. This only reads:

```bash
~/.config/quickshell/ii/scripts/caelestia4/nexus-keybinds.py list
```

To change the keys of an existing shortcut, tell the user to use Nexus > Hyprland > Keyboard shortcuts. Add new
shortcuts in `custom/keybinds.lua`. Check `list` first so the keys are free: a bind there takes the place of every default
on the same keys. `keep_default = true` in its options lets both run.

Some shortcuts to know: Super+I opens Nexus, Ctrl+Super+R restarts the shell, Ctrl+Super+Shift+R restarts
sound (PipeWire), Super+L locks, Super+Alt+P hides or shows the screenshots pinned on the screen (Super+Shift+S, then
"Pin on the screen", pins one).

## Layouts

The layout of every workspace is Nexus > Hyprland > Windows & effects > Tiling layout (`h:general:layout`): `dwindle`,
`master` or `scrolling`, where windows stand side by side in a strip that runs past the screen's edges. Super+Y turns
scrolling on or off for the workspace in front only, and that is kept; Super+Shift+Y steps through the preset column
widths; Super+; and Super+' make the split or the column smaller or larger in any layout. Super+arrows move the focus,
also to a column off the screen. While any workspace scrolls, all workspace changes fade instead of sliding sideways,
because the columns off the screen would slide over the other workspace, and the three-finger pinch makes a window
fullscreen only when the fingers are lifted. To give a workspace a layout, tell the user to press Super+Y there: it wins
over a rule for that workspace in `workspaces.lua` or `custom/`. If it seems to do nothing, look there for a rule for
several workspaces (`r[1-9]`) with a `layout`, after one for that workspace alone: that one still wins.

The assistant's shortcuts, in the defaults:

| Keys | Does |
|---|---|
| Super+Ctrl+A | opens the assistant on the coding agent |
| Super+Ctrl+Shift+A | continues the agent's session in a terminal |
| Super+Ctrl+D | starts or stops dictation into the assistant (Voxtype) |
| Super+Ctrl+E | puts the text selected in any window in the assistant's input (sends nothing) |
| Super+Shift+Esc | the panic key: stops the agent and its computer-use tools, also on the lock screen and in every submap |

The panic key is two binds on one key: a `global` for the shell and an `exec` of `agent-panic.py`, which works when
the shell hangs. Never unbind, rebind or cover Super+Shift+Esc, not in `custom/keybinds.lua` either, and never trigger
these binds or their globals yourself (no `hyprctl dispatch global quickshell:...`). Their keys are the user's to change
in Nexus, which moves both panic binds together.

## Monitors

Never write a monitor's name, description, mode or scale into any file. The layout is saved by Nexus > Display into
`monitors.lua`. Read the current state at run time:

```bash
~/.config/quickshell/ii/scripts/caelestia4/machine-map.py
hyprctl -j monitors
```

To change the layout, tell the user to open Nexus > Display.

## Inspect

```bash
hyprctl -j version
hyprctl -j clients
hyprctl -j binds
hyprctl -j monitors
```

Hyprland's log is `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.log`.

## What not to do

- No `hyprctl dispatch` that locks, suspends, exits the session, switches the screens off or closes windows.
- No `hyprctl eval` to set options for good. Such a change is gone at the next reload. Put the setting in `custom/`.
- Do not create `custom/nexus-keybinds.lua` or `monitors.lua` by hand.
