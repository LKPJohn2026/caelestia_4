# Feature comparison: Caelestia vs end-4 vs caelestia_4 (2026-10-13, reviewed 2026-10-27)

The tables compare with these versions of the originals (what they did since is under "Where the originals are now"):
- end-4/dots-hyprland `2f2a376` (2026-10-11): ii family + Waffle family, services, Hyprland config, keybinds
- caelestia-dots/shell `a3a8fe5` (2026-10-12): shell modules, services, plugin config
- caelestia-dots/caelestia `f4bb062` (2026-10-12): dotfiles (Hyprland, app themes, uwsm)
- caelestia-dots/cli `289e208` (2026-10-12): the `caelestia` command

### Where the originals are now

Checked on 2027-01-01. "Here" is the revision the code in this repository comes from ([NOTICE.md](../NOTICE.md)).

| Original | Here | Its `main` today | What is between |
|---|---|---|---|
| caelestia-dots/shell, the plugin and the ported QML | `acd4024b` (2026-12-12) | `30089ef7` (2026-12-31), release v2.7.0 of 2026-12-28 | 46 commits, the move to lib among them (below) |
| caelestia-dots/shell, the rest of `third_party/caelestia-shell` (only to compare with) | `4b1dae84` (2026-10-25) | as above | nothing here builds or loads it |
| caelestia-dots/cli | `5e804b1` (2026-10-26), with one patch for the colours | `b81a8da3` (2026-12-29), release v2.0.0 of 2026-12-28 | 2.0 is written anew in C++ on lib; here it is the last Python version |
| end-4/dots-hyprland | `2f2a376` (2026-10-11) | `cbd6bd02` (2026-12-06) | 11 commits: three matter here (Google Lens without uguu.se, `render_power`, a Super shortcut opening the search) and are solved here in another way |
| pctrade/end4-pC | `8840bd0` (2026-10-31, the desktop widgets), `fdbcc08` (2026-11-26, a preset's bar, dock and island) | `fdbcc08` | nothing for the bar; the widgets' later changes weren't taken |

end-4's repository is a library here since 2026-10-27: new commits are picked one by one with `tools/sync-end4.sh`, not
merged. Upstream's Super+Shift+number silent move is Super+Alt+number here.

**The move to lib.** [caelestia-dots/lib](https://github.com/caelestia-dots/lib) is a C++ library that Caelestia's shell and
command share. It has been GPL-3.0 since 2026-11-20 (commit `3271c9f1`), so the licence no longer stands in the way. The
shell builds on it since 2026-12-20, when #2241 (multimedia), #2245 (the plugin's CMake does `find_package(caelestia)`, so
lib has to be built first) and #2299 (IPC) reached its `main`; v2.7.0 is the first release that needs it. Nothing here uses
lib yet. Following means a new package, the plugin's new C++ types for colours, notifications and recording, and the 2.0
command in one go, so it belongs on a branch of its own; see Gaps item 7.

Status legend:
- ✅ **C**: Caelestia feature, working here as in Caelestia
- ✅ **E→C**: end-4 feature, working here in Caelestia style
- ✅ **E**: end-4 feature, working here in end-4 style
- 🔁 **Equivalent**: the other project's version covers it
- ⚠️ **Partial**: works, but something from upstream is missing
- ❌ **Missing**: not available here
- 🚫 **Dropped**: removed on purpose

---

## 1. Caelestia shell (caelestia-dots/shell)

### Bar
| Feature | Status | Notes |
|---|---|---|
| Vertical bar with OS icon, clock, power button | ✅ C | |
| Workspaces with window glyphs, active-workspace pill, occupied background | ✅ C | Super held shows workspace numbers (end-4 behaviour added) |
| Special workspace indicator | ✅ C | |
| Active window title + window-info popout | ✅ C | the title can be hidden (upstream PR #2097) |
| Status icons: audio, mic, keyboard layout, network, Bluetooth, battery, Caps/Num lock | ✅ C | Volume icon enabled by default here |
| Privacy (mic / screen in use) and updates icons | ✅ E→C | end-4 features added to Caelestia's status icons |
| Popouts: audio (devices + per-app mixer), network (+ Wi-Fi password), Bluetooth, battery, keyboard layout, lock status, tray menus | ✅ C | per-app mixer is end-4's, in the audio popout. On a preset's end-4 bar, hovering opens these too, except lock status and the tray menus: there a left click on a tray icon opens the app and a right click opens end-4's menu |
| System tray (compact mode, recolour, icon substitutions) | ✅ C | caelestia4-sni-watcher owns the tray watcher so icons survive shell restarts (was kded6's, Plasma) |
| Scroll actions on the bar (workspaces, volume, brightness) | ✅ C | |
| Hide / show bar (Super+J), persistent or edge-reveal | ✅ C | with a preset's end-4 bar up, Super+J hides and shows that bar on the focused screen instead |
| A preset's own bar instead of this one | ✅ E | off by default: a preset changes only the look. With **Use its layout too** on (Nexus > Wallpaper & style > Presets; turned on once by the update where a preset's bar was in use), a preset that carries end-4's bar (end4-pC `fdbcc08`, `modules/end4pc`) replaces the Caelestia bar and frame while it is applied; the setting acts at once, both ways, and only one bar is ever on screen. Nexus > Panels shows which bar is in use, and each installed preset in Wallpaper & style > Presets says which bar it gives. See [Presets and the bar](install.md#presets-and-the-bar) |
| "Open settings" from popouts → Nexus control centre | ✅ C | real Nexus, ported 2026-10-12 (see §1 Nexus) |

### Drawers / frame
| Feature | Status | Notes |
|---|---|---|
| Screen frame (border) with drawers that grow out of it | ✅ C | |
| Edge hover: top = dashboard, right = sidebar, left = launcher/assistant | ✅ C | with presets on, the top edge opens no dashboard (Super+M does); while a preset's end-4 bar is up the dashboard does not open at all and Super+M expands the dynamic island instead |
| Background blur, transparency, rounding tokens | ✅ C | |

### Dashboard (top)
| Feature | Status | Notes |
|---|---|---|
| Dash tab: user/pfp, date-time, calendar, small weather, resources, media | ✅ C | Super+Alt+←/→ change tabs while open (upstream PR #2218) |
| Calendar: own events with a reminder (click a day, type "14:00 dentist"), Vietnam's public holidays, Vietnamese lunar dates, week numbers | ✅ added | in the dashboard and in the desktop calendar (2x2 and 2x3), today's also in the end-4 bar's clock card; Nexus > Language & region > Calendar; no account and no network, no repeating events; `services/CalendarEvents.qml` |
| Media tab: player controls, cover art, visualiser, lyrics | ✅ C | lyrics: local .lrc → LRCLIB (exact match, then search) → NetEase → Kugou → QQ Music (all synced), then untimed lyrics (LRCLIB plain, lyrics.ovh) as the last resort; Kugou / QQ Music added here |
| Performance tab: CPU, GPU, memory, storage, network | ✅ C | |
| Weather tab: 7-day forecast, sunrise/sunset, humidity, wind | ✅ C | and the next 12 hours with the chance of rain (from the same request; the hours are the location's own), when the screen is tall enough for the row |
| Todo tab, Timer tab (pomodoro + stopwatch) | ✅ E→C | end-4 features as dashboard tabs |

### Launcher
| Feature | Status | Notes |
|---|---|---|
| App search with frequency ranking | ✅ C | apps launched as their own uwsm units |
| Everything at once, without a prefix: apps, open windows, settings, files, sums | ✅ added 2026-12-25 | see below; Nexus > Panels > Launcher > Search |
| Actions (`>`): wallpaper, random, settings, variant… | ✅ C | `>scheme` lists the preset schemes (utils/scripts/scheme.py instead of the CLI) |
| Calculator (`=`), emoji (`:`), clipboard (`;`) | ✅ C | clipboard from end-4's cliphist, with favourites (end-4 PR #3716) |
| Run commands (`$`) in a terminal | ✅ C | via uwsm -T |
| Web search (`?`) | ✅ C | |
| Wallpaper picker with live preview | ✅ C | folders (upstream PR #2135); image and colour preview: utils/scripts/wallpreview.sh (matugen dry run, end-4's colour style incl. auto) fills Colours.preview; picking keeps it until end-4's colours arrive. Not for video wallpapers |
| Colour scheme picker (preset schemes: catppuccin, gruvbox, nord, rosepine, tokyonight… 14 schemes) | ✅ C | Nexus > Wallpaper & style > Colours and launcher `>scheme`; 29 presets from the CLI repo, applied through end-4's matugen templates + terminal colours; "Follow the wallpaper" keeps end-4's colour styles |
| Variant picker (tonal spot, fruit salad…) | ✅ E→C | mapped to end-4's palette type |

What a text without a prefix shows, best first. A sum (`12*30`, `sqrt(16)`) or a conversion (`5 km to mi`, `100 usd to
eur`, with the exchange rates that are on this PC) has its answer, and Enter copies it. Then the apps whose name has the
typed words, so Enter still starts the first of them; open windows by title or app, the one used last first, and Enter
goes there; Nexus's settings by their titles; files and folders; then apps that only have the letters. When nothing
matches, Enter runs the text as a command, as before, and the next row searches the web; a text that begins with a digit
(`5!`, `2 m + 30 cm`) has its answer above them. The clipboard history is not in it, since it can hold passwords: it
stays behind `;`, and all the other prefixes work as before. **Search everything at once** turns the list back into the
apps alone; windows, settings and files have switches of their own, and **Results of each kind** (Advanced) says how
many of each. The order is in `launcher/services/unified.js`, tested by `tools/tests/launcher-search` and
`launcher-list`.

Files are found by their names, from three letters on (two in Japanese, Chinese and Korean), in your Desktop, Documents,
Downloads, Music, Pictures and Videos folders or in **Folders to search**. Enter opens one with its app, and the button on
the selected row opens its folder. `scripts/caelestia4/launcher-files.py` reads the names when you first type while the
launcher is open and ends with it: it opens no file, writes nothing, keeps nothing and uses no network. It leaves out
hidden names, `node_modules`, `build` and the like, doesn't follow links or enter other drives, and stops at 200,000
names, the deepest folders last. File names can be seen by whoever sees your screen while you type; the switch **Files
and folders** turns this off.

### Utilities drawer (bottom right)
| Feature | Status | Notes |
|---|---|---|
| Quick toggles (Wi-Fi, Bluetooth, mic, game mode, DND, VPN, settings) | ✅ C | + 12 end-4 toggles, edit mode (order / hide) |
| Speaker mute toggle | ✅ E→C | end-4 parity, added 2026-10-12 |
| Right-click Wi-Fi / Bluetooth / sound / mic → detailed page | ✅ C | opens the Nexus network / Bluetooth / audio page |
| Keep awake (idle inhibit) card | ✅ C | one control; end-4's idle toggle merged into it |
| Screen recorder card + recordings list (play, open folder, delete) | ✅ C | + a red sign on the bar while a recording runs, however it was started, with pause and stop in its popout |
| Eye protection: night light, schedule, warmth, gamma, anti-flashbang | ✅ E→C | |
| Sliders: brightness, volume, mic | ✅ E→C | brightness only on a screen where it can be set: a monitor with DDC (on its own scale), a built-in panel's backlight, an Apple display; never a keyboard's or another light |
| System card: uptime, reload, settings, session | ✅ E→C | reload now restarts the unit |

### Sidebar (right) and notifications
| Feature | Status | Notes |
|---|---|---|
| Notification popups, actions, inline images | ✅ C | the same notification again within 10 minutes counts up on its card ("now ×3") instead of adding one; a switch in Nexus → Services → Notifications |
| Notification history grouped by app, clear all, DND | ✅ C | urgent notifications still pop up in Do not disturb; a switch in Nexus → Services → Notifications |
| Inline notification replies | ❌ Missing | neither project has it |

### OSD, session, window info, misc
| Feature | Status | Notes |
|---|---|---|
| OSD for volume, brightness, mic | ✅ C | + gamma slider (end-4); brightness as in the sliders |
| Session menu: logout, shutdown, reboot, hibernate | ✅ C | + lock, sleep, firmware reboot (only where the computer can), task manager, warnings (end-4); a refused shutdown or restart closes no app and says why |
| Window info (Super+Alt+… / active window popout): preview, details, actions | ✅ C | |
| Battery monitor (low / critical warnings, auto-hibernate) | ✅ C | |
| Desktop clock + background visualiser | ✅ C | + weather beside the clock (end-4); a colour that can't be read on the part of the wallpaper under the clock turns lighter or darker (Nexus > Wallpaper & style > Desktop > Keep text readable on the wallpaper); behind the wallpaper's subject, see the background widgets |
| Shell-side idle timers (IdleMonitors: lock / screen off / suspend) | 🔁 Equivalent | hypridle with Settings > Power & idle |
| Game mode (disables Hyprland animations, blur, gaps, shadows) | ✅ C | |
| VPN service (WireGuard / NetworkManager VPNs) | ✅ C | |

### Caelestia lock screen (modules/lock, 18 files)
| Feature | Status | Notes |
|---|---|---|
| PAM lock with clock, profile picture, password field | 🔁 Equivalent | hyprlock with the Caelestia theme (survives monitor drop on wake) |
| Lock screen extras: notifications, media, weather, resources, fetch | 🔁 Equivalent | hyprlock (Caelestia layout) has weather, system, media, resources and, since 2026-10-14, notifications (app + summary, newest 4); read-only, no media buttons. Kept hyprlock over the in-shell lock: it survives a monitor dropping off DisplayPort on wake |

### Area picker (modules/areapicker)
| Feature | Status | Notes |
|---|---|---|
| Region / window screenshot picker, freeze | 🔁 Equivalent | end-4 region selector in Caelestia style: screenshot, draw on it, Lens, OCR, QR code, pin, record, circle, freeze |

### Nexus control centre (modules/nexus, 65 files, ported 2026-10-12)
| Page | Status | Notes |
|---|---|---|
| Wallpaper & style (wallpapers, colours) | ✅ C | a wallpaper per workspace (upstream PR #2210, stills only); wallpapers apply through end-4 (colours regenerate); end-4 Settings > Appearance still has more |
| Panels (bar: workspaces, clock, status icons, tray, active window; dashboard; launcher; sidebar; utilities) | ✅ C | writes ~/.config/caelestia/shell.json |
| Network: networks, saved networks, add network, add VPN, Ethernet details | ✅ C | Nmcli adapter extended with one-off nmcli calls (still one `nmcli monitor`, end-4's). A saved Wi-Fi profile is changed or deleted by its UUID only (a row per profile in Saved networks, as "network (profile)" when the names differ). A typed password is tried in a copy of the saved profile, which replaces it once it has connected; a failed or abandoned try removes its own copy. "Connect automatically" off keeps the saved password. A saved network connects by its profile. A typed password binds no profile to one access point, and one that is bound to an access point or adapter that isn't there is freed when it is clicked, for good if it connects then. A network that isn't saved is asked for its password before the current connection ends: in the bar's popout, which takes the keyboard as it opens, and in the list here on Add network with the name filled in |
| Bluetooth: pairing, device info | ✅ C | For pairing started in the shell, enable “Answer pairing requests here” in Nexus → Bluetooth for confirmation and PIN entry. It is off by default. Without another agent, BlueZ can also send incoming requests to the shell. After bluetoothd restarts, Quickshell may lose the device list. |
| Bluetooth file sending | ✅ C | [Send files from Nexus or Atlas](bluetooth-send.md) to devices that support Object Push. |
| Bluetooth: receiving files | ✅ C | Off by default: turn on “Receive files” in Nexus → Bluetooth. Each file waits for Accept or Reject and refuses itself if nobody answers, or while the screen is locked. After Accept, more files sent in the same go by a paired device follow without asking. Files land in your Downloads folder, never over an existing one. Only one app can receive: while another does (Blueman's applet, for one), the page says so. The other way round, Blueman tries only once: if it started while this was on, turn this off and restart Blueman before it can receive again. If the shell restarts during a transfer, or a file can't be saved, look for a `c4-…` file in `~/.cache/obexd`; those are never moved or deleted for you. That folder must be writable by you alone, or every file is refused; a notification says so once each time obexd starts. A file that starts without your Accept is cancelled: this happens when the shell was stuck for a minute, when obexd runs with `--auto-accept`, and when a device uses Bluetooth's file browsing (FTP). A small file (or the first part of one that gives no size) can be complete before that, and obexd also keeps one when the sender disconnects before you answer, even while the screen is locked. The shell can't prevent this: such a file stays in `~/.cache/obexd` under the sender's name, replacing a file of that name there. It never reaches Downloads, and only the shell's log mentions it. |
| Audio: devices, per-app volumes | ✅ C | + Restart sound (PipeWire and WirePlumber) for when there is none, also in the audio popout, the launcher and on Ctrl+Super+Shift+R |
| Apps: all apps, app info | ✅ C | |
| Notifications settings | ✅ C | Caelestia popups / toasts; end-4 settings keep its own options |
| Language & region | ✅ C | One language setting for the whole shell (Caelestia's and end-4's texts, dates and the lock screen); Automatic follows the system |
| About | ✅ C | |
| Updates (upstream: placeholder) | ✅ added | Arch repo + AUR packages and new caelestia_4 commits (system.py); same data as the bar's updates icon and popout |
| Plugins (upstream: placeholder) | ✅ added | Quickshell, the Caelestia plugin and Hyprland plugins: versions, the Qt each was built with, rebuild needed |
| Hyprland (not in upstream) | ✅ added | end-4 Settings' Windows and Input pages (keyboard layouts, repeat, pointer, scrolling, focus, gaps, borders, opacity, blur, shadows, animations, layout) + cursor, rendering, middle-click paste (end-4's shell overrides, same keys as Settings); Super+S close-any switch (upstream dots b476a36) |
| Display (upstream: commented-out TODO) | ✅ added 2026-10-27 | per monitor resolution / refresh rate, scale, rotation with a 15 s keep-or-revert, saved to monitors.lua; VRR |
| Power & idle (not in upstream) | ✅ added 2026-10-27 | hypridle lock / screen off / sleep timers, lock before sleep, stay awake during fullscreen games (off by default), one heavy app at a time on the graphics card with the fans at full speed meanwhile (both off by default; `gpu-turn`, see install.md), hyprlock, battery warning and hibernate levels (as end-4 Settings) |
| Wallpaper & style extras | ✅ added 2026-10-27 | panel / layer opacity, Caelestia's size scales (text, roundness, spacing, padding, animation), screen frame, fonts, desktop clock (Caelestia's or end-4's); Panels > On-screen display (osd.*). Upstream's Nexus has no rows for these keys |
| The rest of end-4 Settings | ✅ added 2026-10-27 | Panels > Assistant, Overview & overlay, Keybind cheatsheet; rows on the Taskbar, Dashboard, Launcher, Utilities, Notifications, Audio, Hyprland, Apps, Language & region, Services and Wallpaper & style pages. Every end-4 Settings row has a Nexus place (same keys); only "Use an image file" (switchwall.sh's picker) is left out |
| Plugin config coverage | ✅ | 136 of the plugin's 200 config keys have a Nexus row (upstream's Nexus: 101), none that upstream has is missing. Without rows: `lock.*` and `general.idle.*` (hyprlock / hypridle instead) and hand-edited lists (workspace icons, `launcher.actions`, tray `iconSubs`) |
| The sections of a page ("On this page") | ✅ added 2026-12-25 | a page with three headings or more that is longer than its window lists them under its name in the sidebar and marks the one being read; a click, or Tab, the arrows and Enter, goes there and opens a closed section. In a narrow window a button beside the page's title has them as a menu |
| One Nexus window | ✅ 2026-10-27 | opening it again focuses the open window (upstream PR #2208 only blocks the second one) |
| Updating repo + AUR packages with no questions, in one click; the repo upgrade with no password (optional sudo rule naming only it and the keyrings), AUR updates with no password (optional service building them under an account of its own, started through polkit); rebuilds ask | ✅ added | shaped after Omarchy's update: `scripts/caelestia4/system-update.sh`, `tools/update-sudo-rule.sh`, `tools/aur-update-service.sh` |
| System check: failed services, a second shell, parts for another Qt, missing packages, disk space and errors, `.pacnew` files and more, each in plain words, with a repair where there is one; one can be ignored | ✅ added | Nexus > System check; `system-check.py --text` without the shell; runs only when asked |
| A new version of the shell that doesn't start is replaced by the last one that worked | ✅ added | `shell-guard.sh`, run by the shell's unit; Nexus > Updates turns it off; by hand from a text console too |
| Passwordless sudo for a while: 15 minutes, 1 hour, 4 hours or until restart; the password is asked each time it is turned on, a red bar icon shows the time left and turns it off | ✅ added | shaped after Omarchy's passwordless sudo. Off until set up once (`tools/passwordless-sudo-setup.sh`, or Nexus > Updates). While on, anything running as you, AI agents included, gets full control, and what it changed stays. The end is in the sudo rule, which is in memory only; `sudo` alone, other apps still ask |

---

## 2. Caelestia dotfiles and CLI (caelestia-dots/caelestia, caelestia-dots/cli)

| Feature | Status | Notes |
|---|---|---|
| `caelestia shell` (start / restart / IPC / log) | 🔁 Equivalent | systemd unit `caelestia4-shell` (uwsm), `qs ipc` |
| `caelestia toggle <special workspace>`: communication (Discord…), music (Spotify…), sysmon (btop), todo (Todoist) | ✅ | hyprland/specialws.lua (upstream's Lua toggle): Ctrl+Shift+Esc sysmon (btop), Ctrl+Super+M music, Super+Alt+D communication, Super+R todo; apps start on first use, strays are gathered; apps from ~/.config/caelestia/cli.json `toggles` |
| `caelestia scheme`: 14 preset schemes × flavours × light/dark × variants | ✅ | `scheme.py set NAME FLAVOUR` / `set dynamic`; a preset survives wallpaper changes; single-mode presets keep their mode |
| `caelestia screenshot` (region, freeze) | 🔁 Equivalent | region selector |
| `caelestia record` (region, sound, pause, path to clipboard) | ✅ | record.sh uses gpu-screen-recorder like Caelestia (NVENC, HEVC for screens wider than H.264's limit): pause/resume (SIGUSR2); region, sound, full screen; stopping copies the file to the clipboard (text/uri-list). Stop, pause and the bar's sign act only on the recording record.sh started: a gpu-screen-recorder or instant replay you run yourself goes on |
| `caelestia clipboard` (pick / delete entries) | ✅ C | launcher `;` |
| `caelestia emoji` (+ fetch glyph data) | ✅ C | launcher `:` |
| `caelestia wallpaper` (set / random / size filter / preview) | 🔁 Equivalent | switchwall.sh, random wallpaper fetch with size + shape filters |
| `caelestia resizer`: auto-resize / float / centre / PiP rules per window | ✅ | hyprland/resizer.lua (upstream's Lua listeners): picture-in-picture floated, pinned, ¼ screen height, bottom-right (also when the title comes late); Bitwarden popups; float_50_60/60_70/70_80 tags; Super+Alt+Backslash PiP, Ctrl+Super+Alt+Backslash reset size |
| `caelestia install` / `update` | 🔁 Equivalent | tools/install-main.sh; tools/sync-upstreams.sh (Caelestia), tools/sync-end4.sh (picks end-4 commits) |
| Hyprland config: animations, decoration, gestures, groups, input, rules | 🔁 Equivalent | end-4's Hyprland config + Settings > Windows / Input; 13 window animation styles to pick from (Hyprland > Windows & effects, hyprland/animations.lua), an `hl.animation` in custom/general.lua wins over them |
| Hyprland's scrolling layout (not in upstream) | ✅ added | Hyprland > Windows & effects > Tiling layout for every workspace, Super+Y for one (hyprland/layouts.lua, kept in ~/.local/state/caelestia4/workspace-layouts), Super+Shift+Y for the next column width. Workspaces fade while one scrolls, and the workspace overview shows such a strip whole (overview/strip.js). A second screen beside a strip needs no guard: Hyprland 0.57 neither draws a column there nor gives it the pointer |
| Gestures: 4-finger workspace swipe, 4-finger up/down | ✅ | + 3-finger move / pinch fullscreen (end-4) |
| uwsm session files | ✅ | own setup (tools/uwsm-setup.sh), uwsm-only |
| App themes: foot, fish, starship, fastfetch, btop | ✅ | foot, fish, starship themed; btop + fastfetch now too (apptheme.py) |
| File manager: Thunar (manifest component) | ✅ 2026-10-27 | Atlas (AstraSuite, Caelestia's tokens, colours from scheme.json; `packaging/caelestia4-atlas`) opens folders, Super+E, Caelestia `apps.explorer`; Thunar stays as the fallback; Loaf (`packaging/caelestia4-loaf`) can be installed beside it to try, no default changes |
| Open / Save dialogs (Caelestia: whatever portal the desktop has) | ✅ 2026-10-27 | Wormhole's FileChooser (`packaging/caelestia4-wormhole`) in the Hyprland session, GTK's as the fallback. Only that interface: Wormhole's Inhibit / GlobalShortcuts / RemoteDesktop are stubs, so `hyprland-portals.conf` takes the rest from hyprland and gtk and pins Background / Clipboard / Usb / Wallpaper to none, RemoteDesktop to none (hypr-kdeconnect when that bridge is installed), so its UseIn key doesn't pick them |
| App themes: Firefox, Zen, spicetify (Spotify), VS Code, Zed, Thunar, micro, nvim | ✅ partly | apptheme.py after every colour change: btop, cava, Zed, Zen, Brave, Cursor/VS Code/VSCodium (scheme.json), Thunar (gtk-3.0/thunar.css), Spotify (spicetify color.ini, live via `spicetify watch -s`), nvim (colorscheme watches scheme.json), micro ("simple" = terminal palette). Not here: Firefox (no profile yet) |

---

## 3. end-4 ii family (end-4/dots-hyprland)

| Feature | Status | Notes |
|---|---|---|
| Bar (horizontal / vertical) | ✅ E / 🔁 Equivalent | the Caelestia bar by default; with **Use its layout too** on, a preset that carries end-4's bar brings end4-pC's version of it (horizontal at the top or bottom, or vertical on the left or right edge), with its screen frame, from pctrade/end4-pC `fdbcc08` under `modules/end4pc` |
| Dynamic island (in the middle of the bar) | ✅ E | end4-pC's, on every preset with a horizontal end-4 bar (added to the bar's middle when the preset lacks it); a click, Super+M or the bar's media item expands it into a panel (media player, notifications with their buttons, timer, Lock / Sleep / Reboot / Shutdown), which end4-pC's island does not do (caelestia4's, built from end4-pC's parts); Ctrl+Alt+Delete opens its session strip, as in end4-pC; while it is shown, Caelestia's own OSD and notification popups step aside so nothing shows twice; a vertical end-4 bar has no island, Super+M opens the panel at the top centre there |
| Bar extras: resources, media, weather, utility buttons, clock & battery popups, unread count | 🔁 Equivalent | dashboard tabs, utilities drawer, status icons |
| Screen corners + hot corners | 🔁 Equivalent | Caelestia frame + edge hover |
| Background widgets: cookie / digital / daily / pixel clock, quote, weather, calendar, media, custom image, user card, world clock, resources, notes, timers, to-do, image converter, image card, sticker, text, presets, parallax wallpaper | ✅ E→C | end4-pC's widgets (pctrade/end4-pC 8840bd0, modules/caelestia/background/pcwidgets) on the Caelestia background: Settings > Desktop > Desktop clock (Caelestia / Cookie / Digital / Off), placement free / least busy / most busy, quote; positions are kept on a canvas (a preset's own) and scaled to each screen keeping edges, and widgets are drawn larger by the screen's height over the canvas's (background.widgets.scale) so they take the share of the screen they take in the preview; text without a card (the digital and daily clocks, custom text) is as light or dark as the part of the picture under it needs for a contrast of 4.5, with a soft edge around it where the picture is too mixed or a video plays (background.readableText, services/WallpaperTone.qml; a colour picked by hand stays); every clock can stand behind the person or object in a still wallpaper (Clock behind the subject on the clock's page, background.depth, off by default: scripts/caelestia4/subject-cut.py finds it on this computer with a small model that is downloaded once, after a question; where the subject would hide more than 60 % of the clock or more than a third of a digit of the time, on the lock screen and with a video the clock stays whole in front); end4-pC presets in Nexus > Wallpaper & style > Presets or scripts/presets/preset-import.py (tools/preset-import.py): two lists: the main repo's (pctrade/end4-pCpresets, installed as `pctrade--NAME`) and the third parties': Blapples/wallpapers and any public GitHub repo added in the address bar (`--add-source LINK`, `--remove-source`, installed as `OWNER--REPO--NAME`; a preset the main repo already has, by the same preset file, the same preview.png or the same name with a picture in common, is skipped) presets, installed on demand (`--catalog`, `--thumbs`, `--install NAME`, `--update`, `--uninstall NAME`; pictures stay local only), `NAME` applies one (widgets, visualiser, wallpaper, lock wallpaper, avatar, and end-4's bar, dock and island when it carries them), `--undo`; a "Use presets" switch (`--disable` puts your own desktop back and refuses presets, `--enable` applies the last one again); Wallpaper & style > Widgets on the desktop picks the widgets by hand, and a widget's right-click menu locks the widgets or removes it; workspace parallax with zoom and widget factor |
| Dock (pinned apps, open windows, previews) | ✅ E | back with presets (2026-12-20): end4-pC's dock (`fdbcc08`, `modules/end4pc/dock`) shows only with **Use its layout too** on and a preset that gives the end-4 bar and turns its dock on, never beside the Caelestia bar. Pins you change are kept per preset (`--set-pins`, `--reset-pins`). A bar that lists the dock's apps opens the same right-click menu on them (2027-01-01; a right click used to pin or unpin at once). The earlier Caelestia-style dock was removed 2026-11-10 |
| Lock screen (QML) | 🔁 Equivalent | hyprlock (end-4 option `useHyprlock`) |
| Media controls popup | 🔁 Equivalent | dashboard media tab; with a preset's end-4 bar, the dynamic island's expanded panel (end4-pC's player card) |
| Notification popups | 🔁 Equivalent | Caelestia notifications |
| On-screen display | 🔁 Equivalent | Caelestia OSD |
| On-screen keyboard | ✅ E→C | |
| Overlay widgets (Super+G): crosshair, FPS limiter, floating image, notes, recorder, resources, volume mixer | ✅ E→C | |
| Workspace overview | ✅ E→C | + Windows-style Alt+Tab; Super+Tab is a window switcher (end-4 PR #3693) |
| Polkit dialog | ✅ E→C | |
| Region selector: screenshot, Google Lens, OCR, record, circle-to-search, annotate | ✅ E→C | + the picture goes straight from the browser to Google Lens, not over a public file host. + reads QR codes (Super+Shift+D or the "QR code" chip): copied, and never opened by itself; a link names its real host and has a button, a Wi-Fi password or sign-in key is never shown, and copied only when you press Copy. + a right-click selection, or the "Draw on it" chip, is drawn on right there (modules/caelestia/shot): arrow, box, pen, highlighter, numbered steps, text and Hide, which covers an area so that it can't be worked back; then copied, saved or pinned. Nexus → Services → Screenshots & recording has the switch back to Swappy, or Satty |
| Pinned pictures: a screenshot that stays on top of the windows | ✅ new | the region selector's "Pin on the screen" (P) leaves the region where it was; drag moves it, the wheel zooms, a middle click closes it, and buttons drag it into an app, copy, draw on it, fade it or let clicks through (modules/caelestia/shot). Super+Alt+P hides or shows all of them; the global shortcut `quickshell:pinClipboard` (no key by default) or `qs -c ii ipc call pins clipboard` pins the picture on the clipboard. They survive a restart of the shell and end with the session. Over a fullscreen window only with the switch in Nexus → Services → Screenshots & recording |
| Screen translator | ✅ E→C | |
| Session screen | 🔁 Equivalent | Caelestia session + end-4 extras; Hold to confirm for log out, restart and shut down (off by default, the island's strip too) |
| Left sidebar: AI chat (Gemini Interactions API, OpenAI-compatible, Mistral, Ollama/LM Studio), tools, attachments, LaTeX, think blocks | ✅ E→C | Assistant drawer, detachable |
| Assistant: a coding agent instead of a model (Claude Code over ACP) | ✅ added 2026-12 | not in either upstream; permission box with the agent's own options, no mode that never asks, sessions kept and loaded again (docs/agents.md, "The agent backend") |
| Assistant: usage meter | ✅ added 2026-12 | the session's context, Claude's 5-hour and 7-day limits with their reset times, and the cost as an API-price equivalent, beside the agent's name |
| AI limits in the bar | ✅ added 2026-12-25 | off by default (Nexus > Panels > Assistant > AI limits): how much of your Claude and Codex plans' limits is used and when they reset, from the installed `claude` and `codex` programs. See [agents.md](agents.md#in-the-bar) |
| Assistant: key binds | ✅ added 2026-12 | Super+Ctrl+A the agent, Super+Ctrl+Shift+A continue in a terminal, Super+Ctrl+D dictation, Super+Ctrl+E the selected text, Super+Shift+Esc the panic key; in the defaults, remapped in Nexus; IPC target `assistant` (`agent`, `panic`) |
| Assistant: continue a session in a terminal | ✅ added 2026-12 | `/terminal`: the sidebar's agent stops first, then `claude --resume` in the work folder; refused while another process holds the session |
| Assistant: hand-offs from notifications, crashes and the clipboard | ✅ added 2026-12 | "Ask the agent" on notifications (not for password managers), a crash watch (on, the shell's own crashes, redacted report), `/clipboard`; pre-filled and fenced, never sent by the shell, the session marked as content from outside |
| Assistant: dictation | ✅ added 2026-12 | through Voxtype (optional, `voxtype-bin`, off by default): the text lands in the input by Voxtype's file output, no typing into windows; mic icon in the bar |
| Assistant: computer use | ✅ added 2026-12 | only MCP servers you add; each action asked (no "always"), refused when locked or after content from outside, a breach tripwire, an indicator in the chat and the bar, and a panic key that stops the agent, those servers and ydotool |
| Assistant: review brief | ✅ added 2026-12 | off by default (`ai.review.enabled`): a Review button on a finished answer opens a preview of a second-opinion or check-this-answer brief; a second click copies exactly that text to the clipboard. Nothing is sent and no agent is started |
| Left sidebar: translator, Anime (8 image boards) | ✅ E→C | |
| Right sidebar: quick toggles, sliders, notifications, calendar, todo, timer, Wi-Fi/Bluetooth/volume/night-light dialogs | ✅ E→C | utilities drawer + dashboard + sidebar; dialogs open the Nexus pages |
| Wallpaper selector (Ctrl+Super+T) | ✅ E→C | + videos listed |
| Find wallpapers by colour and shape | ✅ added 2026-12-25 | a row of filters in the wallpaper selector, also from Nexus > Wallpapers > By colour or shape. `scripts/caelestia4/wallpaper-index.py` reads each picture once, when the selector opens (`~/.cache/caelestia4/wallpaper-index.json`: paths, sizes and colour names; no network) |
| A wallpaper that changes by itself | ✅ added 2026-12-25 | off by default: Nexus > Wallpaper & style > Wallpaper options > Change by itself (`services/WallpaperShuffle.qml`). Every 5 min to 24 h, from the wallpaper folder or the favourites; a preset's wallpaper, a workspace's own, a video picked by hand and an accent colour stay |
| Wallpaper favourites | ✅ added 2026-12-25 | the heart on a wallpaper's tile (selector and Nexus) or Ctrl+D in the selector; Favourites in the selector's places and as Nexus' first tile, a heart on the launcher's cards. Kept in `~/.local/state/quickshell/states.json` |
| Set as wallpaper from the file manager | ✅ added 2026-12-25 | in Atlas' right-click menu on pictures and videos, also Thunar's on a new install (`scripts/caelestia4/set-wallpaper.sh`); a file in a temporary folder or on a drive that can be removed is copied to the wallpaper folder first |
| Cheatsheet (keybinds + periodic table) | ✅ E→C | |
| Settings app | 🔁 Equivalent | Caelestia's Nexus is the one settings app (Super+I); it has every row end-4's had, and end-4's was removed 2026-10-27 |
| Welcome / first-run app | ❌ Missing | removed 2026-10-27 with end-4's settings app; docs/install.md covers the first login |
| Clipboard history (cliphist) | ✅ | launcher `;` and Super+V |
| Your own shortcuts take the place of the defaults on their keys | ✅ new | `hypr/custom/keybinds.lua` ([install.md](install.md#your-own-shortcuts)); `keep_default` runs both |
| Copied text stays after its app closes | ✅ new | `wl-clip-persist`, a unit of the session ([uwsm.md](uwsm.md#the-clipboard-after-an-app-closes)) |
| Emoji picker | ✅ | launcher `:` and Super+. |
| Music recognition (SongRec) | ✅ E→C | toggle |
| Colour picker, screenshot, record keybinds | ✅ | a screenshot that is saved (Ctrl+Print, or a region once "Save screenshots to" is set) says where, with Open, Show in folder and Copy path; a switch in Nexus → Services → Screenshots & recording |
| Ask the AI about selected text | ✅ rebuilt 2026-12-25 | Super+Ctrl+E puts the text selected in any window in the assistant's input, with Translate, Explain, Rewrite and Summarise ([agents.md](agents.md#selected-text)). End-4's summary on Super+Shift+Alt+right-click (a local ollama model) was removed 2026-12-09 |
| Screen zoom in / out | ✅ | keybinds |
| Light/dark switch, material colours from wallpaper (matugen), terminal / KDE / GTK colouring | ✅ | |
| Video wallpapers (mpvpaper) | ✅ | A new wallpaper and the login stop only the players this shell started; an mpvpaper you run yourself goes on |
| Random wallpaper from Wallhaven / Konachan / yande.re | ✅ | + size and screen-shape filters |
| Auto styling with Gemini (pick a palette from the wallpaper) | ✅ E | settings |
| Translations: generate with Gemini | ✅ E | + full Vietnamese, Japanese, Korean, Simplified Chinese and Traditional Chinese (end-4 and Caelestia parts) |
| Conflict killer (other trays / notification daemons) | ✅ | |
| Keyring storage of API keys | ✅ | KWallet |
| Battery warnings, updates check, privacy indicator | ✅ | |
| Hyprsunset night light + gamma, anti-flashbang shader | ✅ | |
| EasyEffects integration | ✅ | |
| Tray: pin items | ✅ E→C | end-4's tray.pinnedItems / invertPinnedItems (TrayService): pinned icons stay on the bar, the rest behind the expand arrow; middle-click an icon or use "Ghim lên thanh" at the top of its menu |
| Background-mute games | ✅ | caelestia4 addition: Steam, Proton and native Steam games, Minecraft (the windows with Hyprland's `game` tag); other Windows programs under Wine only when the pattern in Nexus names them |
| Panel family switch (Ctrl+Super+P) | 🚫 Dropped | ii family removed 2026-10-12; Ctrl+Super+P now applies the next preset, which brings end-4's bar only with **Use its layout too** on (see the Bar row above) |

## 4. end-4 Waffle family (Windows 11 style)

| Feature | Status | Notes |
|---|---|---|
| Waffle bar, start menu, search, task view, action centre, notification centre, screen snip, Fluent widgets | 🚫 Dropped | removed 2026-10-11 by decision |

---

## Gaps, most useful first

New upstream Caelestia work since this comparison (checked 2026-10-22: shell `29fcf69a`, dotfiles `4f7407c`,
cli `c5f478d`; the vendored shell was `21a75375`, 19 commits behind; **vendored `29fcf69a` since 2026-10-22, backend step 2**):

- **Wallpaper transitions**: shader transitions between wallpapers (new Multimedia + Shaders plugin modules, shaders from
  skwd-paper). ✅ 2026-10-22: the background uses Caelestia's WallpaperImpl (27 transitions, picked in Nexus → Wallpaper
  & style; stills cached as compressed KTX, about 4× smaller than uncompressed).
- **Video wallpapers inside the shell** (Visual component), shown in Nexus too. 🔁 Hybrid by choice: videos are listed
  and previewed (first frame / launcher) by Caelestia's Visual, but play on mpvpaper. Measured on a large H.264 video:
  mpvpaper 2.4 % of a core, QtMultimedia 18 % (CUDA) / 24 % (VAAPI) and +0.5 GB in the shell, since Qt copies every
  decoded frame through system memory.
- **Pause-wallpaper quick toggle** (utilities). ✅ Added 2026-10-22 for mpvpaper video wallpapers (mpv IPC; remembered across logins).
- **Picture-in-picture match anchored** (`^Picture…Picture$`). ✅ Applied 2026-10-22 (resizer and end-4's PiP rules).
- **Caps Lock state from the key code** (works with `caps:escape_shifted_capslock`-style options). ✅ Applied 2026-10-22.
- Smaller: session GIF hidden when its path is empty; settings can skip watching the config file; the Discord theme uses
  the Caelestia logo (no Discord theming here at all: it needs a client mod such as Vencord / Vesktop).

Backend (2026-10-22): notifications, network, brightness and battery now run on Caelestia's own services (step 1 of
moving the backend to Caelestia; colours / wallpapers / recorder / idle inhibitor still go through end-4). Step 2:
the vendored plugin is at 29fcf69a and the wallpaper is drawn by Caelestia's renderer (applying still goes through
end-4's switchwall.sh, videos through mpvpaper). Step 3: caelestia-cli makes the colours (wallpaper or preset), end-4 gets them
through its postHook (`scheme.py bridge`); btop / nvtop / Zed / Spotify are themed by caelestia-cli itself. end-4-only
features (assistant, overlay, region tools, todo / timer…) keep their end-4 services; their settings are in Nexus.

Still open (review 2026-10-22):

1. ✅ 2026-10-22: **ClipRect everywhere** (upstream #2168; `StyledClippingRect` removed), session GIF only when set
   (#2166), and the clean upstream lint diffs since 21a75375 taken.
2. ✅ (merged into 1)
3. ✅ 2026-10-27, **caelestia-cli pinned at 5e804b1** (`packaging/caelestia4-cli`, 1.1.3 + 41): 858ecff (black
   wallpapers), 679af94 (Hyprland socket replies decoded after joining chunks: multi-byte titles split across chunks
   failed), the Discord theme's logo. Video wallpapers (#183) stay unused here (thumbnails are passed).
4. ✅ 2026-10-22, **settings unified**: transparency is one switch (Nexus and Settings write both halves; on); the
   end-4 desktop weather widget reads Caelestia's weather (Settings > Apps > Weather); Nexus > Apps > Terminal puts
   the chosen one first in ~/.config/xdg-terminals.list and keeps its other lines; Nexus > Services > Smart colour scheme works (on: a new wallpaper picks
   light/dark and the variant; the light/dark switch and colour style still override). Workspaces shown stays
   Caelestia's 5 (end-4's 10 is only read by an unused model and unlisted settings pages); `nexus.networkRescanInterval`
   was live all along (the Nexus network pages' rescan timers).
5. **App themes**: ✅ 2026-10-26 Discord (Vesktop) via caelestia-cli's Midnight theme (cli.json enableDiscord; enable it once
   in Vesktop > Settings > Themes) and Brave / Brave Origin's frame colour. Firefox still not themed.
6. **Lock screen** cards are read-only (hyprlock): no media buttons, notifications not clickable. Kept on purpose.
7. **Caelestia's move to lib** (merged upstream on 2026-12-20, in its release v2.7.0; see "Where the
   originals are now"): `Caelestia.Scheme` (C++ Colours and Wallpapers, smart scheme in the shell, random wallpaper), a
   blur controller (`appearance.transparency.blurEnabled` + Nexus switch), launcher wallpaper search, and
   `Caelestia.Images` removed for `VisualAnalyser`. Not taken yet. With it the Colours adapter's ImageAnalyser has to
   move to VisualAnalyser, and the colours could come from the shell instead of the cli.

Review 2026-10-27: end-4 main `2f2a376` (nothing new since 2026-10-11, merged), Caelestia shell `4b1dae84` (vendored,
0 ahead), dotfiles `b476a36` (only specialWsCloseAny was new: ported), cli `5e804b1` (packaged). Every end-4 ii module
has a Caelestia-style place here except ScreenCorners, covered by Caelestia's frame (rounded border; the sidebars open
on hover; scrolling the bar sets volume / brightness).

Second review 2026-10-27 (same upstream heads; open PRs checked). Upstream fixes still in review, taken here:
- dots #531: `resize_by_screen` (resizer.lua) used physical pixels, so at scale 1.5 the float_* tags and
  Ctrl+Super+Alt+Backslash made windows 1.5x too big (55% x 70% came out as 82% x 105%)
- shell #2178: finished nmcli commands (Nmcli adapter's CommandProcess) are destroyed instead of living until restart
- shell #2208: one Nexus window (see §1 Nexus)
- shell #2211: when LRCLIB `/get` has only plain lyrics (or fails), its `/search` is tried for a synced entry within
  2 s of the track's length before NetEase; the plain lyrics are still kept as the last resort
- shell #2129: the active window popout opens at its final size (the preview is sized from the window before its
  first frame)
- shell #2218: Super+Alt+←/→ change the dashboard tab while it is open (`caelestia:dashNext` / `dashPrev`), over
  the tabs shown here including Todo / Timer (upstream stops at tab 4)
- shell #2097: `bar.activeWindow.showTitle` (Nexus > Panels > Taskbar > Active window > Show title); off leaves the
  app icon only

- shell #2210: a wallpaper per workspace (Nexus > Wallpaper & style > Workspace wallpapers, off by default; state in
  ~/.local/state/caelestia/state.json, IPC `wallpaper clearWorkspace NAME` / `clearWorkspaces`). Picks from the
  launcher, Nexus, end-4's selector or random go to the focused workspace; the overview's tiles show each
  workspace's own. Videos stay global (one mpvpaper): picking one clears the workspace's still so it shows the video
- shell #2135: folders in the launcher's wallpaper list (folders first, `..` back, hidden ones such as `.git` left
  out); it opens in the folder of what the screen shows. Unlike the PR, a search still looks through every folder

- dots #484: media seek keys, Super+Shift+, / . (5 s) and Ctrl+Super+Shift+, / . (10 s), locked and repeating. The
  PR only binds `caelestia:mediaSeek*` (its key variables are undefined and the shell has no such shortcuts), so the
  four shortcuts are added here too (Players adapter, MPRIS `seek()`)
  (2026-12-25: next, previous and play/pause are the shell's too, `caelestia:mediaNext` / `mediaPrev` / `mediaToggle`:
  every media key controls the player the shell shows, and `playerctl` only runs when the shell doesn't)

Lock, lid, UPS, iGPU and multi-GPU PRs don't apply here.

Third review 2026-10-27: no new commits in end-4, the Caelestia shell, dotfiles or cli. end-4's open PRs:
- Taken: #3713 (OpenAI-compatible requests no longer send `"tools": []` in the search / no-tools modes, which
  strict providers reject), #3721 (no size rule for the KDE portal: it forced the picker's Rename / New Folder
  dialogs to 60% x 65%; KDE's picker is the fallback here, Wormhole's comes first)
- #3712 the way it applies here: XDG_DATA_DIRS doesn't grow on reloads (set once per session in
  uwsm/env-hyprland), but each system dir was in it twice; env-hyprland now drops duplicates (from the next login)
- #3693 as a Super+Tab window switcher in Caelestia style (windowSwitcher/WindowSwitcher.qml): hold Super, Tab /
  Shift+Tab step through every workspace's windows (live previews, the workspace's name on others), release Super
  to switch; it opens on the previous window. Alt+Tab stays the workspace switcher; Super+Tab no longer opens the
  overview (4-finger swipe and `qs ipc call search toggle` still do)
- #3716: clipboard favourites (end-4's Cliphist, `~/.cache/cliphist/fav.db`): the launcher's `;` rows show their
  actions as buttons on the selected or hovered row (pin / unpin, copy, delete); favourites stay at the end and
  `;#fav` lists only them. No error before the first pin (the PR logs one on every refresh)
- Don't apply: #3720 (startup speed: only the Caelestia family loads here, the config is read in under 1 s),
  #3714 (802.1X Wi-Fi: such a network now opens nm-connection-editor rather than a password prompt), #3718 (Super+P projector flyout: one monitor, Nexus > Display)

Fourth review 2026-10-27: still no new commits anywhere, no PR updated since. Open PRs looked at again:
- Taken: shell #2100 (the file dialog's sidebar pins and folder icons follow the XDG user dirs: this machine's are
  Vietnamese, ~/Ảnh, ~/Bản tải về..., and every English-named pin opened a missing folder), shell #2131 (saved
  notifications restored in one assignment), dots #482 (btop's GPU pane: shipped btop.conf, and `apptheme.py setup`
  adds gpu0 to a btop.conf whose boxes are still the old default)
- Optional: shell #2095 (no title cross-fade flicker on rapid title changes), #2214 (app icons in the bar's
  workspaces), #2090 (splash text on the desktop)
- Not here: #2149 (popout redesign, 975 lines, still in review), #2099 (drawer collision manager, 620 lines),
  #2110 (weather off switch), dots #507 (browsers opaque: windows are opaque here), #509 / #506 / #503 (keybind
  layout and descriptions: the keybinds here are end-4's)

Done since the last review: wallpaper transitions, colours from caelestia-cli with presets paired for light/dark
(`counterpart()`), pause-wallpaper toggle, PiP / Caps Lock fixes, backend steps 1-3.

Waiting on a one-time step: Zen and Cursor/Zed need their theme picked once, Vesktop its Caelestia theme (see install notes).
