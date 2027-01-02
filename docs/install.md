# Installing caelestia_4

The result is a **Hyprland (uwsm-managed)** session on the login screen running the Caelestia-design shell on end-4's
illogical-impulse. It doesn't need KDE Plasma: it brings its own login screen, key store, tray and Qt / GTK theming
(see [Without Plasma](#without-plasma)).

**Arch-based systems with systemd only** (Arch, CachyOS, EndeavourOS…, x86_64). Other distros aren't supported.

> [!WARNING]
> Read the scripts before running them. Take a snapshot first if your system supports it (`snapper`, Timeshift…).

## 1. Install

One command, as your user (not root; it asks for sudo when it needs it):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/LKPJohn2026/caelestia_4/main/install.sh)
```

It clones the repo to `~/.local/share/caelestia_4` (`C4_DIR=… ` before the command to put it elsewhere) and runs its
`install.sh`. Or clone it yourself, with its submodule (a zip of the repo won't work):

```bash
git clone --recursive https://github.com/LKPJohn2026/caelestia_4.git
cd caelestia_4
./install.sh
```

`./install.sh --dry-run` prints every command without running any, `./install.sh --list-deps` the packages it would
install, `./install.sh -h` the other options. Everything it prints goes to `~/.local/state/caelestia4/install-*.log`.

What it does, in order, asking before anything you might not want:

1. Checks the system (Arch-based, systemd, x86_64, 8 GB free, your user session) and updates it (`pacman -Syu`), with
   `base-devel` and `git`.
2. Uses `yay` or `paru` for the AUR packages; with neither, asks to build `yay-bin`.
3. Asks to remove what would conflict: other builds of the packages it makes itself (end-4's
   `illogical-impulse-quickshell-git` or another Quickshell, caelestia-cli, qtengine, Atlas, Wormhole, the Bibata cursor),
   PulseAudio and its modules (PipeWire replaces it), and what the AUR packages conflict with (`darkly` for
   `darkly-bin`, `yq` for `go-yq`…). pacman replaces each in the same transaction that installs what replaces it, so a
   build or download that fails leaves it in place, and pacman refuses when another package still needs the old one.
4. Installs the dependencies (below) and builds this repo's packages. A re-run skips the ones already at their version,
   except the ones using Qt's private API when Qt moved to a new minor release (those are built again).
5. Turns on Bluetooth and NetworkManager. If another network service runs here (systemd-networkd, iwd alone, dhcpcd,
   connman), NetworkManager stays off and it tells you how to switch: Nexus and the bar show no networks without it.
6. Installs the fonts no package has (`tools/fonts-install.sh`) and the configs (`tools/install-main.sh`, no sudo,
   backs up what it replaces to `~/.local/state/caelestia4/backup-*`). When `~/.config/hypr`, `~/.config/quickshell/ii`
   or `~/.config/matugen` is a link, into a dotfiles repository say, the install stops before it changes anything and
   names it: see [Your account](#your-account-no-sudo).
7. The login screen: if you have one (SDDM, GDM, LightDM…), it stays. With none, it asks to set up **greetd +
   ReGreet** (`tools/greetd-setup.sh`). It also asks whether to hide the plain "Hyprland" session, which starts without
   the shell (`tools/plain-session.sh`). `--no-login` skips this step.

Reboot (or log out) and pick **Hyprland (uwsm-managed)**. The shell runs as the `caelestia4-shell` user unit
(`systemctl --user restart caelestia4-shell`, or Ctrl+Super+R). After the first login, `tools/greetd-setup.sh` again
gives the login screen your colours, wallpaper and language. It copies them, so run it again after changing the language.

Japanese, Korean and Chinese need a font that has them: install `noto-fonts-cjk` before you choose one of these languages.

The configs have to be in `~/.config`: with `XDG_CONFIG_HOME` set to anywhere else the installers stop without changing
anything. `XDG_CACHE_HOME` can be anywhere, and so can `XDG_STATE_HOME`, set the same in the session and for the
installer, which links `~/.local/state/quickshell` and `caelestia` to it for what can only name those.

`install-main.sh` never overwrites your own files: `~/.config/hypr/custom/`, `monitors.lua`, `workspaces.lua` and the
configs of apps it themes (btop, cava, fastfetch, Zen…) are only created when missing. [Who owns which
file](#who-owns-which-file) has the full list.

## 2. What gets installed

All of it comes from PKGBUILDs in this repo, which you can read first. `./install.sh --list-deps` prints the exact list.

| | What | From |
|---|---|---|
| **Session** | Hyprland ≥ 0.55 (the config is Lua), uwsm, hypridle, hyprlock, hyprpicker, hyprsunset, xdg-desktop-portal-hyprland | repos |
| **end-4's dependencies** | metapackages in `sdata/dist-arch/illogical-impulse-*`: audio (PipeWire, cava…), backlight, basic tools, fonts and themes, hyprland, kde (`gnome-keyring`, NetworkManager), portals, Python, screen capture (grim, slurp, gpu-screen-recorder…), toolkit, widgets, MicroTeX, the Bibata cursor | repos + AUR |
| **This fork's** | `sdata/dist-arch/illogical-impulse-caelestia4`: the plugin's build tools, `bluez`, `btop`, `ddcutil`, `socat`, `uwsm`, `wl-clip-persist` (MIT)… | repos + AUR |
| **Built here** | `packaging/caelestia4-*`: Quickshell pinned to a known-good commit, the Qt theme (qtengine), the Open / Save dialogs (Wormhole), the file manager (Atlas), caelestia-cli (colour schemes, app themes); and the Caelestia QML plugin, into `~/.local/lib/qt6/qml` | built with `makepkg` |
| **From the AUR** | `breeze-plus`, `darkly-bin`, `libcava`, `otf-space-grotesk`, `python-materialyoucolor`, `qt6-m3shapes-git`, `ttf-readex-pro`, `ttf-rubik-vf`, `ttf-twemoji` (and `wlogout` on plain Arch; CachyOS has it) | yay / paru |
| **Login screen** (only without one) | `greetd`, `greetd-regreet` | repos |
| **Services** | `bluetooth`, `NetworkManager` | enabled |

About 1.5 GB of downloads and 6 GB of disk (it checks for 8 GB free). Quickshell and the Caelestia plugin use Qt's private API: **after every Qt minor
update, both are built again**: `./install.sh` notices it (as does Nexus > Updates, see [Updating](#updating));
`./install.sh --rebuild` builds everything of this repo again regardless.

Optional, enables the matching features:

- `mpvpaper` — video wallpapers
- `thunar thunar-volman tumbler gvfs` — a file manager to fall back on without Atlas
- `spotify-launcher` + `spicetify-cli` (AUR) — Spotify with the Caelestia theme
- `voxtype-bin` (AUR, MIT, [Voxtype](https://github.com/peteonrails/voxtype)) — dictation into the assistant
  ([agents.md](agents.md#dictation)). Neither `install.sh` nor the shell installs, sets up or starts it: after
  `yay -S voxtype-bin`, run `voxtype setup --download` once (its default speech model, Whisper base.en, is a 142 MB
  download) and `systemctl --user enable --now voxtype`, then turn on Dictation in Nexus > Panels > Assistant. Undo:
  `systemctl --user disable --now voxtype`, `yay -Rs voxtype-bin`, and delete `~/.config/voxtype/` and
  `~/.local/share/voxtype/` (its config and its models), which the package leaves

### Install by hand

What `install.sh` runs, for when you'd rather do each step yourself. The AUR packages (the row above) can't be fetched
by `makepkg -s`: install them with an AUR helper first. `./install.sh --list-deps` lists them for this system.

```bash
sudo pacman -Syu --needed base-devel git
yay -S --needed --asdeps $(./install.sh --list-deps | sed -n '/^# from the AUR/,/^# built/{/^#/d;p}')
for m in audio backlight basic fonts-themes kde portal python screencapture toolkit widgets hyprland caelestia4 \
         microtex-git bibata-modern-classic-bin; do (cd "sdata/dist-arch/illogical-impulse-$m" && makepkg -Csi); done
for p in quickshell qtengine wormhole atlas cli; do (cd "packaging/caelestia4-$p" && makepkg -Csi); done
sudo systemctl enable --now bluetooth NetworkManager
tools/fonts-install.sh            # sudo: fonts no package provides (the lock screen's, the presets')
tools/install-main.sh             # no sudo: the plugin, the configs and the uwsm session
tools/greetd-setup.sh             # optional, sudo: the login screen (greetd + ReGreet)
```

## 3. One-time choices after the first login

- **Settings** (Super+I): Nexus, the control centre, for every setting of the shell.
- **Colours**: Nexus → Wallpaper & style → Colours: follow the wallpaper, or a preset scheme.
- **Editors / apps themed by Caelestia's integrations**: pick the theme named **Caelestia** once in VS Code / Cursor /
  VSCodium and Zed; restart Zen once.
- **Brave's frame colour** (Brave and Brave Origin) follows the scheme through a browser policy; allow it once:
  `sudo install -d -o "$USER" /etc/brave/policies/managed`
- **Discord**: with Vesktop (or Vencord / Equicord / Equibop / BetterDiscord / Legcord), enable the theme
  **Midnight (Caelestia)** once in its Settings > Themes; caelestia-cli keeps its colours in step (it needs `dart-sass`).
- **Spotify**: open it once and log in, then `spicetify config spotify_path ~/.local/share/spotify-launcher/install/usr/share/spotify prefs_path ~/.config/spotify/prefs`
  and `tools/install-main.sh` again (it sets the theme); after Spotify updates itself, run `spicetify backup apply`.
- **NVIDIA with an iGPU, monitors on the NVIDIA card** (optional): Hyprland picks a GPU by itself. If it picks the wrong
  one, `system/udev/99-caelestia4-dgpu.rules` gives the NVIDIA card a stable name and the session then renders on it
  (not for a laptop whose panel is on the iGPU).
- **Monitors**: Nexus → Display saves your layout to `~/.config/hypr/monitors.lua`; until then Hyprland uses each
  monitor's preferred mode, at the scale that suits its pixel density (1 in a virtual machine, or when it reports no
  size, as some projectors do).

## Presets and the bar

A preset (Nexus → Wallpaper & style → Presets, or Ctrl+Super+P for the next one) sets the wallpaper, desktop widgets,
colours, lock screen wallpaper and avatar: the look. Your own bar and frame stay as they are. Some presets also bring a
bar of their own, and with it the dynamic island in the middle of that bar and, if the preset turns it on, a dock. Each
installed preset says which bar it brings: **Own bar** or **Standard bar**. The standard bar is the shell's vertical
one; Nexus calls the other the preset's bar.

- **Use its layout too** (Nexus → Wallpaper & style → Presets, under **Use presets**) decides whether a preset's own
  bar and dock are used. It is off on a new install: a preset changes only the look. Turn it on and the bar and dock
  of the preset in use come up at once; turn it off and the standard bar is back at once. Nothing is applied again and
  no other setting changes. The setting is yours: no preset changes it, and the next preset (Ctrl+Super+P), a preset
  per workspace, Undo and **Use presets** all follow it. Everything below about a preset's bar is with it on.
- **After an update from a version without this setting**, it is turned on once if a preset's bar was in use: the
  bar of the preset on screen, the bar of the preset that comes back when you turn **Use presets** on again, or, with
  **A preset per workspace**, the bar of any workspace's preset. So the update changes nothing on your screen.
  Otherwise it starts off.
- **Coming from end-4** with your `~/.config/illogical-impulse/config.json`: you start with the standard bar. Another
  bar comes only from a preset that brings one, with **Use its layout too** on.
- **One bar at a time.** While a preset's bar is in use, that bar (at the top or bottom, or on the left or right edge)
  replaces the standard bar and its frame. Apply a preset without one, turn **Use its layout too** off, or turn **Use
  presets** off, and the standard bar comes back. With **A preset per workspace** on, going to a workspace applies its
  preset, so the bar can change with it. Nexus → Panels → **Bar in use** shows which one is up and from which preset,
  and opens **Preset bar**: what the preset's bar gives (edge, items, dock, island, frame, auto-hide), read-only. While
  the standard bar is up, that page links to **Use its layout too**.
- **Every screen.** A preset's bar shows on every screen the shell is on. **Screens without a bar** (Nexus → Panels →
  Taskbar) applies only to the standard bar.
- **The dock** shows only with a preset's bar, and only if the preset turns it on. It never shows beside the standard
  bar, so with **Use its layout too** off there is none.
- **The island** shows media, volume, brightness, notifications, timers and recording. It is in the middle of every
  preset's bar at the top or bottom: when the bar does not have it, the shell adds it there (the preset itself is not
  changed). Click it, or press **Super+M** (the bar's media item does the same), and it expands into a panel under it:
  the media player with its controls, your notifications with their buttons, the running timer, and Lock, Sleep,
  Reboot and Shutdown. A click outside or Super+M again closes it. Closed or opened again half way, it turns round
  with the speed it has; Nexus → Look & feel → Animation duration makes it faster or slower, and 0 % stills it. While
  the island is on screen, the usual on-screen display and notification popups step aside so nothing shows
  twice, and **Ctrl+Alt+Delete** opens the island's own Lock / Sleep / Reboot / Shutdown strip (the power button still
  opens the full session menu). A vertical preset's bar has no island in it: there Super+M opens the
  same panel at the top centre of the screen, and the usual on-screen display and popups stay.
- **Hover for the standard popouts.** Hovering a button of the preset's bar opens the popout the standard bar has for the
  same thing, growing out of the bar's edge: the volume icon, a muted mic and the mic button open audio; the Wi-Fi
  icon and the network speed open the network list (with its password step); bluetooth, the battery (and a low mouse
  or keyboard battery), the keyboard layout, the updates counter, the AI limits and the window title (the window's
  details) open theirs. A click does what it did before: the status icons still open the sidebar. Tray icons are not
  part of this: a left click on one opens the app, a right click opens that bar's own menu, and hovering shows its
  tooltip (an icon with no menu opens its app on both clicks, one that is only a menu opens that). App icons in the
  bar (a preset whose bar lists the dock's apps) are not part of it either: a left click brings the app up or starts
  it, a middle click starts another, and a right click opens the dock's menu for it (new window, move to a workspace,
  pin or unpin, close). The popout takes
  the place of the bar's own tooltip for that button, and it never shows together with the island's panel. Nexus →
  Panels → Preset bar → **Standard popouts on hover** turns it off; the bar's own tooltips are back then.
- **No dashboard with a preset's bar.** While a preset's bar is up, the dashboard (media, calendar,
  weather, system stats) does not open at all, from the screen edge, a shortcut or a command: Super+M opens the
  island's panel instead. With the standard bar (a preset without a bar, or **Use its layout too** off) the dashboard
  stays as it was.
- **Super+J** hides and shows whichever bar is up, on the focused screen. Hiding a preset's bar hides its island too, and
  the usual on-screen display and popups come back on that screen.
- **Taskbar settings** (Nexus → Panels → Taskbar) are for the standard bar, except tray pinning, which a preset's bar
  uses too. The preset owns its bar, so there is no editor for it: apply another preset to change it. A few of
  your own settings do reach it (Panels → Preset bar → Your settings): the dead pixel fix, grey tray icons, the short
  date format, the Nerd Font and the default player. Profiles and Export never carry what a preset set. A profile does
  carry **Use its layout too**, which is yours, on or off. A profile saved before that setting was there says nothing
  of it, and applying one leaves the setting as it is.

A preset never changes these, whatever it contains: the weather location, the media player the bar follows (Nexus →
Services → Media → Default player), anything
AI, the apps the shell opens (terminal, browser and the like) and Hyprland options (input, autostart). Those stay
yours. A preset's own list of screens for the bar and its dock's list of apps to ignore are never used, and the bar's
distro button always shows your system's distro icon, never a preset's icon.

**Undo the last preset** (Nexus → Wallpaper & style → Presets, or `tools/preset-import.py --undo`) puts back what
the last preset you applied changed, out of wallpaper, widgets, colours, lock screen wallpaper, avatar and bar, as it was
before that preset (**Use its layout too** stays as you set it), also where you changed it again after it (the widgets go back together). Everything else stays as it
is now: a wallpaper you picked after a preset that brought none, say. Press it again to go one more preset back. Light or
dark stays as it is. A backup made by an older version doesn't say what its preset changed: all of these go back then.
An avatar you set yourself (a `~/.face` that no preset put there) is never lost: before a preset's avatar, an undo or
presets off replaces or removes it, a copy goes to `~/.local/state/caelestia4/own-faces/`.

**Dock pins** are kept per preset. Pin or unpin an app from its right-click menu, on the dock or on the bar's app
icons, and that preset keeps your pins
the next time it is applied, instead of its own. **Reset dock pins** (Panels → Preset bar, or the pin button on an
installed preset's card) brings back the preset's own pins, at once for the preset in use. Uninstalling a preset drops
its kept pins. From a terminal: `tools/preset-import.py --set-pins NAME APP...` sets a preset's pins, and
`tools/preset-import.py --reset-pins NAME` goes back to the preset's own pins from its next apply.

## Lock screen and suspend

The lock screen is hyprlock, run by `scripts/caelestia4/hyprlock-guard.sh`, which starts it again if it dies while the
session is locked. Its output and exits are in `journalctl -t hyprlock -t hyprlock-guard`; after a failure, Hyprland's
log is copied to `~/.local/state/caelestia4/hyprland-lockfail.log`.

The machine suspends after 15 idle minutes by default (Nexus → Power & idle).

**NVIDIA with a monitor that drops off its link on wake** (seen on DisplayPort 2.1): set suspend to "Never".
The monitor comes back, and Hyprland 0.57 disconnects a client that was drawing with NVIDIA's explicit sync at that
moment (`wp_linux_drm_syncobj_surface_v1 error 3: Missing buffer`). The victim varies: hyprlock (the "lock screen
died" screen) or Xwayland (every X11 app, Steam included, until you log out and back in; Hyprland doesn't start
Xwayland again). Locking and turning the screen off are safe: DPMS keeps the DP link up. A manual suspend can still hit
this. DPMS off/on doesn't reproduce it; test with `loginctl lock-session; sleep 2; systemctl suspend`.

If the lock screen died, from a TTY (Ctrl+Alt+F3):

```bash
hyprctl --instance 0 eval 'hl.clear_crashed_lockscreen()'
hyprctl --instance 0 dispatch 'hl.dsp.exec_cmd("hyprlock")'
```

Keep awake (utilities drawer) stops the automatic lock, screen off and suspend, not a manual lock or suspend. It is
turned off again in each new Hyprland session.

## One heavy app at a time

Nexus > Power & idle has two switches for a computer whose graphics card is too small for a game and a local AI model
at once, both off by default:

- **One heavy app at a time**: the first game or local AI job keeps the graphics card, and the next one waits until it
  is free. Nothing is ever closed or stopped by this, a model is unloaded only when you press *Free the model*, and no
  program is frozen while it works. The one that is ever paused is an idle Ollama without a model, during a game (below).
- **Fans at full speed meanwhile** (needs the first): the fans go to full speed after 20 seconds of heavy work and
  back to normal 60 seconds after it ends. A model that is loaded but idle doesn't keep them up.

The row below them says what uses the card, what waits and what the fans do.

**What waits.** Only what is started through the `gpu-turn` command can be held back before it has loaded anything:

```bash
gpu-turn run -- CMD...                 # an AI job, a script, ComfyUI, Blender: waits, with one line in the terminal
gpu-turn run --no-wait -- CMD...       # doesn't wait: says who has the card and exits 75
gpu-turn run --kind game --name "Some game" -- CMD...
gpu-turn status                        # exit 0: free, 1: taken, 2: unknown (--json for a program)
```

A game that waits shows a notice that names what is running, with *Start now*, *Don't start* and, when Ollama or LM
Studio has the card, *Free the model*. Left alone, the game starts by itself when the card is free. While a game has the
card, an Ollama that has no model loaded and nobody connected to it is paused: requests wait and are answered after the
game (*Let Ollama run* in its notice lets it go on at once). Only an Ollama that runs as your own user service
`ollama.service` (`systemctl --user`) is paused. The system service that Arch's package brings is never paused, and
neither is `ollama serve` in a terminal: their requests go through beside the game, with the notice below. A download
(`ollama pull`) that runs when the game starts goes on, and Ollama is paused once it is done; one that you start during
the game waits like any request. A program that keeps a connection to Ollama open all the time keeps it from being
paused. Ollama may listen on any address and port, but *Free the model* only asks the usual one, `127.0.0.1:11434`: with
another (`OLLAMA_HOST`), the notice says that it couldn't.

An AI job doesn't wait for a model that Ollama or LM Studio has loaded, since it may be what asks for it. It does wait
for another AI job, for a game, and behind a game that waits.

While the game fills the screen, the notice about Ollama and *Two heavy apps at once* wait, so that they don't cover it.
They come when it leaves full screen, or when you go to another workspace.

With Do not disturb on, while a sidebar is open, or while a window fills the screen and Nexus > Services > Notifications
> *Show over fullscreen apps* is off, the shell shows no popup for these notices: the game waits all the same, its
notice with the buttons is in the notification list, and the row in Nexus names what waits.

Launchers don't start their games through a command of yours unless you tell them to. These are your settings to make,
with the full path of the command (`/home/YOU` is your home folder):

| Launcher | Where | What to enter |
|---|---|---|
| Steam | each game: Properties > General > Launch options | `/home/YOU/.local/bin/gpu-turn run -- %command%` |
| Steam, a game that already has options such as `SteamOS=1 %command%` | the same | `SteamOS=1 /home/YOU/.local/bin/gpu-turn run -- %command%` |
| Lutris | Preferences > Global options > Command prefix (shown with Advanced on) | `/home/YOU/.local/bin/gpu-turn run --kind game --` |
| Heroic | Settings > Game defaults > Wrapper command, which has two fields | Wrapper: `/home/YOU/.local/bin/gpu-turn`, Arguments: `run --kind game --` |

Steam has no such setting for all games, so it is one per game: the few demanding ones are enough. Heroic takes all of
its Wrapper field as the name of a program, so with the whole command in that one field no game starts at all.

> [!IMPORTANT]
> `~/.local/bin/gpu-turn` must stay where it is for as long as a launch option names it, also with both switches off:
> without the file, Steam can't start that game. `tools/uwsm-setup.sh` installs it and never removes it. With the
> switch off, or when anything of its own fails, it starts the program at once.

**What it cannot hold back.** These start beside what is running, and you get one notice, *Two heavy apps at once*:

- a Steam game without the launch option, and LM Studio's own app;
- a script, ComfyUI or Blender started without `gpu-turn`;
- an Ollama request while another AI job runs (Ollama is only paused for games: an agent's job may itself need it).

There is no notice for a model that Ollama or LM Studio loads beside an AI job started with `gpu-turn`, since the job may
be what asks for it.

Not noticed at all: a model inside a browser tab, work on a second graphics chip that isn't NVIDIA's, and an AI job
started without `gpu-turn` that uses less than 2 GiB of the card's memory. Such a small job neither keeps the card nor
gets a notice, and several of them can still fill the card. A program that gives up quickly while Ollama is paused
shows its own error instead of waiting.

**How it works.** A lock in `$XDG_RUNTIME_DIR/caelestia4/gpu-turn` decides whose turn it is. The watcher
(`caelestia4-gpu-turn.service`, a user unit that the shell starts while the first switch is on and stops when it is off)
looks every 3 seconds at the windows with Hyprland's `game` tag, at what was started with `--kind game` and at what the
NVIDIA driver says about each process, takes the turn for a heavy app that was started without `gpu-turn`, and writes
what it sees to `state.json` there, which the shell reads. The folder is in memory: nothing of it outlives a restart. If
the watcher dies, Ollama goes on and the fans return to normal; `journalctl --user -u caelestia4-gpu-turn` has what it
said.

**The fans** need a small part that runs as root, set up once from the clone:

```bash
sudo tools/fans-full-setup.sh enable     # says what it will do, then installs
sudo tools/fans-full-setup.sh try        # full speed for 15 seconds, each fan before, during and after
tools/fans-full-setup.sh status          # on, outdated or off; needs no root
sudo tools/fans-full-setup.sh disable    # puts the fans back, then removes it
```

Until then the row in Nexus says *Fans: not set up*, and the turns work without it. The root part can do two things:
set fans to full speed and give them back. It has no lower speed in its code and takes no number, path or command from
its caller: an open connection on `/run/caelestia4-fans.sock` (which only your account may open) means full speed, a
closed one means normal, so a crash on either side ends with the fans back to normal. The worst another program of
yours can do with it is noise.

- The graphics card's fans are set through the NVIDIA driver, and only those the card controls by itself.
- The case and processor fans are only touched through a fan driver that knows the board and has its own safety timer
  (`nct6687d` with a board map other than `default`, and a `fan_control_watchdog` file). Without one they are left
  alone and the row says *Fans: only the graphics card's*. Don't steer those fans from CoolerControl at the same time:
  `enable` refuses while CoolerControl gives a fan a profile of its own.

**Coding agents** start heavy jobs with `gpu-turn run --no-wait --`, do other work when it says the card is taken, and
never use *Start now* or `gpu-turn free`: those are yours ([agents.md](agents.md)). Neither switch can be changed by an
agent or by `settings.py`.

## Updating

**Packages:** Nexus > Updates > *Update everything* (or the bar's updates popout) runs
`~/.config/quickshell/ii/scripts/caelestia4/system-update.sh` in a terminal, with no questions besides the password: repo
packages, then AUR
packages, then this repo's Qt packages and the Caelestia plugin if Qt moved to a new minor release. After such a rebuild
it restarts the shell, unless a window is fullscreen, the screen is locked or your clone has local changes, when a
notification tells you to. The terminal closes by itself on success and stays open on a failure; the log is
`~/.local/state/caelestia4/update.log`. Without a password rule it asks for the password once, at the start. For the
repo upgrade with no password, once:

```bash
sudo tools/update-sudo-rule.sh enable
```

The rule names two commands exactly, with no wildcards: `pacman -Syu --noconfirm` (the repo upgrade) and
`pacman -Sy --needed --noconfirm` with the keyrings the update refreshes first (`archlinux-keyring`, `cachyos-keyring`,
when installed), each also as `systemd-run --scope --quiet --collect /usr/bin/pacman …`, which is how the update runs
them. These install only signed packages from the repos in `/etc/pacman.conf`, so nothing under your account can
become root through the rule. Everything else still asks: the update asks for the password right before the AUR step
(yay, paru; not with the AUR update service below on) or a rebuild of this repo's Qt packages, and only when that step
has something to do. Refused, the AUR
packages are left for next time, a rebuild that couldn't install is reported like a failed one, and that run doesn't ask
again.

> [!WARNING]
> *Update everything* skips a safeguard: AUR packages are built and installed without you seeing their build scripts,
> and a malicious one can run code as root. Turn the rule off with `sudo tools/update-sudo-rule.sh disable` or the
> *Repo upgrades without a password* switch in Nexus > Updates. `tools/update-sudo-rule.sh status` says `on (split)`,
> `off`, or `on (pacman-wide, …)` when pacman runs with any arguments: that is close to root for every program under
> your account, as `pacman -U` installs any package. If it names the older rule this tool made, run
> `sudo tools/update-sudo-rule.sh enable` again (or turn the switch off and on) to replace it. If it names another
> sudoers file, neither can change that file: edit it with `sudo visudo -f <file>`. Until then the update works as
> before, asking nothing. When sudo doesn't say (it lists rules only with a password, `Defaults listpw`, or it isn't
> sudo 1.9's format, such as sudo-rs), status says `can't tell (…)` and the update asks for the password at the start;
> `sudo tools/update-sudo-rule.sh status` also says whether the rule file is there, and whether it is the older one.

For AUR updates with no password too, once:

```bash
sudo tools/aur-update-service.sh enable
```

A sudo rule can't do this safely: yay installs what it built with `sudo pacman -U`, and a rule for that lets any program
under your account install a package it made itself, and so become root. Instead the tool adds:
- `caelestia4-aur`, a system account with no login, no password and no sudo, which builds the AUR updates in
  `/var/lib/caelestia4-aur` (through `setpriv`, so a build stays in the unit and stops with it; nothing but its clones
  is kept from one run to the next);
- `caelestia4-aur-update.service`, which runs `/usr/local/lib/caelestia4/aur-update` (a root-owned copy of
  `tools/aur-update/aur-update.sh`) as root: it works out what to update from pacman (foreign packages, less this
  repo's and `IgnorePkg`) and the AUR alone, has it built by that account (bases needing each other in an order that
  works) and installs the installed packages of each build from its own copy of the files (never a `-debug` one). It
  puts missing build dependencies in from the repos and takes the build-only ones out again, but never upgrades an
  installed repo package for a build;
- a polkit rule (`/etc/polkit-1/rules.d/50-caelestia4-aur-update.rules`) letting your account *start* and *stop* that
  unit, from your local, active session, with no password. Nothing else: not edit it, and a unit takes no arguments,
  so it can't be given a package or a file.

The update starts the unit for its AUR step and shows its log (`/var/log/caelestia4/aur-update.log`) as it goes;
closing the terminal stops it. A build that hangs fails after 2 hours, the whole run after 6. A package needing an AUR
package that isn't installed, or a newer version of an installed repo package, is left for next time (or `yay` by
hand): the log and the notification say so. If polkit says no, the update falls back to the AUR helper and the
password, as before.
Build scripts are still not reviewed. `tools/aur-update-service.sh status` says `on`, `off`, `other` when another
account turned it on (polkit lets only that one start it), or `outdated` when it was installed from another version of
this clone: run `enable` again after updating the repo, or press *Update the AUR service* in Nexus > Updates (turning
the switch off and on works too, but removes the build account and its clones first). Rebuilding this repo's own Qt packages still asks for the password:
they are built from a folder your account can write.

Some things still stop the update for you to look at, like a package conflict that would need removing something.

**Passwordless sudo for a while:** for a stretch of work that needs `sudo` often, the shell can turn its password off for
15 minutes, 1 hour, 4 hours or until restart, and it comes back by itself. Set it up once, with Nexus > Updates >
*Set up passwordless sudo* or:

```bash
sudo tools/passwordless-sudo-setup.sh enable
```

That alone changes nothing about your password. It makes the *Passwordless sudo* button appear in the utilities panel's
quick toggles, and the same choices in Nexus > Updates. Pick a time, and the shell's own password window asks for your
password, every time. While it is on, a red icon with the time left is in the bar. A click on it, on the button or on
*Turn off now* in Nexus ends it at once, with no password; so does `qs -c ii ipc call passwordlessSudo disable`. Nothing can turn it on over IPC.

> [!WARNING]
> While it is on, anything running as you gets full control of this computer: every program, script, browser extension
> helper and AI agent under your account can run `sudo` with no question. What one of them changed as root stays after
> it ends: a new account, a service, a replaced file. That includes the time itself: a program can make it last longer,
> with no question. Use the shortest time that will do, and don't turn it on while
> something you don't trust is running.

How it works:
- The helper (`/usr/local/lib/caelestia4/passwordless-sudo`, root's) writes one sudo rule for your account,
  `NOPASSWD: ALL`, in `/run/caelestia4-sudo/rules`. `/run` is in memory, so a restart always ends it.
- With a time, the end is in the rule itself (`NOTAFTER`): sudo stops accepting it then, also when the shell, or the
  timer that removes the file, isn't running. A soft-reboot, which keeps `/run`, ends it too.
- Only an account that may already run everything through sudo can use it: it takes the question away, it gives no
  new rights. Another account of the PC with those rights can use it for itself, with its own password.
- It is for `sudo` only. Password windows of other apps (polkit) still appear, and so do the shell's own.
- Turned on, turned off and ended are in the journal: `journalctl -t caelestia4-passwordless-sudo`.

`tools/passwordless-sudo-setup.sh status` says `on` (set up, whether or not a time is running), `outdated` when it was
installed from another version of this clone (run `enable` again, or press *Update passwordless sudo* in
Nexus > Updates), or `off`. While a time is running, *Update everything* asks for no password either; the switches for
updates without a password keep showing what stays afterwards.

**Updating before shutting down:** with Nexus > Updates > *Update before shutting down* on (off by default; the
`updates.updateBeforePowerOff` key of `~/.config/illogical-impulse/config.json`), every Shutdown and Restart of the shell
installs updates first: Caelestia's session menu, the island's session strip, the launcher's *Shutdown* and *Reboot*,
the lock screen's buttons and *Restart to firmware settings*. Only what needs no password on this computer runs, so it
never asks and never waits: the repo upgrade with the rule above, AUR updates with the AUR update service (or the
older pacman-wide rule), and both of them while passwordless sudo is on. Rebuilds of this repo's packages always wait for *Update everything*, and a new Qt minor
version holds back the whole repo upgrade for the same reason (the shell must be rebuilt against it, with your
password). A terminal shows a 10-second countdown first (Enter: skip the update and shut down now; Esc, or closing the
window: don't shut down), then pacman as it goes, then the computer powers off or restarts, also when the update
failed. With nothing to update it shuts down at once. Below 30 % battery with no charger, or 15 % in any case, it shuts
down without updating. The update runs as a user unit of its own
(`scripts/caelestia4/update-before-power-off.sh`, under `systemd-run --user`), so closing the terminal or restarting
the shell can't stop it half way; a block inhibitor keeps another power-off and the power key from cutting pacman. AUR
builds get an hour, then the service is stopped (while a build runs, never while pacman installs). If the shutdown
itself is refused without a password (another account is logged in), the shell asks for it as it did before. The
log is the same `~/.local/state/caelestia4/update.log`.

With that switch on or off, the shell asks logind first whether the Shutdown or Restart can be done. If it can't, no
update starts, every app stays open and the shell says why. The same goes for a request that is refused later, or whose
password prompt is closed or runs out (after about 25 seconds). If the screen is locked, the shell says it once you
unlock. The button for *Restart to firmware settings* is hidden on a computer that can't do that.

A plain `systemctl poweroff` or `systemctl reboot` in a terminal (or the Hyprland key for it) doesn't go through the
shell. For those, once:

```bash
sudo tools/update-at-shutdown-service.sh enable
```

It adds `caelestia4-update-at-shutdown.service`, started at boot doing nothing; while the computer powers off or
restarts (and only then: not on halt, kexec, soft-reboot or a plain stop of the unit) its stop step runs
`/usr/local/lib/caelestia4/update-at-shutdown` (a root-owned copy of `tools/update-at-shutdown/update-at-shutdown.sh`)
as root, while the network and the filesystems are still up: the databases (offline, it ends there, after 3 minutes at most), the keyrings, the repo upgrade (downloaded first under a
time limit, then installed from the cache with none, so pacman is never killed by it), then AUR updates through the AUR
update service's script when that is installed. It does nothing when the switch is off (the shell keeps a copy of it in
`/var/lib/caelestia4/update-at-shutdown/enabled`: root reads nothing in your home at shutdown), when the shell already
updated for this power-off (its marker in `/run/caelestia4-update-at-shutdown`, which counts for 15 minutes), on low battery, or when pacman's lock
is left behind (never removed, unless its own download had to be killed: look at it yourself), or when `/boot` is mounted
on demand and can't be mounted any more. No new step starts after 50 minutes. Drop-ins for
`poweroff.target` and `reboot.target` raise their job limit from 30 to 90 minutes, as the default would force the
power-off in the middle of a pacman transaction; the side effect is that a hung unit can now delay a power-off that long
(each unit's own stop limit still applies). The unit's own stop limit is 80 minutes, only for a hook that hangs. It also
keeps `/boot`, `/efi` and `/boot/efi` mounted until it is done when they are mount points (enable says which). One that
systemd mounts on demand (no line for it in fstab) stays mounted from then on: a drop-in turns off its idle unmount, as
nothing can be mounted again during a shutdown. The log
is `/var/log/caelestia4/update-at-shutdown.log` (the run before in `.log.1`, and `journalctl -b -1 -u
caelestia4-update-at-shutdown`), and Nexus shows the last result. Two hooks print an error
there when systemd or D-Bus is upgraded (*Enqueuing marked services*, *Reloading system bus configuration*): services can't
be reloaded during a shutdown, and they start new at the next boot anyway. Without the repo rule above, this service is what
installs updates at a shell Shutdown too. `tools/update-at-shutdown-service.sh status` says `on`, `off`, `other`, or
`outdated` (installed from another version of this clone, or not running): run `enable` again, or press *Update the
shutdown service* in Nexus > Updates. Changing `tools/aur-update/aur-update.sh` (as this feature did, for the time limit)
marks the AUR update service `outdated` too: enable it again as well.

**caelestia_4 itself:**

```bash
cd ~/.local/share/caelestia_4   # or your clone
git pull --recurse-submodules
./install.sh
```

It rebuilds the Caelestia plugin and the shell's native module when their source changed (when one doesn't build, it stops
there, and the shell, its modules and the configs stay as they were) and updates the session's env and units (log out and in for
those). With the AUR update service on, it says when the service was installed from an older version: run
`sudo tools/aur-update-service.sh enable` then. XDG autostart was masked for this session by earlier versions, and stays so until you run
`systemctl --user unmask wayland-session-xdg-autostart@hyprland.desktop.target`.

**When a new version of the shell doesn't start,** the last one that worked comes back by itself, so you aren't left
without a bar or a settings window. Once a version has run for 45 seconds the shell keeps a copy of it (its QML and the
two plugins it was built with); if a version that never got that far then ends with an error three times, the copy is put
back, the shell starts from it and a notification says where the new version was kept
(`~/.local/state/caelestia4/shell-guard/failed-<time>`). Settings, packages and the rest of an update stay as they are.
Nexus > Updates > *Return to the last good version* turns this off, and shows when the last good copy was made.

By hand, also from a text console (Ctrl+Alt+F3), for a version that starts but doesn't work right:

```bash
~/.local/lib/caelestia4/shell-guard.sh restore            # the last good version
~/.local/lib/caelestia4/shell-guard.sh restore previous   # the good one before that
systemctl --user restart caelestia4-shell
```

If the last good version doesn't start either, a line of text on the screen says so and names the log. It can't help when
the copy was built for another Qt minor version than the one installed now: then that line says to run the update, which
rebuilds the shell. And it doesn't notice a shell that hangs without ending, one that starts but looks wrong, or one that
crashes later than 10 seconds after its start, which Quickshell starts again by itself. A `~/.config/quickshell/ii` that is a link (to your clone, say) is neither copied nor replaced.

If `git pull` says the histories diverged, one of two things happened:

- You have commits of your own and the repo moved on: `git pull --rebase` as usual.
- Your clone is from before 2026-11-06, when this repo's history was rewritten. It can't fast-forward, and merging would
  bring the old history back, so don't merge. This list shows the commits that are really yours:

  ```bash
  git fetch origin
  git log --cherry-pick --left-only --no-merges --oneline HEAD...origin/main
  ```

  Keep them on a branch, stash any uncommitted edits as the reset drops those too, then move to the new history:

  ```bash
  git branch backup-before-reset
  git stash
  git reset --hard origin/main
  git submodule update --init --recursive
  ./install.sh
  ```

If a pull or update fails asking for a sign-in, GitHub may be limiting anonymous downloads for a while: try again later,
or sign in with `gh auth login`.

Maintainers: Caelestia is merged with `tools/sync-upstreams.sh`. end-4 is a vendored library since 2026-10-27, not an
upstream to merge: `tools/sync-end4.sh` lists its new commits (and open PRs) since `tools/end4-reviewed`, `pick SHA`
applies the chosen ones (changes to files removed here stay removed; one that adds or changes anything under
`.github/`, `tools/`, `packaging/` or `sdata/`, or any executable or link, is left staged and listed until you say yes,
and no hook runs while it picks), `mark` records the review.

To stop personal data reaching a public push: run `tools/git-hooks/install.sh`, and list one regex per line in
`${XDG_CONFIG_HOME:-~/.config}/caelestia4/push-denylist`, never in the repo. The script copies `tools/git-hooks/pre-push`
into the clone's `.git/hooks/` (and unsets a `core.hooksPath` that points into the tree, as these docs once said to set:
hooks run from the tree are whatever the checked-out commit holds, so a PR branch or an upstream pick could run its own
on checkout, or switch the check off). The copy then checks what the remote's tracking refs don't have yet: names,
emails, messages, tags, file names and added lines. It covers this clone only, says in its header what it can't see, and
changes only when the script is run again: do that after reading a change to the hook. Never point `core.hooksPath` at
a folder in the tree.

## Something is wrong

Nexus > System check looks for the known ways this desktop goes wrong: services that failed or are off, a second copy of
the shell, parts built for another Qt version, missing packages and fonts, little disk space, disk errors (btrfs), a
kernel that waits for a restart, `.pacnew` files, settings files with a mistake in them, errors in Hyprland's config, the
keyring and the portals, and crashes of the last 7 days. With [One heavy app at a time](#one-heavy-app-at-a-time) on
it also says when its watcher isn't running, and with the fans' switch on, when their root part isn't set up or is from
another version of the repo. It says what each finding means. It runs when you open the page
(if the last check is older than 10 minutes) or press *Check now*, never by itself, and only looks. What you don't want to
see again goes away with *Ignore*, and comes back under *Ignored*.

Where something can be done from there, the finding has a button for it, and a new check follows and tells whether it
helped. With no password: restart one of the shell's own services or the portals, end a second copy of the shell, install
and turn on the shell's units again (`tools/uwsm-setup.sh`). In a terminal that asks for it: update a helper, install the
fonts, go through the `.pacnew` files (`pacdiff -s`). A settings file with a mistake opens in its editor, and *Open
Plugins* leads to the rebuild, *Open Power & idle* to the two switches. For a missing package, run `./install.sh` again.

When there is no shell to open Nexus in, the same from a terminal or a text console, in English:

```bash
~/.config/quickshell/ii/scripts/caelestia4/system-check.py --text
```

For a bug report, Nexus > About > *Save diagnostics* puts this in its file too, with the commit that is installed. That page
also shows which version runs and leads to the place for reports (*Report a problem*).

## Who owns which file

What `tools/install-main.sh` (and `tools/uwsm-setup.sh`, which it runs) does to your home folder on every install and
update. It first copies `~/.config/quickshell/ii`, `~/.config/hypr`, `~/.config/matugen`, the browsers'
flags files it edits and a `~/.config/uwsm/env-hyprland` that isn't a version of ours to
`~/.local/state/caelestia4/backup-*`; nothing else it changes is backed up.

**Replaced every time** (edits there are lost, and files you add are deleted):

- `~/.config/quickshell/ii/`: the shell, with `caelestia4-install.json` in it: the commit and date that are installed, which
  Nexus > About shows and *Save diagnostics* prints. When the last good version comes back, its own file comes with it.
- `~/.config/hypr/` (`hyprland.lua`, `hyprland/`, `hypridle.conf`, `hyprlock.conf`, `hyprlock/`…), except the files
  listed under "Created when missing" below.
- `~/.config/matugen/`, with its GTK templates taken out.
- `~/.config/uwsm/env-hyprland`, `~/.config/systemd/user/caelestia4-*` and the `*.slice.d` drop-ins next to them.
- `~/.config/caelestia4/repo` (where your clone is), the Caelestia plugin in `~/.local/lib/qt6/qml/Caelestia` and the
  native module in `~/.local/lib/qt6/qml/Caelestia4` (when their source or Qt changed) and end-4's Python venv in
  `~/.local/state/quickshell/.venv` (when its requirements changed).
- `~/.config/hypr/hyprlock/strings.conf` and `layout.conf`, made again from the shell's language and your screens.

**Created when missing, then yours:**

- `~/.config/hypr/custom/` (put your own Hyprland settings and keybinds here; see [Your own
  shortcuts](#your-own-shortcuts)), `monitors.lua`, `workspaces.lua`,
  `hyprland/shellOverrides/main.lua` and `hypridle-timeouts.conf` (both written by Nexus), `hyprland/colors.lua`,
  `hyprlock/colors.conf`, `hyprlock/lockwall.conf` (written by the colour scheme and the lock screen settings).
- `~/.config/{fuzzel,kitty,foot,wlogout}/` (a folder that is missing or empty), `~/.config/xdg-terminals.list`,
  `~/.config/uwsm/env-hyprland.d/*`, `~/.local/share/wayland-sessions/hyprland.desktop`, copies in
  `~/.config/autostart` of the entries a `caelestia4-*` unit replaces (hidden in this session), the configs of the apps
  Caelestia themes (btop, cava, fastfetch, Thunar, nvim, Zen's `userChrome.css`).
  Choosing a terminal in Nexus > Apps puts it first in `xdg-terminals.list` and keeps every other line. If you have a
  `Hyprland-xdg-terminals.list` with a terminal in it, which is read before that one, the choice goes there. The list
  as it was before is beside it, with `.caelestia4.bak` after its name; older copies end in `.~1~`, `.~2~` and so on.
  When the list can't be read, copied or written, nothing changes and Nexus names the file.
  A `wlogout` folder you already had keeps its `layout`. In an older one, log out, shutdown and reboot close every app first
  (and log out ends every Hyprland of your account). To get the new one, copy `dots/.config/wlogout/layout` over it.
- `~/.config/caelestia/shell.json` and `cli.json`, `~/.config/illogical-impulse/config.json`,
  `~/.local/share/icons/illogical-impulse.svg`.

**Kept, with a line or a key added once when it's missing** (nothing you set is changed, except the old defaults
named here):

- `~/.config/hypr/custom/env.lua` gets `QML_IMPORT_PATH`, and `custom/general.lua` your keyboard layout from
  `localectl` (only when it isn't plain US and the file sets no `kb_layout`). Lines an older version wrote to
  `env.lua` are taken out again. `custom/keybinds.lua` is never written after it was created.
- `~/.config/hypr/custom/scripts/__restore_video_wallpaper.sh` (written by the wallpaper switcher, run at each login):
  the line of an older version that stopped every program with "mpvpaper" in its command line is replaced by one that
  stops only the shell's own players.
- `hyprlock/colors.conf` gets the colour variables an older version lacks.
- `~/.config/xdg-desktop-portal/hyprland-portals.conf` gets the portals it doesn't name; the old KDE defaults are moved
  to Wormhole / none. Its `RemoteDesktop` line is changed at every run, see below.
- `~/.config/hyprland-mimeapps.list` (an old `inode/directory=thunar.desktop` is replaced), Zen's `user.js`.
- The browsers' `*-flags.conf` get gnome-keyring when they name no key store, on an account without a KWallet. Then each
  other app with a key of its own and no store yet (`tools/keyring-switch.py set gnome --all --unset-only`) gets it, unless
  its key is or may be in a KWallet: a line in its flags file
  (`obsidian/user-flags.conf`…) or `argv.json` (VS Code family), or else a copy of its desktop entry in
  `~/.local/share/applications`; your own entries in `~/.local/share/applications` and `~/.config/autostart` that start
  the app get the flag too.
- `~/.config/btop/btop.conf` gets the GPU pane, only while it still shows btop's default boxes.
- `shell.json`: the monospace font, the file manager and the log out / hibernate commands, when unset (the file manager
  also when it's Atlas and Atlas isn't installed). `cli.json`: GTK / Qt theming and the Breeze icons, when no icon
  theme is set. `config.json`: the task manager, when it's still Plasma's System Monitor.

**Changed every time, although you may have set it:**

- micro's `colorscheme` in `~/.config/micro/settings.json` is set to `simple` (when micro is installed).
- spicetify's `current_theme` and `color_scheme` are set to `caelestia`, and the Caelestia extension is installed again
  in Cursor, VS Code and VSCodium (when they are installed).
- The colour files: `~/.config/gtk-3.0/thunar.css` (and its import line in `gtk.css`), and without caelestia-cli
  `~/.config/btop/themes/caelestia.theme`, `~/.config/zed/themes/caelestia.json` and
  `~/.config/spicetify/Themes/caelestia/color.ini`. Each colour change writes them too.
- `~/.config/systemd/user/*.wants/` links of the `caelestia4-*` units (`systemctl --user reenable`).
- `org.freedesktop.impl.portal.RemoteDesktop` in `~/.config/xdg-desktop-portal/hyprland-portals.conf`: `none` becomes
  `hypr-kdeconnect` while `/usr/share/xdg-desktop-portal/portals/hypr-kdeconnect.portal` exists, and `hypr-kdeconnect`
  becomes `none` when it's gone. Any other value is left alone.

**Never touched:** `~/.config/caelestia/monitors/*/shell.json` (per-screen settings), `~/.config/caelestia4/` other than
`repo` (your `push-denylist`; an old `shared-desktop` marker is removed), the Nexus profiles in
`~/.local/share/caelestia4/profiles` and your wallpapers.
Outside your home, `./install.sh` installs packages (and, after asking, `yay-bin` and the packages that replace
conflicting ones such as PulseAudio), enables and starts NetworkManager and Bluetooth, puts fonts in
`/usr/local/share/fonts/caelestia4` and, if you agree, sets up greetd; the sudo rule for updates (the repo upgrade and its keyrings,
nothing else) is only made by `tools/update-sudo-rule.sh`, passwordless sudo for a while by `tools/passwordless-sudo-setup.sh`, the AUR update service by `tools/aur-update-service.sh`, and the shutdown service by `tools/update-at-shutdown-service.sh`. The full list is under [System-wide (sudo)](#system-wide-sudo).

### Settings kept in both files

The shell reads two settings files: Caelestia's `~/.config/caelestia/shell.json` and end-4's
`~/.config/illogical-impulse/config.json`. A few settings exist in both. Nexus shows the Caelestia one, and the running
shell copies it into end-4's (`end4Wanted` in `modules/caelestia/ServiceLoader.qml`) when it starts, when the value
changes and when `config.json` is loaded again. The copy is one way: change these in Nexus or in `shell.json`, since an
edit of the end-4 key alone is put back. The language is the exception: a `language.ui` changed by hand is taken over into
`general.language` (`language.synced` is the shell's own note of the last copy; leave it alone).

| `shell.json` (Caelestia) | `config.json` (end-4) |
|---|---|
| `general.language` (`en_US`, `vi_VN`, `ja_JP`, `ko_KR`, `zh_CN`, `zh_TW`; empty: the system's) | `language.ui` (empty is `auto`) |
| `appearance.transparency.enabled` | `appearance.transparency.enable` |
| `appearance.font.mono.family` | `appearance.fonts.monospace` (an empty family isn't copied) |
| `services.weatherLocation` | `bar.weather.city` |
| `services.weatherUnits` | `bar.weather.useUSCS` (true for Fahrenheit) |
| `services.clockFormat` | `time.format` (`h:mm AP` or `hh:mm`) |

Only the global `shell.json` is copied, not a screen's file. `tools/nexus-coverage.py --check-mirrors` (run by
`tools/ci-lint.sh`) checks that every such pair is in `end4Wanted` and that `nexus/registry/ignored.json` names the
Caelestia key it follows, and that no Nexus row, registry `mirrors` entry or direct write (`Config.options.<path> =`,
`setNestedValue("<path>", …)`) sets the end-4 key alone. A write with a key built at run time (the AI chat's
`set_shell_config` tool) isn't checked; the next sync puts it back.

### Your own shortcuts

They go in `~/.config/hypr/custom/keybinds.lua`, a file no update touches. One on the keys of a default takes the
default's place (`hyprland/userbinds.lua`); the order, the case and the names of the keys don't matter:

```lua
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd("my-screenshot"), { description = "Mine: Screenshot" })
```

- To run beside the default, as both did before 25 December 2026, add `keep_default = true` to the options.
- Everything the defaults do on those keys goes, in that submap: a default is often two binds, the shell's and one for
  when the shell doesn't run. That goes for the panic key (Super+Shift+Esc) too.
- Two binds of your own on the same keys both run. A bind for certain devices only (`device`), one that only listens
  beside others (`transparent`), and one Hyprland finds a mistake in, leave the default where it is. `ignore_mods` alone
  doesn't.
- Super by itself is a default too (the launcher): a bind of yours on `SUPER_L` takes it away, unless it says
  `transparent` or `keep_default`.
- A default you moved in Nexus > Hyprland > Keyboard shortcuts stays on its new keys. When those are yours as well, both
  run and Nexus says so.
- Nexus lists yours in place of the default and says which one it was. Changing yours there doesn't bring the default
  back; removing the line from your file does.

## Undo: everything it changes

What `./install.sh` changes outside the clone, which script does it, and how to take it back. Other desktops on this
account keep working: log into them as usual. What they see of this setup is under
[Shared with your other desktops](#shared-with-your-other-desktops).

### System-wide (sudo)

- **Packages** (`install.sh` steps 2, 5, 6): a full `pacman -Syu` with `base-devel` and `git`; end-4's
  `illogical-impulse-*` metapackages and this repo's `caelestia4-*` packages, installed explicitly; their dependencies
  from the repos and the AUR, installed as dependencies. Undo: remove what the installer noted as new in
  `~/.local/state/caelestia4/packages-installed`. Packages with the same names that were there before (end-4's dots
  install `illogical-impulse-*` too) are not on that list.

  1. Look at the list: `cat ~/.local/state/caelestia4/packages-installed`.
  2. Remove what is on it, and then the list:
     `sudo pacman -Rs $(cat ~/.local/state/caelestia4/packages-installed) && rm ~/.local/state/caelestia4/packages-installed`.
     pacman shows everything it would remove, with the dependencies nothing else needs, and asks first. When it doesn't
     find a name you have removed yourself since, it removes nothing: take that name out of the file and run it again.
     An old list would name what another setup installs under these names later, so don't keep it.

  An installer from before January 2027 kept no list, and a later run only adds what it installs new itself. Without a
  whole list, `grep -E 'installed (illogical-impulse|caelestia4)-' /var/log/pacman.log` shows when each package first came:
  the ones from before your first `./install.sh` (its logs, `~/.local/state/caelestia4/install-*.log`, have the date) were
  there already. Remove the others by name: `sudo pacman -Rs NAME...`.

  `base-devel` and `git` were installed explicitly, so they stay: remove them by hand if you didn't have them.
- **Packages it replaced**, after asking (step 4): another Quickshell or caelestia-cli build, PulseAudio and its
  modules, what the AUR packages conflict with (`darkly`, `yq`…). Undo: install them again; pacman doesn't keep them.
- **`yay-bin`**, only with no AUR helper and after asking (step 3). Undo: `sudo pacman -Rs yay-bin`.
- **A pacman hook**, `/usr/share/libalpm/hooks/quickshell-check.hook`: after a Qt update it asks Quickshell whether it
  still matches. It comes with `caelestia4-quickshell` (`packaging/caelestia4-quickshell/PKGBUILD`) and goes with it.
- **A udev rule**, `/usr/lib/udev/rules.d/70-caelestia4-uinput.rules`: whoever is logged in at this PC may use
  `/dev/uinput`, which `ydotool` needs (the on-screen keyboard, pasting from the clipboard history). Any program of that
  account can then act as a keyboard and mouse. It comes with `illogical-impulse-caelestia4` and goes with it.
- **System services** (step 7): `NetworkManager` and `bluetooth` enabled and started when they weren't already;
  NetworkManager not when another network service is enabled. Undo, only for a service that was off before (the
  install log, `~/.local/state/caelestia4/install-*.log`, shows whether step 7 ran `systemctl enable`):
  `sudo systemctl disable --now NetworkManager` or `bluetooth`.
- **Fonts** (`tools/fonts-install.sh`, step 8): `/usr/local/share/fonts/caelestia4/`; it removes the per-user copy
  older versions put in `~/.local/share/fonts/caelestia4`. Undo:
  `sudo rm -r /usr/local/share/fonts/caelestia4 && sudo fc-cache -f`.
- **Login screen**, only when none is set up and you agree (step 10, `tools/greetd-setup.sh`): `greetd` and
  `greetd-regreet` installed, `greetd.service` enabled; `/etc/greetd/config.toml`, `hyprland.lua`, `regreet.toml`,
  `regreet.css` and `background.*` (a copy of your wallpaper); `/etc/pam.d/greetd` with `pam_gnome_keyring`.
  greetd's own PAM file is kept as `/etc/pam.d/greetd.caelestia4-orig`, a config.toml from another setup as
  `/etc/greetd/config.toml.caelestia4-orig`. Any other of these files that is there already and differs from the new one
  (another setup's, ours after you edited it, or ours from before a new wallpaper or new colours) is copied to `/etc/greetd/caelestia4-backup-<time>/` first, at each run
  that changes one; when a copy can't be made, nothing is replaced. These folders are never removed by the script: delete
  the ones you don't need. Undo: `sudo systemctl disable greetd` and enable your other login manager,
  `sudo mv /etc/pam.d/greetd.caelestia4-orig /etc/pam.d/greetd`, delete those files in `/etc/greetd` (or move the
  `.caelestia4-orig` config and the copies of your own files back), then `sudo pacman -Rs greetd-regreet greetd`.

- **The plain "Hyprland" session**, hidden from the login screen when you agree (step 10, `tools/plain-session.sh hide`):
  a `NoExtract` line in `/etc/pacman.conf`, and `/usr/share/wayland-sessions/hyprland.desktop` removed. Another account
  that uses Hyprland (uwsm-managed) needs `tools/uwsm-setup.sh` of its own then, so with several accounts the default is
  no; a no is remembered. Undo: `tools/plain-session.sh show`, before you remove the packages or your own
  `~/.local/share/wayland-sessions/hyprland.desktop`: with both entries gone, uwsm has no Hyprland to start.

It adds you to no group and changes no sudoers file, boot loader or other line of `/etc/pacman.conf`: only the opt-ins
under [Only when you run them](#only-when-you-run-them) do.

### Your account (no sudo)

`tools/install-main.sh` copies what it replaces to `~/.local/state/caelestia4/backup-<time>/` first. Files it only
creates when missing, or sets a few keys in, aren't copied there.

- **Configs replaced** (backed up): `~/.config/quickshell/ii`, `~/.config/hypr` (not `custom/`, `monitors.lua`,
  `workspaces.lua` or the files the shell writes there), `~/.config/matugen`. The keyboard layout from `localectl` and
  `QML_IMPORT_PATH` are added to `~/.config/hypr/custom/` once. Undo: restore the backup, or delete them.

  When one of these three folders is a link (Stow, or an `ln -s` of your own), the install stops before it changes
  anything: going on would delete the files behind the link. Take the link away (`rm ~/.config/hypr`, without a slash at
  the end, or `stow -D hypr`): the files stay where they are, and the next run makes a real folder. `~/.config` or
  `~/.config/quickshell` as a link is fine, and so are links inside `~/.config/hypr`: `custom` stays the link it is (the
  lines added to its files are written through it, after a copy of them went to the backup), and so do `custom/env.lua`,
  `custom/general.lua` and `xdph.conf` when they are links themselves, as does
  `~/.config/xdg-desktop-portal/hyprland-portals.conf`: the file behind the link is edited, after a copy of it went to the
  backup. Any other link is replaced by our file, and what it led to isn't touched. When `custom` or `~/.config/quickshell` leads to a folder that isn't there,
  the install stops as well: bring the folder back, or take the link away to get a new one.
- **Configs created when missing, a few keys set in existing ones**: `~/.config/illogical-impulse/config.json`,
  `~/.config/caelestia/shell.json` (session menu commands, the file manager, a monospace font) and `cli.json` (GTK and
  Qt theming on); the fuzzel, kitty, foot and wlogout configs. Undo: delete a file only if the install created it
  (you had none before). In one you already had, take out only the keys it set: `session.commands.logout` and
  `hibernate`, `general.apps.explorer` and `appearance.font.mono.family` in `shell.json`; `theme.enableGtk`,
  `enableQt`, `iconThemeDark` and `iconThemeLight` in `cli.json`; and in `config.json` set `apps.taskManager` back to
  `plasma-systemmonitor --page-name Processes`. The fuzzel, kitty, foot and wlogout configs you already had were
  never changed: leave them.
- **App themes** (`modules/caelestia/utils/scripts/apptheme.py setup`). Created when missing: `btop.conf`, fastfetch,
  cava, Zen's `userChrome.css`, Thunar's `uca.xml` and `thunar-volman.xml`, an nvim colorscheme (and an `init.lua`
  when there's no nvim config), spicetify's `user.css`. Set or rewritten each run: the GPU pane in a `btop.conf` that
  still has the old default boxes, a Zen `user.js` pref, micro's colorscheme (`simple`), spicetify's `current_theme`
  and `color_scheme`; the Caelestia extension installed in VS Code / Cursor / VSCodium. Rewritten at every colour
  change too: `~/.config/btop/themes/caelestia.theme`, `~/.config/zed/themes/caelestia.json`,
  `~/.config/gtk-3.0/thunar.css`, Zen's `chrome/caelestia.css`, spicetify's `Themes/caelestia/color.ini` and
  `~/.local/state/caelestia/scheme.json`. Undo: delete the files, uninstall the extension, set the btop, micro and
  spicetify options back.
- **Qt colours**: caelestia-cli writes `~/.config/qtengine/caelestia.colors` and `config.json` at each colour change, and
  `tools/install-main.sh` its default ones when there are none yet
  (`"enableQt"` in `cli.json`). Only a session with `QT_QPA_PLATFORMTHEME=qtengine` reads them. Undo: delete the
  folder.
- **Portals**: `~/.config/xdg-desktop-portal/hyprland-portals.conf`, created when missing (Open / Save dialogs from
  Wormhole, then GTK; the Secret portal on gnome-keyring). In an existing file, a `kde` FileChooser becomes
  `wormhole;gtk`, the KDE-only interfaces become `none` and missing keys are added. At every install and update,
  `RemoteDesktop = none` becomes `hypr-kdeconnect` while hypr-kdeconnect's `.portal` file is installed, and goes back
  to `none` when it isn't. Only a Hyprland session reads it. Undo: delete it, or edit those lines back (the next install
  or update sets `RemoteDesktop` again; any value other than `none` or `hypr-kdeconnect` stays).
- **Screen-share picker**: `~/.config/hypr/xdph.conf`, created when missing, points xdg-desktop-portal-hyprland's
  `custom_picker_binary` at `scripts/caelestia4/share-picker.py`, so the "share your screen" choice is the shell's
  (XDPH's own picker when the shell isn't running), and sets `allow_token_by_default`, so "Remember this choice" starts
  ticked: Chromium-based browsers ask twice for one share (their dialog, then the capture) and without a restore token
  the second asks again. Untick it in the picker for a one-off share. A file an earlier version wrote gets the token
  line; any other existing file is kept. Undo: delete it, or that block, and
  `systemctl --user restart xdg-desktop-portal-hyprland`.
- **File associations**: `~/.config/hyprland-mimeapps.list` gets folders opening in Atlas (then Thunar), merged with
  your entries. Only a Hyprland session reads it. Undo: delete that line.
- **"Set as wallpaper" in the file manager**: `~/.local/share/atlas/actions/caelestia4-wallpaper.desktop` adds it to
  Atlas' right-click menu on pictures and videos, in the shell's language (`scripts/caelestia4/atlas-actions.sh`; the
  shell writes the file again when the language changes). Atlas' Preferences > Context Menu > Secondary Code Editor
  hides it together with the other added entries. Undo: empty the file; one that's deleted comes back at the next install.
  Thunar gets the same action only with a new `uca.xml`: a file you already have stays as it is, so add it there
  yourself (Edit > Configure custom actions; the command is
  `~/.config/quickshell/ii/scripts/caelestia4/set-wallpaper.sh %f`).
- **The uwsm session** (`tools/uwsm-setup.sh`):
  - `~/.config/uwsm/env-hyprland` (replaced each run; one that isn't a version of ours is backed up first: put your own
    lines in a `.sh` file in `env-hyprland.d/`, which is kept) and `~/.config/uwsm/env-hyprland.d/caelestia4-local.sh` (kept
    once there);
  - user units in `~/.config/systemd/user/`: `caelestia4-shell`, `caelestia4-sni-watcher`,
    `caelestia4-cliphist@text`, `caelestia4-cliphist@image`, `caelestia4-geoclue-agent`, and when the app is installed
    `caelestia4-clip-persist` (`wl-clip-persist`), `caelestia4-fcitx5`, `caelestia4-easyeffects`, `caelestia4-kdeconnectd`, `caelestia4-kdeconnect-indicator`; enabled
    for `graphical-session.target` but started only in this session (`ConditionEnvironment=CAELESTIA4_UWSM=1`); and
    the drop-in `app-graphical.slice.d/caelestia4-oomd.conf`;
  - `~/.local/lib/caelestia4/shell-guard.sh`, which `caelestia4-shell` runs before each start and after each end (the
    return to the last good version, see Updating);
  - `~/.local/bin/gpu-turn` and the unit `caelestia4-gpu-turn` (copied, not enabled: the shell starts it while
    [One heavy app at a time](#one-heavy-app-at-a-time) is on). A `gpu-turn` of another program is left as it is;
  - `~/.local/share/wayland-sessions/hyprland.desktop`, the entry `uwsm start hyprland.desktop` reads;
  - `~/.config/xdg-terminals.list`, when missing;
  - copies of the fcitx5, KDE Connect and GeoClue autostart entries in `~/.config/autostart/` with
    `NotShowIn=Hyprland`, when that unit is enabled and you had no copy.

  Undo: `systemctl --user disable caelestia4-shell caelestia4-sni-watcher caelestia4-cliphist@text caelestia4-cliphist@image caelestia4-geoclue-agent caelestia4-clip-persist caelestia4-fcitx5 caelestia4-easyeffects caelestia4-kdeconnectd caelestia4-kdeconnect-indicator`,
  delete `env-hyprland`, the units, the drop-in and `~/.local/lib/caelestia4`, then `systemctl --user daemon-reload`.
  Delete `~/.local/bin/gpu-turn` only after taking it out of every Steam launch option and out of Lutris' and Heroic's
  settings: a game whose launch option names a missing file doesn't start. `caelestia4-local.sh`,
  `hyprland.desktop`, `xdg-terminals.list` and the autostart copies are only written when missing: delete them only if
  you had none before.
- **Built or fetched for you**: the Caelestia QML plugin in `~/.local/lib/qt6/qml/Caelestia`
  (`tools/build-caelestia-plugin.sh`) and our native module in `~/.local/lib/qt6/qml/Caelestia4`
  (`tools/build-caelestia4-native.sh`); end-4's Python venv in `~/.local/state/quickshell/.venv` (uv may download
  Python 3.12 into `~/.local/share/uv`); the PGP keys the AUR sources are signed with, in your gpg keyring (step 5 names
  each one). Undo: delete the folders, `gpg --delete-keys KEYID`.
- **State and logs**: `~/.config/caelestia4/` (`repo`: the clone's path; `push-denylist` if you made one),
  `~/.local/state/caelestia4/` (install and update logs, backups; in `shell-guard`, at most two good versions of the
  shell and two that failed, about 45 MB each, which take next to nothing extra on btrfs), `~/.local/state/caelestia`, `~/.cache/caelestia`,
  `~/.local/state/quickshell/user/` (to-dos, notes, chats, and the calendar's events in `calendar-events.json`; one that
  can't be read is kept beside it as `calendar-events.json.broken-<time>`),
  `~/.local/share/icons/illogical-impulse.svg`; the clone itself in `~/.local/share/caelestia_4` (or `$C4_DIR`) after
  the one-line install. With `XDG_STATE_HOME` elsewhere, `~/.local/state/quickshell` and `~/.local/state/caelestia`
  become links to it. Undo: delete them (the icon only if you had none before: it isn't replaced).

- **Only if you ask for it**: Nexus > Wallpaper & style > Desktop > Clock > Clock behind the subject needs a model to
  find the person or object in a wallpaper. The switch asks before it downloads it (4.6 MB, from the rembg project's
  release on GitHub, checked against a known hash) to `~/.local/share/caelestia4/models/u2netp.onnx`. The masks it makes
  are in `~/.cache/caelestia4/subject`, for the 40 wallpapers shown last. The pictures never leave the computer. Undo:
  "Delete the model" on that page removes all of it.

### Shared with your other desktops

- **Which key store each browser and Electron app uses** (`tools/install-main.sh`, `tools/keyring-switch.py`, at every
  install and update):
  - On an account with a KWallet, whatever the wallet is called (`~/.local/share/kwalletd/*.kwl`), or with one that keeps
    its entries in another keyring (`[KSecretD] Enabled=false` in `~/.config/kwalletrc`), the two steps for the flags
    files below are skipped: none is created or changed.
  - `~/.config/chrome-flags.conf`, `code-flags.conf` and `thorium-flags.conf` are copied whole when missing. Besides
    `--password-store=gnome-libsecret` they carry flags that have nothing to do with the key store (Wayland, GTK 4,
    `--ignore-gpu-blocklist`, touchpad history and IME features) and no mark. Undo: delete the file if you had none
    before (a created one is the same as `dots/.config/<name>-flags.conf` in the clone).
  - `chromium-`, `brave-` and `brave-origin-flags.conf` get a `--password-store=gnome-libsecret` line, marked
    `caelestia4 (tools/keyring-switch.py)`, when they name no store; a missing one is created, even for a browser
    that isn't installed.
  - Then, for each other app with a key and no store set: its `~/<data folder>/argv.json`, its
    launcher's flags file, or a copy of its desktop entry in `~/.local/share/applications`, or
    `~/.config/python_keyring/keyringrc.cfg`. Your own entries in `~/.local/share/applications` and
    `~/.config/autostart` that start such an app directly (web apps, autostart) get the flag in their Exec line,
    edited in place and not backed up. These are marked the same way. On an account with a KWallet, an app is left alone,
    and named, when its key (or the one Electron apps share there) is in KWallet, and every app is when no wallet can be
    asked or one is closed, as a closed one may not say what it holds. Apps that read the same file (VSCodium and Code -
    OSS share an `argv.json`) are left alone together. Open the wallet and run the install again, or
    decide for one app: `tools/keyring-switch.sh set gnome|kwallet APP`.

  Undo: `tools/keyring-switch.sh set kwallet --all` moves the apps to KWallet with their keys. Deleting a marked line
  alone puts the app on its desktop's default store, which may not have its key.
- **GTK**: at every colour change the GTK theme (`adw-gtk3` or `adw-gtk3-dark`) and colour scheme are set in dconf,
  which GNOME, Plasma's GTK apps and others read: by caelestia-cli with `"enableGtk": true` in
  `~/.config/caelestia/cli.json`, otherwise by `scripts/colors/switchwall.sh` itself. With `enableGtk`, caelestia-cli
  also writes `gtk.css` in `~/.config/gtk-3.0` and `gtk-4.0`; `apptheme.py` adds Thunar's import to
  `gtk-3.0/gtk.css`. Undo, once you stop using this session: delete those `gtk.css` files,
  `gsettings reset org.gnome.desktop.interface gtk-theme` and `color-scheme`. Setting `enableGtk` to `false` only
  stops the `gtk.css` files.

### Only when you run them

- `sudo tools/update-sudo-rule.sh enable` (or the *Repo upgrades without a password* switch in Nexus > Updates, which
  runs it): `/etc/sudoers.d/zz-caelestia4-update`, the repo upgrade and the keyrings with no password (the commands
  are under [Updating](#updating)). Running it again replaces the file, an older pacman-wide one too. Undo:
  `sudo tools/update-sudo-rule.sh disable`, or the same switch; `tools/update-sudo-rule.sh status` then says `off`,
  unless another sudoers rule still allows it.
- `sudo tools/aur-update-service.sh enable` (or the *AUR updates without a password* switch in Nexus > Updates):
  the `caelestia4-aur` system account (`/etc/sysusers.d/caelestia4-aur.conf`, home `/var/lib/caelestia4-aur`),
  `/usr/local/lib/caelestia4/aur-update`, `/etc/systemd/system/caelestia4-aur-update.service`, the polkit rule
  `/etc/polkit-1/rules.d/50-caelestia4-aur-update.rules` and, once it ran, `/var/log/caelestia4/aur-update.log`
  (details under [Updating](#updating)). Undo: `sudo tools/aur-update-service.sh disable`, or the same switch, which
  removes all of them and the account. Turn it off before deleting the clone: the tool is in it. Without the clone:
  `sudo systemctl stop caelestia4-aur-update`, then remove the files above, `sudo systemctl daemon-reload` and
  `sudo userdel caelestia4-aur`.
- `sudo tools/update-at-shutdown-service.sh enable` (or *Install the shutdown service* in Nexus > Updates):
  `/etc/systemd/system/caelestia4-update-at-shutdown.service` (enabled and started),
  `/etc/systemd/system/poweroff.target.d/50-caelestia4-update.conf` and `reboot.target.d/50-caelestia4-update.conf`,
  `50-caelestia4-update.conf` in `/etc/systemd/system/efi.automount.d` (or `boot.automount.d`, `boot-efi.automount.d`) when
  that partition is mounted on demand,
  `/etc/tmpfiles.d/caelestia4-update-at-shutdown.conf` (and `/run/caelestia4-update-at-shutdown`),
  `/usr/local/lib/caelestia4/update-at-shutdown`, `update-sudo-state.sh` and `update-at-shutdown.stamp` there,
  `/var/lib/caelestia4/update-at-shutdown` (your account's) and, once it ran, `/var/log/caelestia4/update-at-shutdown.log`,
  `.log.1` and `.last` (details under [Updating](#updating)). Undo: `sudo tools/update-at-shutdown-service.sh disable`,
  or *Remove the shutdown service* in Nexus > Updates (shown with the switch off), which removes all of them. Without
  the clone: `sudo systemctl disable --now caelestia4-update-at-shutdown`, remove the files above, then
  `sudo systemctl daemon-reload`.
- `sudo tools/passwordless-sudo-setup.sh enable` (or *Set up passwordless sudo* in Nexus > Updates):
  `/usr/local/lib/caelestia4/passwordless-sudo` and `passwordless-sudo.stamp` there,
  `/etc/sudoers.d/zz-caelestia4-passwordless` (it only includes `/run/caelestia4-sudo/rules`, empty until you turn it on),
  `/etc/tmpfiles.d/caelestia4-passwordless-sudo.conf` (and `/run/caelestia4-sudo`) and the polkit action
  `/etc/polkit-1/actions/org.caelestia4.passwordless-sudo.policy` (details under [Updating](#updating)). Undo:
  `sudo tools/passwordless-sudo-setup.sh disable`, or *Remove passwordless sudo* in Nexus > Updates, which ends it if it
  is on and removes all of them. Without the clone: remove `/etc/sudoers.d/zz-caelestia4-passwordless` first, then the
  other files above and `/run/caelestia4-sudo`. What programs changed with sudo while it was on is not undone by this.
- `sudo tools/fans-full-setup.sh enable` ([One heavy app at a time](#one-heavy-app-at-a-time)):
  `/usr/local/lib/caelestia4/fans-full` and `fans-full.stamp` there, and the units
  `/etc/systemd/system/caelestia4-fans.socket` (enabled; it makes `/run/caelestia4-fans.sock`) and
  `caelestia4-fans.service` (runs only while the fans are up). Undo: `sudo tools/fans-full-setup.sh disable`, which
  puts the fans back to normal first and removes all of them.
- `~/.config/quickshell/ii/scripts/caelestia4/agent-setup.py enable` ([agents.md](agents.md)), for coding agents: the
  links `~/.agents/skills/caelestia4` and, when `~/.claude` exists, `~/.claude/skills/caelestia4` to the skill in
  `~/.config/quickshell/ii/agents/skills/caelestia4`, and a block between `<!-- caelestia4:begin … -->` and
  `<!-- caelestia4:end -->` at the end of `~/.agents/AGENTS.md`, `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md` (the
  last two only when their folder exists). No sudo. Each existing file is copied to
  `~/.local/state/caelestia4/backup-*` before its first change, and something else already at a link's path is left
  alone. Undo: `~/.config/quickshell/ii/scripts/caelestia4/agent-setup.py disable`, which takes out the block, a
  file this leaves empty, its own links, and `~/.agents/skills`, `~/.claude/skills` and `~/.agents` when it took
  something out of them and they are left empty; `status` then says `off`. `disable` makes a backup folder of its
  own first, and the backup folders are kept: delete `~/.local/state/caelestia4/backup-*` yourself. The tool is in
  the installed shell, so it works without the clone. With the shell's folder gone too: delete the two links and,
  in the three files, the lines from the begin to the end comment.
- Brave's frame colour ([step 3](#3-one-time-choices-after-the-first-login)): you create
  `/etc/brave/policies/managed`, then `apptheme.py` writes `caelestia.json` in it. Undo:
  `sudo rm /etc/brave/policies/managed/caelestia.json && sudo rmdir /etc/brave/policies/managed` (`rmdir` keeps a
  folder that holds other policies).
- `system/udev/99-caelestia4-dgpu.rules`, copied to `/etc/udev/rules.d/` by hand (its header says how). Undo: delete
  it, `sudo udevadm control --reload`.
- `tools/keyring-switch.sh prepare` / `finish`: KWallet's Secret Service off (`kwalletrc`), gnome-keyring's socket
  unmasked and enabled, the Secret portal on gnome-keyring, every KWallet entry copied to the login keyring, every app
  moved, `XDG_CURRENT_DESKTOP=Hyprland` in your `caelestia4-local.sh`. KWallet keeps everything. Undo:
  `kwriteconfig6 --file kwalletrc --group org.freedesktop.secrets --key apiEnabled true`,
  `tools/keyring-switch.sh set kwallet --all`, `systemctl --user disable --now gnome-keyring-daemon.socket` (and
  `systemctl --user mask gnome-keyring-daemon.socket gnome-keyring-daemon.service` if they were masked before),
  `org.freedesktop.impl.portal.Secret = kwallet` in `hyprland-portals.conf`, and `XDG_CURRENT_DESKTOP=Hyprland:KDE`
  back in `caelestia4-local.sh`. The login screen's PAM (`pam_gnome_keyring` in `/etc/pam.d/greetd`) still starts
  gnome-keyring at each login, so it serves `org.freedesktop.secrets` first and gh, Zed, the shell's API keys and
  Flatpak apps stay on it until that line is taken out (root). Only the apps `set kwallet` moved use KWallet without
  that.
- `./setup install-setups`, end-4's step, which `./install.sh` doesn't run: adds you to the `video`, `i2c` (created)
  and `input` groups, writes `/etc/modules-load.d/i2c-dev.conf`, enables the `ydotool` user unit and `bluetooth`, sets
  the GNOME font and colour scheme with gsettings and Darkly in `~/.config/kdeglobals`. Undo:
  `sudo gpasswd -d "$USER" input` (and `i2c`, `video`), `sudo rm /etc/modules-load.d/i2c-dev.conf`,
  `systemctl --user disable --now ydotool`, `sudo systemctl disable --now bluetooth` (if it was off before),
  `gsettings reset org.gnome.desktop.interface font-name`, `gsettings reset org.gnome.desktop.interface color-scheme`
  and `kwriteconfig6 --file kdeglobals --group KDE --key widgetStyle --delete` (or set your old style).

No script installs the rest of `dots-extra/` (emacs, fcitx5, fontsets, swaylock, an ollama unit).

## Without Plasma

What Plasma provided, and what does it here:

| Plasma had | Here |
|---|---|
| Login screen (plasmalogin) | greetd + ReGreet in a Hyprland of its own: `tools/greetd-setup.sh` (re-run it to refresh its colours / wallpaper), or the login screen you already have |
| KWallet (Secret Service, unlocked at login) | gnome-keyring, unlocked by the login screen's PAM; `tools/keyring-switch.sh` moves an existing KWallet's keys, and puts each browser / Electron app on KWallet or gnome-keyring |
| Tray registry (kded6) | `caelestia4-sni-watcher` (docs/uwsm.md) |
| Qt theme / colours | qtengine (`packaging/caelestia4-qtengine`) + Darkly, colours from caelestia-cli (cli.json enableQt) |
| GTK theme / colours | adw-gtk3 + caelestia-cli's gtk.css (enableGtk) |
| KDE portal | Wormhole's Open / Save dialogs, GTK's as the fallback |

Chromium and Electron pick their key store from `XDG_CURRENT_DESKTOP`, and an unknown desktop (Hyprland) would give
them the unencrypted "basic" store, so each app with a key is told its store. `tools/keyring-switch.sh status` lists
them (found from the desktop entries, on any install) with where that's set: `~/<data folder>/argv.json` for the
VS Code family, the flags file the app's launcher reads, or else a copy of its desktop entry in
`~/.local/share/applications`. `tools/keyring-switch.sh set gnome|kwallet APP...` (or `--all`) moves apps either way,
their key with them, read back first; `install-main.sh` puts the apps with no store set on
gnome-keyring, unless their key is or may be in a KWallet.
gh, Zed and the shell's API keys follow whoever serves `org.freedesktop.secrets` (gnome-keyring here). Before removing packages, check what pacman can't see: QML imports
(org.kde.syntaxhighlighting is one), commands the scripts call, Qt image plugins.
