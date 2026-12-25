# Wallpaper and colours

One pipeline makes every colour. Use its entry points. Do not edit the files it writes.

## How it works

1. The wallpaper or a colour choice goes to `switchwall.sh`.
2. With caelestia-cli installed (the usual case), `scheme.py` asks it for the scheme. caelestia-cli keeps the result
   in `~/.local/state/caelestia/scheme.json`.
3. After every change caelestia-cli runs `scheme.py bridge`. That renders the matugen templates and then runs
   `applycolor.sh`, which themes the terminal and the remaining apps.

Run `machine-map.py` to see which parts are present on this machine.

## What is regenerated

Every colour change rewrites these. An edit by hand is lost.

- `~/.local/state/quickshell/user/generated/` (the shell's `colors.json`, the terminal theme, the wallpaper path)
- `~/.config/hypr/hyprland/colors.lua`
- `~/.config/hypr/hyprlock/colors.conf`
- `~/.config/fuzzel/fuzzel_theme.ini`
- `~/.config/gtk-3.0/thunar.css`
- `~/.local/state/caelestia/scheme.json`
- the themes of the apps Caelestia colours (btop, cava, Zed, Zen, spicetify and others)

The templates are in `~/.config/matugen/`. That folder is replaced at every update.

## Read the current state

```bash
~/.config/quickshell/ii/modules/caelestia/utils/scripts/scheme.py get
qs -c ii ipc call wallpaper get
```

`scheme.py get` prints JSON with `name`, `flavour`, `mode` and `variant`. The name `dynamic` means the colours come
from the wallpaper. `scheme.py list` prints the preset schemes.

## Change it

Ask first. A colour change is visible at once on the whole desktop.

Wallpaper (an image or a video in the wallpaper folder):

```bash
qs -c ii ipc call wallpaper list
qs -c ii ipc call wallpaper set PATH
```

The user can also right-click a picture or a video in Atlas and choose **Set as wallpaper**.
It can also change by itself: Nexus > Wallpaper & style > Wallpaper options > Change by itself (the settings
`e4:background.wallpaperShuffle.*`, off by default). `qs -c ii ipc call wallpaperShuffle status` says when, or what it
waits for; `wallpaperShuffle next` changes it now.
To find one by colour or shape: the wallpaper selector (Ctrl+Super+T) has filters over the pictures.

Light or dark:

```bash
~/.config/quickshell/ii/scripts/colors/switchwall.sh --mode dark --noswitch
~/.config/quickshell/ii/scripts/colors/switchwall.sh --mode light --noswitch
```

`--noswitch` keeps the current wallpaper.

An accent colour instead of the wallpaper's colours, and back:

```bash
~/.config/quickshell/ii/scripts/colors/switchwall.sh --color '#RRGGBB' --noswitch
~/.config/quickshell/ii/scripts/colors/switchwall.sh --color clear --noswitch
```

A preset scheme, or wallpaper colours again:

```bash
~/.config/quickshell/ii/modules/caelestia/utils/scripts/scheme.py list
~/.config/quickshell/ii/modules/caelestia/utils/scripts/scheme.py set NAME FLAVOUR
~/.config/quickshell/ii/modules/caelestia/utils/scripts/scheme.py set dynamic
```

The same choices are in Nexus > Wallpaper & style. Prefer telling the user where the page is when they only want to
try things.

## Settings that belong to theming

Transparency, fonts and similar options are shell settings. Use `settings.py` (see [settings.md](settings.md)). The
wallpaper folder and other paths are protected there. The user changes them in Nexus.

## What not to do

- Do not run `scheme.py bridge` or `applycolor.sh` yourself. They are steps of the pipeline, not entry points.
- Do not run `matugen` directly. Without the bridge the shell and the apps end up with different colours.
- Do not edit `~/.config/caelestia/cli.json`. It tells caelestia-cli what to theme (GTK, Qt, apps).
- Do not write GTK or Qt theme files, `kdeglobals` or Kvantum files. This desktop does not manage them through
  those, and the user may share the account with another desktop.
- Do not download wallpapers or images on your own.
