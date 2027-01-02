#!/usr/bin/env python3
"""caelestia4: apply an end4-pC preset (github.com/pctrade/end4-pC presets, e.g. Blapples/wallpapers/presets/<name>).

A preset is end4-pC's whole config.json plus its pictures. Only what this shell can show is taken (a whitelist, so a
preset can't set commands like apps.*): the desktop widgets end4-pC and this shell share (pcwidgets: clock, weather,
calendar, media, custom image, user card, world clock, resources, notes, timers, to-do, image converter, visualizer) at the preset's positions, the colours
(style, accent colour, light / dark), the wallpaper, the lock screen wallpaper, the banner (on the user card) and the avatar,
and end4-pC's bar and dock (end4pc in the shell's config, every field checked: END4PC_FIELDS). AI, apps, Hyprland input
and autostart are left alone, and so are the bar's weather and player (yours). A preset's screen list and the dock's
ignore list are never used: end-4's bar shows on every screen the shell is on, and the dock ignores no apps.

One bar is on screen at a time: end-4's bar only for a preset that carries one this shell can draw (panelFamily "ii";
bar_family(): presets on, the preset's panelFamily "ii", at least one bar item ported (a divisor alone is not one);
a vertical preset gets end-4's vertical bar), and only with "Use its layout too" on (background.usePresetLayout, the
person's setting, off for a new install: a preset changes the look, and its bar and dock are written here either way
but shown only then); else Caelestia's, and then no dock. Presets per workspace swap the bar with the preset.
Presets off (--disable) is always Caelestia's bar. Dock pins changed by hand are kept per preset (--set-pins) and win over the
preset's own at each apply.

Each widget's fields are checked too, whatever repo the preset came from (WIDGET_FIELDS): a field this shell hasn't got
is left out, a value of the wrong kind is left out and said, a number outside the range Nexus allows for that field
is brought back to its end and said, and a picture is only a name, looked for in the folders
PRESET says below (never through a link out of them). worldClock's time zones go into a bash -c in services/WorldClock.qml,
which already quotes them; here they are also held to a time zone's own characters.

Widget positions stay in the preset's own coordinates (background.widgets.canvas); each screen scales the room
around each widget to its own size, so widgets against an edge stay there on any screen shape.

Presets come from pctrade/end4-pCpresets, the main repo (installed as pctrade--<name>, as end4-pC does), and from third
parties, browsed and installed one at a time: Blapples/wallpapers (plain names; it can be taken out too) and any GitHub
repo you add (--add-source, installed as <owner>--<repo>--<name>). A preset of another repo that the main repo already has (the same
preset file, the same preview.png, or the same name with a picture in common) isn't listed, unless it's installed.

  tools/preset-import.py --catalog [--refresh] [--json]
                                             every preset of both sources, installed or not (from a list kept 6 h in
                                             ~/.cache/caelestia4/preset-catalog.json; --refresh: fetched again now;
                                             offline: the list kept, with "error" said)
  tools/preset-import.py --add-source LINK [--json]
                                             a public GitHub repo's presets (presets/<name>/, else <name>/, each one
                                             .json and a picture) added to the catalog, its duplicates skipped; kept in
                                             ~/.local/state/caelestia4/preset-sources.json if it has any new one
  tools/preset-import.py --remove-source OWNER/REPO
                                             that repo out of the catalog (its installed presets stay)
  tools/preset-import.py --thumbs [NAME...]  the catalog's preview pictures, small, into ~/.cache/caelestia4/preset-thumbs
                                             ("thumb NAME" said as each one is ready)
  tools/preset-import.py --install NAME      that preset into the library (with the Blapples wallpapers it uses); not applied
  tools/preset-import.py --update [NAME]     that installed preset (all of them without NAME) fetched again: files you
                                             changed are kept (--sync: the same, all of them)
  tools/preset-import.py --sync REPO_DIR     every preset and wallpaper of a clone of Blapples/wallpapers, installed
  tools/preset-import.py --uninstall NAME    that preset out of the library, with its kept dock pins (its pictures are
                                             left)
  tools/preset-import.py --list [--json]     the installed presets (--json: for Nexus > Wallpaper & style > Presets;
                                             "ownPins": dock pins changed on the dock are kept for it)
  tools/preset-import.py PRESET [--mode light|dark] [--wallpapers DIR] [--dry-run]
  tools/preset-import.py --next | --previous the installed preset after (before) the one applied last, in --list's
                                             order, round the end (Ctrl+Super+P / Ctrl+Super+Shift+P); a press while
                                             one is still being applied is dropped
  tools/preset-import.py --undo              what the last preset changed put back as it was before it, also where you
                                             changed it again since (as --disable does); everything else stays
  tools/preset-import.py --workspace WS      the preset workspace WS was given, applied (the shell runs it on a switch
                                             to WS, with background.workspacePresets on): no backup, nothing said,
                                             and nothing done while another apply runs (exit 75: asked again)
  tools/preset-import.py --forget [WS]       WS's preset forgotten (all workspaces' without WS)
  tools/preset-import.py --save-layout       the desktop widgets' places, sizes and which ones are on, as changed on the
                                             desktop, into the preset applied last (the shell runs it after a change)
  tools/preset-import.py --settle-layout     "Use its layout too" decided once, from what a version without it left: on
                                             when a preset's bar was in use (settle_layout()). The shell runs it at
                                             start, and every command that changes the settings does it first
  tools/preset-import.py --disable           presets off: your own desktop back (wallpaper, widgets, lock wallpaper,
                                             avatar, banner, colours, light / dark) and presets refused until --enable
  tools/preset-import.py --enable            presets on: your desktop as it is now kept as your own, and the preset that
                                             was on when they were turned off applied again
  tools/preset-import.py --set-pins NAME [APP...]
                                             these app ids (desktop entry names) kept as installed preset NAME's dock
                                             pins, used over its own from its next apply (none given: an empty dock);
                                             ~/.local/state/caelestia4/dock-pins.json
  tools/preset-import.py --reset-pins NAME   NAME's own dock pins again from its next apply (Nexus applies NAME again
                                             at once when it's the preset in use)

With background.workspacePresets on (Nexus > Wallpaper & style > Presets), a preset applied (Nexus,
Ctrl+Super+P, here) is the workspace's it was picked on from then on: preset-workspaces.json, next to preset-current;
an undo puts the workspaces' presets back as they were before it.

With background.presetsEnabled off (--disable), applying, --next / --previous, --workspace, --undo and --save-layout do
nothing ("presets are off"). Your own desktop is ~/.local/state/caelestia4/preset-own.json (only what presets change),
taken by --enable; the first --disable takes it from the oldest preset backup (the desktop before presets were used).

An avatar you set yourself (a ~/.face that no preset put there) is never lost: before a preset's avatar, an undo or
presets off replaces or removes it, a copy goes to ~/.local/state/caelestia4/own-faces/ (the same picture once).

PRESET is an installed preset's name or a folder holding <name>.json and meta.json. Its pictures are looked for in
its folder, in --wallpapers (default: two levels up, the root of a clone of Blapples/wallpapers), in the Blapples
wallpapers and in the other presets (presets share pictures).

The pictures aren't licensed for sharing: they're copied to this computer only (Pictures/Wallpapers/Blapples and
Pictures/Wallpapers/presets/<name>), never into the repo.

GitHub allows 60 listings an hour without a token: GITHUB_TOKEN / GH_TOKEN, else `gh auth token`, is used when there is
one (never printed). For tests only: PRESET_IMPORT_PICTURES and PRESET_IMPORT_FACE stand for Pictures and ~/.face.
"""
import argparse
import concurrent.futures
import contextlib
import copy
import datetime
import fcntl
import filecmp
import hashlib
import http.client as http_client
import importlib.util
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")  # where the shell reads and writes its config
II_CONFIG = CONFIG / "illogical-impulse/config.json"
SHELL_CONFIG = CONFIG / "caelestia/shell.json"
LOCKWALL = CONFIG / "hypr/hyprlock/lockwall.conf"
FACE = Path(os.environ.get("PRESET_IMPORT_FACE") or HOME / ".face")  # PRESET_IMPORT_FACE: tests only
# XDG_*_HOME set but empty counts as unset (the XDG spec; the shell's DockPins reads the same files that way), not
# as a path relative to wherever this runs
STATE_HOME = Path(os.environ.get("XDG_STATE_HOME") or HOME / ".local/state")
STATE = STATE_HOME / "caelestia4/preset-backups"
CHANGED = "preset-changed.json"  # in each backup: which of the things presets change its preset did change, for --undo
CURRENT = STATE.parent / "preset-current"  # the name of the preset applied last (kept in each backup, for --undo)
# the same name again when that preset came from the library, missing when it came from a folder given by path (whose
# name can be an installed preset's too): the dock keeps pins changed by hand only for a library preset (DockPins.qml)
CURRENT_LIBRARY = STATE.parent / "preset-current-library"
# the wallpaper that preset brought (empty: none), so that one that changes by itself leaves it alone
# (services/WallpaperShuffle.qml); missing after a preset applied before there was this file
CURRENT_WALLPAPER = STATE.parent / "preset-wallpaper"
WORKSPACES = STATE.parent / "preset-workspaces.json"  # {workspace name: preset}, with background.workspacePresets on
LAST = STATE.parent / "preset-last"  # the preset that was on when presets were turned off (--enable applies it again)
OWN = STATE.parent / "preset-own.json"  # your own desktop, for presets off: only what presets change
OWN_FACE = STATE.parent / "preset-own.face"  # and your own avatar (none: there was no ~/.face)
# the sha256 of the avatar a preset put in ~/.face last (kept in each backup, for --undo). A ~/.face with other contents
# is one you set yourself: keep_face() puts a copy in OWN_FACES before it is replaced or removed
PRESET_FACE = STATE.parent / "preset-face"
OWN_FACES = STATE.parent / "own-faces"  # those copies, each named by the start of its sha256: the same picture once
CAELESTIA_SCHEME = STATE_HOME / "caelestia/scheme.json"  # caelestia-cli's scheme: its "mode" is light / dark now
BUSY = 75  # --workspace while another apply runs: EX_TEMPFAIL, the shell asks again


def _xdg_pictures() -> str:
    # xdg-user-dir is in xdg-user-dirs, which a minimal install may lack: without it, ~/Pictures (as
    # random-wallpaper.sh does) instead of failing at import, before any argument is read
    try:
        return subprocess.run(["xdg-user-dir", "PICTURES"], capture_output=True, text=True).stdout.strip()
    except OSError:
        return ""


PICTURES = Path(os.environ.get("PRESET_IMPORT_PICTURES")  # PRESET_IMPORT_PICTURES: tests only
                or _xdg_pictures()
                or HOME / "Pictures")
LIBRARY = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share") / "caelestia4/presets"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache") / "caelestia4"
CATALOG = CACHE / "preset-catalog.json"  # both sources' presets, as GitHub listed them last
CATALOG_AGE = 6 * 3600  # listed again after this (or with --refresh)
CATALOG_RETRY = 600  # a source that couldn't be listed isn't asked again before this (unless --refresh)
WIDGET_INFO = CACHE / "preset-widgets.json"  # the widgets of presets not installed, from their json (--thumbs)
THUMBS = CACHE / "preset-thumbs"
STAGING = CACHE / "preset-staging"  # a preset being downloaded, before it goes into the library
THUMB_WIDTH = 480
ADDED_SOURCES = STATE.parent / "preset-sources.json"  # the repos added by link: [{repo, branch}]
MAX_ADDED_PREVIEW = 50 << 20  # what a repo someone added may ask this computer to fetch
MAX_ADDED_PRESET = 1 << 30
MAX_ADDED_JSON = 5 << 20
MAX_ADDED_FOLDERS = 500  # each one's .json is fetched to check it
MAX_NAME_BYTES = 200  # a file name is 255 at most, and the library's has a prefix and temp names add to it
BLAPPLES_PICS = PICTURES / "Wallpapers/Blapples"
SWITCHWALL = CONFIG / "quickshell/ii/scripts/colors/switchwall.sh"
IMAGE_TYPES = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".avif"}
VIDEO_TYPES = {".mp4", ".webm", ".mkv", ".mov", ".avi"}  # a wallpaper can be one (switchwall.sh)
COMMUNITY = "pctrade--"  # the community's presets in the library (end4-pC names them so too)
# where presets come from (end4-pC's PresetsOnline): Blapples' use pictures at the top of the repo by name, the
# community's are whole in their folders; their authors are in a branch of their own
REPO = re.compile(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})/(?!\.+$)[A-Za-z0-9._-]{1,100}")
BRANCH = re.compile(r"[A-Za-z0-9._][A-Za-z0-9._/-]{0,200}")
# the main repo for presets (its id "community": what end4-pC calls it, in the kept catalog) and the third parties that
# come with the shell; others are added by link. A third party's copy of a main repo's preset is a duplicate
MAIN_SOURCE = {"id": "community", "repo": "pctrade/end4-pCpresets", "branch": "main", "prefix": COMMUNITY,
               "authors": "gallery-data"}
BLAPPLES = {"id": "blapples", "repo": "Blapples/wallpapers", "branch": "main", "prefix": "", "rootWallpapers": True,
            "author": "Blapples"}

# end4-pC widgets this shell has (modules/caelestia/background/pcwidgets)
WIDGETS = ["clock", "weather", "calendar", "media", "customImage", "userCard", "worldClock", "resources", "notes", "timers",
           "todo", "images", "imageCard", "sticker", "customText", "visualizer"]
# end4-pC's visualizer defaults: most presets keep only enable and a place, and a style left from the preset before
# (an aurora, a ring) mustn't stay on
VISUALIZER_DEFAULTS = {"z": -1000, "style": "bars", "colorSource": "theme", "sensitivity": 1, "height": 260, "ringSize": 380}
# what a preset's widget may set, and of what kind: background.widgets in modules/common/Config.qml, field for field
# (tools/tests/preset-import checks the two match). Anything else in a preset's widget is left out, and so is a value
# of the wrong kind: a preset is someone else's file, from any repo, the main one too.
#   bool, num (at most MAX_NUMBER either way), ("num", lo, hi) (the same, then brought into lo..hi: the min and max
#   of the field in Nexus's registry, which the tests check; a cookie with a million sides would hang the shell), name (a short string: a style, a font, a shape), color ("" or a colour
#   name or #hex), text (shown as it is: nothing shaped like a tag and no entities, which Qt's Text would read as rich
#   text, with <img> fetching any URL), zones (worldClock: services/WorldClock.qml quotes them for its bash -c; as well,
#   only a tz name's own characters), picture (a name: found in the preset's folder by apply's picture(), never the
#   path the preset says)
PLACED = {"enable": "bool", "placementStrategy": "name", "x": "num", "y": "num", "z": "num"}
WIDGET_FIELDS = {
    "clock": {**PLACED, "showOnlyWhenLocked": "bool", "style": "name", "color": "color", "styleLocked": "name",
              "cookie": {"aiStyling": "bool", "sides": ("num", 3, 40), "dialNumberStyle": "name", "hourHandStyle": "name",
                         "minuteHandStyle": "name", "secondHandStyle": "name", "dateStyle": "name",
                         "timeIndicators": "bool", "hourMarks": "bool", "dateInClock": "bool",
                         "constantlyRotate": "bool", "useSineCookie": "bool"},
              "digital": {"adaptiveAlignment": "bool", "showDate": "bool", "animateChange": "bool", "vertical": "bool",
                          "font": {"family": "name", "weight": ("num", 100, 1000), "width": ("num", 25, 150),
                                   "size": ("num", 30, 300), "roundness": ("num", 0, 100)}},
              "daily": {"variant": "name"},
              "pixel": {"orientation": "name"},
              "quote": {"enable": "bool", "text": "text", "followClock": "bool"}},
    "weather": {**PLACED, "sizeMode": "name", "expanded": "bool"},
    "calendar": {**PLACED, "sizeMode": "name"},
    "media": {**PLACED, "showControls": "bool", "showLyrics": "bool", "showTitles": "bool", "backgroundShape": "name",
              "sizeMode": "name"},
    "customImage": {**PLACED, "path": "picture", "shape": "name", "size": ("num", 80, 800)},
    "userCard": {**PLACED, "sizeMode": "name"},
    "worldClock": {**PLACED, "timezones": "zones", "sizeMode": "name", "vertical": "bool", "clockCount": ("num", 1, 4)},
    "resources": {**PLACED, "vertical": "bool"},
    "notes": dict(PLACED),
    "timers": {**PLACED, "vertical": "bool"},
    "todo": dict(PLACED),
    "images": dict(PLACED),
    "imageCard": {**PLACED, "path": "picture", "sizeMode": "name"},
    "sticker": {**PLACED, "path": "picture", "size": ("num", 60, 800), "rotation": ("num", -180, 180),
                "outlineColor": "color", "outlineWidth": ("num", 0, 24)},
    "customText": {**PLACED, "content": "text", "fontFamily": "name", "fontSize": ("num", 12, 400), "color": "color",
                   "alignment": "name", "shadow": "bool"},
    "visualizer": {**PLACED, "style": "name", "colorSource": "name", "sensitivity": ("num", 0.3, 3),
                   "height": ("num", 80, 600), "ringSize": ("num", 200, 900)},
}
MAX_NUMBER = 1e6  # a place or size on the canvas is a few thousand at most
MAX_TEXT = 2000
TIMEZONE = re.compile(r"[A-Za-z0-9_+-]{1,40}(?:/[A-Za-z0-9_+-]{1,40}){0,2}")
# the canvas end4-pC presets are authored on (the preset format's, not a screen's): widget x / y are pixels on it
PRESET_CANVAS = {"width": 1920, "height": 1080}
# what moving, resizing and turning a desktop widget with the mouse changes (--save-layout): where it is, which one is on
# top, its size (a step or pixels) and angle, and whether a strip of cards stands up
LAYOUT_FIELDS = ("x", "y", "z", "sizeMode", "size", "rotation", "vertical", "ringSize")
LOCKWALL_DEFAULT = "# caelestia4: a lock screen wallpaper of its own. Empty = the desktop wallpaper (colors.conf, from matugen).\n"
# what a preset changes, so what presets off puts back (preset-own.json): in the shell's config, in Caelestia's, and
# besides them the lock wallpaper (lockwall.conf), ~/.face and light / dark
OWN_II = (("background", "widgets"), ("background", "wallpaperPath"), ("background", "lockWall"),
          ("sidebar", "bannerImage"), ("appearance", "palette", "type"), ("appearance", "palette", "accentColor"))
OWN_SHELL = (("background", "visualiser", "enabled"), ("background", "desktopClock", "enabled"))
MISSING = object()
# a field your own desktop didn't have: the shell's default written out, never the key taken away (the running shell's
# JsonAdapter keeps the value it had for a key that's gone from the file, and writes it back)
OWN_DEFAULTS = {"background.lockWall": "", "sidebar.bannerImage": "", "appearance.palette.type": "auto",
                "appearance.palette.accentColor": "", "background.visualiser.enabled": False,
                "background.desktopClock.enabled": False}


# --- the preset's end-4 bar and dock -----------------------------------------------------------------------------------
# One bar on screen at a time: the shell draws end-4's bar (modules/end4pc) only while panelFamily is "ii" and the
# person's "Use its layout too" is on (background.usePresetLayout, never written by an apply: settle_layout()), and
# Caelestia's bar otherwise. apply() writes "ii" only for a preset that carries a bar this shell can draw (bar_family()),
# and always writes the whole end4pc tree with every leaf filled in: a key left out of the file keeps its last value in
# the running shell's JsonAdapter, so one preset's dock position or layout would stay on for the next preset.
#
# Config.qml's end4pc defaults, leaf for leaf. A copy, because this script is deployed without tools/; the preset-import
# test checks it against Config.qml (refresh it with: python3 -I tools/tests/end4pc-config/run.py --emit-defaults)
END4PC_DEFAULTS = {
    "bar": {
        "autoHide": {
            "enable": False, "hoverRegionWidth": 2, "pushWindows": False,
            "showWhenPressingSuper": {"delay": 140, "enable": True},
        },
        "battery": {"showCharging": True, "showPercentage": True, "style": "bar"}, "borderless": "pills",
        "bottom": False, "centerOnlyReserveFrame": False, "cornerStyle": 0,
        "divider": {"spacing": 20, "style": "rect"},
        "dynamicIsland": {
            "leftWidget": "none", "rightWidget": "none", "showMediaControls": False, "visualizerStyle": "dots",
        },
        "floatStyleShadow": True, "followFrameColor": False, "frameColor": "black", "frameThickness": 4,
        "groupColor": "layer1", "indicators": {"notifications": {"showUnreadCount": False}},
        "layouts": {
            "leftLayout": ["launcherButton", "workspaces", "activeWindow"], "middleLayout": ["clockWidget"],
            "rightLayout": ["sysTray", "utilButtons", "systemIcons", "powerButton"],
        },
        "media": {"alwaysVisible": False, "maxWidth": 280, "minWidth": 100, "onlyTitle": False, "showLyrics": False},
        "resources": {
            "alwaysShowCpu": True, "alwaysShowCpuTemp": False, "alwaysShowDisk": False, "alwaysShowRam": True,
            "alwaysShowSwap": False, "cpuWarningThreshold": 90, "memoryWarningThreshold": 95, "showValue": False,
            "style": "filled", "swapWarningThreshold": 85,
        },
        "showBackground": True, "showFrame": False,
        "tooltips": {"clickToShow": False, "enable": True, "style": "default"},
        "utilButtons": {
            "showColorPicker": True, "showDarkModeToggle": False, "showKeyboardToggle": False,
            "showMicToggle": False, "showPerformanceProfileToggle": False, "showScreenRecord": False,
            "showScreenSnip": True, "showWallpaperToggle": True,
        },
        "verbose": True, "vertical": False, "widgetStyles": [],
        "workspaces": {
            "alwaysShowNumbers": True, "indicatorStyle": "dot", "monochromeIcons": True, "numberMap": ["1", "2"],
            "showAppIcons": False, "showNumberDelay": 300, "shown": 10, "style": "default", "useNerdFont": False,
        },
    },
    "dock": {
        "backgroundColor": "layer0", "borderColor": "layer0Border", "borderWidth": 1, "enable": False,
        "followFrameColor": False, "height": 60, "hoverRegionHeight": 2, "hoverToReveal": True, "iconSize": 33,
        "iconSpacing": 0, "magnification": 1.2, "magnify": False, "monochromeIcons": True,
        "pinnedApps": ["org.kde.dolphin", "kitty"], "pinnedOnStartup": False, "position": "bottom", "radius": 23,
        "scrollToCycleWindows": False, "showAppsButton": True, "showBackground": True, "showBorder": True,
        "showMedia": True, "showPinButton": True, "showPreviews": True, "showTooltips": True, "style": "float",
    },
}
# where a preset that doesn't set a key gets something other than Config.qml's default: window previews in the dock
# take a screencopy per window, and only a few presets ask for them
END4PC_PRESET_DEFAULTS = {("dock", "showPreviews"): False}
# every bar item id end4-pC knows (the widget list of its bar settings, modules/ii/settings/pages/BarConfig.qml at
# fdbcc08). Anything else in a layout is never a bar item, whatever repo the preset came from
BAR_ITEMS = frozenset({
    "activeWindow", "aiUsage", "avatar", "batteryIndicator", "bluetooth", "clockWidget", "divisor", "docktoPanel",
    "dynamicIsland", "hyprlandXkbIndicator", "launcherButton", "leftSidebarButton", "liveWallpaper", "media",
    "networkSpeed", "powerButton", "resources", "sysTray", "systemIcons", "updatesCount", "utilButtons", "visualizer",
    "weatherBar", "workspaces"})
# the ids the ported bar can draw: BarControl.qml's itemFiles map in modules/end4pc/bar and End4PcState.supportedItems
# must stay equal to this (tools/tests/preset-import pins the three). liveWallpaper is not ported
SUPPORTED_ITEMS = frozenset({
    "activeWindow", "avatar", "batteryIndicator", "bluetooth", "clockWidget", "divisor", "docktoPanel",
    "dynamicIsland", "hyprlandXkbIndicator", "launcherButton", "leftSidebarButton", "media", "networkSpeed", "powerButton", "resources",
    "sysTray", "systemIcons", "updatesCount", "utilButtons", "visualizer", "weatherBar", "workspaces"})
# known ids never taken from a preset (dropped without a word, as the keys Config.qml leaves out): aiUsage shows the
# usage of outside AI services
NEVER_ITEMS = frozenset({"aiUsage"})
# end-4's vertical bar is ported (modules/end4pc/verticalBar): a vertical preset gets it like any other end-4 bar. False
# again would give vertical presets the Caelestia bar (the shell loads the vertical bar for any end4pc.bar.vertical)
VERTICAL_SUPPORTED = True
# the dock is ported (End4PcState.dockPorted in the shell): a preset with end-4's bar and dock.enable gets its dock, and
# apply says so. False again would keep writing the dock's settings whole but never say a dock (the shell's constant
# is what really turns it off)
DOCK_SUPPORTED = True
REPEATABLE_ITEMS = frozenset({"visualizer", "divisor"})  # the only ids end4-pC lets the layouts hold more than once
# Ids that draw nothing of their own: a layout of only these is an empty bar, so it does not get end-4's bar
# (bar_family(); End4PcState.hasItems in the shell skips the same ids). The tray stays an item although it can be empty:
# it fills at any moment, and the bar must not come and go with it
SEPARATOR_ITEMS = frozenset({"divisor"})
# the island sits in the middle of a horizontal bar only (end4-pC's bar settings allow nothing else, and it draws
# nothing in a vertical bar): anywhere else it is left out and said (BarControl.allowedIn re-checks it in the shell)
MIDDLE_ONLY_ITEMS = frozenset({"dynamicIsland"})
LAYOUTS = ("leftLayout", "middleLayout", "rightLayout")
MAX_LAYOUT = 12  # ids in one layout (the longest a real preset has is 9)
# colour names: Appearance.getColorFromName's, the only names the end-4 bar and dock resolve
COLOR_NAMES = ("primary", "secondary", "tertiary", "primaryContainer", "secondaryContainer", "tertiaryContainer",
               "layer0", "layer1", "layer0Border", "black")
# a widget style's colours are looked up as Appearance.colors["col" + Name], so only names that exist there
STYLE_COLORS = COLOR_NAMES + ("transparent", "error", "errorContainer", "surfaceContainer")
BORDERLESS = ("pills", "segmented", "separated", "transparent")
# a dock pin: an app id (a desktop entry's name without .desktop). Pins are only ever launched through their desktop
# entry, never run as a command; still, nothing that could be a path or carry shell characters
APP_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,127}")
MAX_PINS = 32
MAX_STYLES = 64
# what a preset's end4pc value may be, as WIDGET_FIELDS has it for widgets, plus:
#   ("enum", values): one of these values, of the same type (cornerStyle 1, never 1.0 or True)
#   ("int", lo, hi): a whole number, brought into lo..hi (an int property in Config.qml)
#   ids (a layout, checked id by id against BAR_ITEMS), pins (dock pins, app by app), styles (widgetStyles, entry by
#   entry), labels (workspace names: at most 20 short lines of plain text, shown as they are)
WIDGET_STYLE_FIELDS = {"widget": ("enum", tuple(sorted(BAR_ITEMS))), "mode": ("enum", BORDERLESS),
                       "color": ("enum", STYLE_COLORS), "borderColor": ("enum", STYLE_COLORS),
                       "radius": ("num", 0, 100), "borderWidth": ("num", 0, 20), "padding": ("num", 0, 40)}
BAR_FIELDS = {
    "autoHide": {"enable": "bool", "hoverRegionWidth": ("int", 0, 50), "pushWindows": "bool",
                 "showWhenPressingSuper": {"delay": ("int", 0, 2000), "enable": "bool"}},
    "battery": {"showCharging": "bool", "showPercentage": "bool",
                "style": ("enum", ("bar", "ios", "macos", "windows", "ring", "icon", "number"))},
    "borderless": ("enum", BORDERLESS),
    "bottom": "bool",
    "centerOnlyReserveFrame": "bool",
    "cornerStyle": ("enum", (0, 1, 2, 3, 4, 5, 6)),
    "divider": {"spacing": ("int", 0, 200), "style": ("enum", ("rect", "dot", "space"))},
    # the island's side widgets are names of bar files: the four end4-pC offers for each side, nothing else
    "dynamicIsland": {"leftWidget": ("enum", ("none", "clockWidget", "weatherBar", "updatesCount")),
                      "rightWidget": ("enum", ("none", "systemIcons", "sysTray", "utilButtons")),
                      "showMediaControls": "bool", "visualizerStyle": ("enum", ("wave", "dots", "none"))},
    "floatStyleShadow": "bool",
    "followFrameColor": "bool",
    "frameColor": ("enum", COLOR_NAMES),
    "frameThickness": ("num", 0, 32),
    "groupColor": ("enum", COLOR_NAMES),
    "indicators": {"notifications": {"showUnreadCount": "bool"}},
    "layouts": {name: "ids" for name in LAYOUTS},
    "media": {"alwaysVisible": "bool", "maxWidth": ("int", 50, 1000), "minWidth": ("int", 0, 1000),
              "onlyTitle": "bool", "showLyrics": "bool"},
    "resources": {"alwaysShowCpu": "bool", "alwaysShowCpuTemp": "bool", "alwaysShowDisk": "bool",
                  "alwaysShowRam": "bool", "alwaysShowSwap": "bool", "cpuWarningThreshold": ("int", 0, 100),
                  "memoryWarningThreshold": ("int", 0, 100), "showValue": "bool",
                  "style": ("enum", ("filled", "outline", "text")), "swapWarningThreshold": ("int", 0, 100)},
    "showBackground": "bool",
    "showFrame": "bool",
    "tooltips": {"clickToShow": "bool", "enable": "bool", "style": ("enum", ("default", "morph"))},
    "utilButtons": {k: "bool" for k in ("showColorPicker", "showDarkModeToggle", "showKeyboardToggle", "showMicToggle",
                                        "showPerformanceProfileToggle", "showScreenRecord", "showScreenSnip",
                                        "showWallpaperToggle")},
    "verbose": "bool",
    "vertical": "bool",
    "widgetStyles": "styles",
    "workspaces": {"alwaysShowNumbers": "bool", "indicatorStyle": ("enum", ("dot", "icon")), "monochromeIcons": "bool",
                   "numberMap": "labels", "showAppIcons": "bool", "showNumberDelay": ("int", 0, 5000),
                   "shown": ("int", 1, 20), "style": ("enum", ("default", "gnome", "dots", "ticks")),
                   "useNerdFont": "bool"},
}
DOCK_FIELDS = {
    "backgroundColor": ("enum", COLOR_NAMES), "borderColor": ("enum", COLOR_NAMES), "borderWidth": ("num", 0, 10),
    "enable": "bool", "followFrameColor": "bool", "height": ("num", 30, 200), "hoverRegionHeight": ("num", 0, 50),
    "hoverToReveal": "bool", "iconSize": ("num", 16, 128), "iconSpacing": ("num", 0, 64),
    "magnification": ("num", 1, 3), "magnify": "bool", "monochromeIcons": "bool", "pinnedApps": "pins",
    "pinnedOnStartup": "bool", "position": ("enum", ("bottom", "left", "right")), "radius": ("num", 0, 100),
    "scrollToCycleWindows": "bool", "showAppsButton": "bool", "showBackground": "bool", "showBorder": "bool",
    "showMedia": "bool", "showPinButton": "bool", "showPreviews": "bool", "showTooltips": "bool",
    "style": ("enum", ("float", "hug")),
}
END4PC_FIELDS = {"bar": BAR_FIELDS, "dock": DOCK_FIELDS}
# what presets off puts back for the bar: always the Caelestia bar and the defaults tree (disable() writes these, never
# a value kept as "your own": nothing but a preset sets them)
PRESET_BAR = {("panelFamily",): "caelestia", ("end4pc",): END4PC_DEFAULTS}
OWN_II += tuple(PRESET_BAR)
OWN_DEFAULTS.update({".".join(path): default for path, default in PRESET_BAR.items()})
# dock pins the owner changed by hand, kept per installed preset (outside config.json, so an apply doesn't reset them):
# {"version": 1, "presets": {preset name: [app id, ...]}}. apply() prefers them over the preset's own pinnedApps.
# Written by --set-pins / --reset-pins (the end-4 dock calls those), read by stored_pins(); both check every pin alike
DOCK_PINS = STATE.parent / "dock-pins.json"
MAX_PIN_PRESETS = 500
MAX_PINS_FILE = 1 << 20  # bytes: 500 presets of 32 long pins fit in well under this


class NetError(Exception):
    """GitHub couldn't be reached, or said no: one line, for the person and for Nexus (code: GitHub's, if it answered;
    limited: its limit of listings)"""

    def __init__(self, message, code=0, limited=False):
        super().__init__(message)
        self.code, self.limited = code, limited


class SourceError(Exception):
    """A repo that can't be added. code: for Nexus's own words"""

    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


class Progress:
    """stdout, line by line: a reader that's gone (`| head`, Nexus closed) doesn't stop an apply half-way"""
    def __init__(self, out):
        self.out = out

    def _gone(self):
        os.dup2(os.open(os.devnull, os.O_WRONLY), self.out.fileno())

    def write(self, s):
        try:
            return self.out.write(s)
        except BrokenPipeError:
            self._gone()
            return self.out.write(s)

    def flush(self):
        try:
            self.out.flush()
        except BrokenPipeError:
            self._gone()
            self.out.flush()

    def __getattr__(self, name):
        return getattr(self.out, name)


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


@contextlib.contextmanager
def held(lock_name, wait=True):
    """A lock in the state folder, held for the with: True, or False when wait is off and it's taken"""
    STATE.parent.mkdir(parents=True, exist_ok=True)
    with open(STATE.parent / lock_name, "w") as f:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
        except BlockingIOError:
            yield False
            return
        yield True


def save(path, data):
    mode = None
    if path in (II_CONFIG, SHELL_CONFIG):
        # the person's two settings files, as the shell's own writes leave them: one kept elsewhere and linked (a
        # dotfiles folder) stays a link, and the file it points at is the one replaced; one closed to others stays so.
        # Only these two: a link inside a preset's folder must never lead a write out of it
        path = Path(os.path.realpath(path))
        with contextlib.suppress(OSError):
            mode = stat.S_IMODE(path.stat().st_mode)
    path.parent.mkdir(parents=True, exist_ok=True)
    # a tmp of this process's own: --thumbs and --catalog (no lock) may write the same cache file as an install
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            if mode is not None:
                os.fchmod(f.fileno(), mode)
            json.dump(data, f, ensure_ascii=False, indent=2)
            f.write("\n")
        os.replace(tmp, path)
    except BaseException:
        # the rename failed (a folder in the way, a full disk) or never came: no half-written tmp left behind
        with contextlib.suppress(OSError):
            tmp.unlink()
        raise


def keep_face(new=None):
    """A copy of ~/.face in OWN_FACES before `new` takes its place (None: before it is removed), unless it is that
    picture already or the avatar a preset put there (PRESET_FACE). No record of a preset's, as after an older
    version: it counts as yours. Of a link: what it leads to. A copy that can't be made raises, so the caller stops
    with ~/.face as it is"""
    if not FACE.is_file() or (new and filecmp.cmp(FACE, new, shallow=False)):
        return
    data = FACE.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    try:
        if PRESET_FACE.read_text().strip() == digest:
            return
    except (OSError, ValueError):
        pass
    dst = OWN_FACES / digest[:16]
    if dst.is_file() and dst.read_bytes() == data:
        return
    OWN_FACES.mkdir(parents=True, exist_ok=True)
    # whole or not at all: a copy cut off halfway must not be taken for the picture the next time
    tmp = dst.with_name(f".{dst.name}.{os.getpid()}.tmp")
    try:
        tmp.write_bytes(data)
        os.replace(tmp, dst)
    except BaseException:
        with contextlib.suppress(OSError):
            tmp.unlink()
        raise
    print(f"your own avatar (~/.face) is kept as {dst}")


def replace_face(src, preset=False):
    """The only place that writes or removes ~/.face. `src` takes its place (None: there was none, so it goes), after
    keep_face(). preset: `src` is a preset's avatar, which the next call then knows not to keep"""
    keep_face(src)
    if src is None:
        FACE.unlink(missing_ok=True)
        return
    # whole, in one rename, with a new mtime: the shell's avatars reload when ~/.face changes, and a file still being
    # written over (or one as old as the last avatar, every preset's pictures are) would show half or none of it
    tmp = FACE.with_name(FACE.name + ".tmp")
    shutil.copyfile(src, tmp)
    os.chmod(tmp, 0o644)
    os.replace(tmp, FACE)
    if preset:
        # after the picture: cut off in between, the worst is one copy too many the next time
        STATE.parent.mkdir(parents=True, exist_ok=True)
        PRESET_FACE.write_text(hashlib.sha256(FACE.read_bytes()).hexdigest() + "\n")


def inside(p, d):
    """p is a file in d once links are followed: a link in a preset's folder (a clone's, say) to ~/.ssh/... isn't"""
    try:
        return p.is_file() and p.resolve().is_relative_to(d.resolve())
    except (OSError, RuntimeError):  # a loop of links
        return False


def find_picture(name, dirs):
    for d in dirs:
        p = d / name
        if inside(p, d):
            return p
    return None


def good_value(kind, v):
    """v is something a preset may set as this kind of field (WIDGET_FIELDS)"""
    def plain(s, limit, lines=False):
        return isinstance(s, str) and len(s) <= limit \
            and all(ord(c) >= 32 and c != "\x7f" or (lines and c in "\n\t") for c in s)
    if isinstance(kind, tuple) and kind[0] == "enum":
        # the same type as well: True == 1 and 1.0 == 1 in Python, but not in what the shell does with them
        return any(type(v) is type(x) and v == x for x in kind[1])
    # ("int", lo, hi): a whole number; the range is clean_widget's. A whole float (5.0) is refused, as the shell's int
    # properties are written by JsonAdapter as ints; only a preset edited by hand would carry one
    if isinstance(kind, tuple) and kind[0] == "int":
        return isinstance(v, int) and not isinstance(v, bool) and -MAX_NUMBER <= v <= MAX_NUMBER
    if isinstance(kind, tuple):  # ("num", lo, hi): the range is clean_widget's
        kind = kind[0]
    if kind == "bool":
        return isinstance(v, bool)
    if kind == "num":
        # compared, never turned into a float: a 400-digit number is an int too big for one. NaN and inf compare false
        return isinstance(v, (int, float)) and not isinstance(v, bool) and -MAX_NUMBER <= v <= MAX_NUMBER
    if kind == "name":
        return plain(v, 200)
    if kind == "color":
        return isinstance(v, str) and bool(re.fullmatch(r"#?[A-Za-z0-9]{0,32}", v))
    if kind == "text":
        # Qt reads a string with a tag or an entity in its first line as rich text, and its parser skips the spaces
        # after a "<": so nothing shaped like a tag at all, and no entity ("1 < 2" and "Rock & roll" are fine)
        return plain(v, MAX_TEXT, lines=True) and not re.search(r"<[^<>]*>|&#?\w+;", v)
    if kind == "zones":
        return isinstance(v, list) and len(v) <= 8 and all(
            isinstance(z, str) and TIMEZONE.fullmatch(z) and ".." not in z for z in v)
    if kind == "picture":
        return isinstance(v, str)
    # end4pc lists: the length here, each entry by clean_end4pc (one bad id or pin doesn't cost the rest)
    if kind == "ids":
        return isinstance(v, list) and len(v) <= MAX_LAYOUT
    if kind == "pins":
        return isinstance(v, list) and len(v) <= MAX_PINS
    if kind == "styles":
        return isinstance(v, list) and len(v) <= MAX_STYLES
    if kind == "labels":
        # workspace names, shown as they are: short single lines of plain text, as "text" is. Also no control or
        # format characters and no line or paragraph separators (Unicode Cc, Cf, Zl, Zp): Qt lays U+2028 out as a
        # line break, and a direction override or a zero-width character would make a label read other than it is
        return isinstance(v, list) and len(v) <= 20 and all(
            isinstance(s, str) and len(s) <= 16 and good_value("text", s)
            and not any(unicodedata.category(c) in ("Cc", "Cf", "Zl", "Zp") for c in s)
            for s in v)
    return False


def clean_widget(key, entry, fields=None, where=None):
    """(a preset's widget with only what WIDGET_FIELDS allows, the values left out for being of the wrong kind, the
    numbers brought into their field's range, each said in a line). Fields this shell doesn't have (end4-pC's own) are
    left out without a word"""
    fields = WIDGET_FIELDS[key] if fields is None else fields
    where = where or key
    out, bad, moved = {}, [], []
    for k, v in entry.items():
        kind = fields.get(k)
        if kind is None:
            continue
        if isinstance(kind, dict):
            if isinstance(v, dict):
                out[k], more, more_moved = clean_widget(key, v, kind, f"{where}.{k}")
                bad += more
                moved += more_moved
            else:
                bad.append(f"{where}.{k}")
        elif good_value(kind, v):
            out[k] = list(v) if isinstance(v, list) else v
            if isinstance(kind, tuple) and kind[0] in ("num", "int") and not kind[1] <= v <= kind[2]:
                out[k] = kind[1] if v < kind[1] else kind[2]
                moved.append(f"{where}.{k} ({v} is outside {kind[1]} to {kind[2]}: {out[k]} instead)")
        else:
            bad.append(f"{where}.{k}")
    return out, bad, moved


def merge_into(into, over):
    """over's leaves onto into, nested dicts merged key by key"""
    for k, v in over.items():
        if isinstance(v, dict) and isinstance(into.get(k), dict):
            merge_into(into[k], v)
        else:
            into[k] = v


def pin_key(name):
    """A preset name the pin store may be keyed by: an installed preset's folder name"""
    return safe_name(name) and len(name.encode()) <= MAX_NAME_BYTES


def clean_pins(pins):
    """(the entries of a pin list that are app ids, without repeats; the indexes of those that aren't). (None, []) for
    something that isn't a list of at most MAX_PINS. The preset's pinnedApps, the pin store and --set-pins all go
    through this, so a pin is held to the same rule wherever it comes from"""
    if not good_value("pins", pins):
        return None, []
    kept, bad = [], []
    for i, p in enumerate(pins):
        if isinstance(p, str) and APP_ID.fullmatch(p) and ".." not in p:
            if p not in kept:
                kept.append(p)
        else:
            bad.append(i)
    return kept, bad


def clean_styles(styles, bad, moved):
    """bar.widgetStyles entry by entry (WIDGET_STYLE_FIELDS): an entry needs a known widget and bar style to be kept,
    and the first one for a widget and style wins, as in end4-pC. What's left out goes into bad and moved"""
    out, keys = [], set()
    for i, entry in enumerate(styles):
        where = f"bar.widgetStyles[{i}]"
        if not isinstance(entry, dict):
            bad.append(where)
            continue
        if isinstance(entry.get("widget"), str) and entry["widget"] in NEVER_ITEMS:
            continue  # the style of a bar item never taken: quietly, as the item itself
        style, more, more_moved = clean_widget("widgetStyles", entry, WIDGET_STYLE_FIELDS, where)
        bad += more
        moved += more_moved
        key = (style.get("widget"), style.get("mode"))
        if None in key:
            if not more:
                bad.append(where)
            continue
        if key not in keys:
            keys.add(key)
            out.append(style)
    return out


def clean_end4pc(preset, supported=None):
    """(the preset's bar and dock as the shell's end4pc, info). The tree is whole: END4PC_DEFAULTS (with
    END4PC_PRESET_DEFAULTS) under every value the preset sets well, so nothing of the last preset stays. The layouts
    are always the preset's own (none: empty), never Config.qml's example, and hold only ids in supported
    (SUPPORTED_ITEMS; tests pass others). info: {"bad": paths left out (as clean_widget says them; list entries by
    index, so nothing of the preset's text is echoed), "moved": numbers brought into range, "unported": ids the shell
    knows but can't draw yet}"""
    supported = SUPPORTED_ITEMS if supported is None else supported
    tree = copy.deepcopy(END4PC_DEFAULTS)
    for path, value in END4PC_PRESET_DEFAULTS.items():
        put(tree, path, copy.deepcopy(value))
    bad, moved, unported, clean = [], [], [], {}
    for part, fields in END4PC_FIELDS.items():
        given = preset.get(part, MISSING)
        if given is MISSING:
            continue
        if not isinstance(given, dict):
            bad.append(part)
            continue
        clean[part], more, more_moved = clean_widget(part, given, fields, part)
        bad += more
        moved += more_moved
    if (pins := dig(clean, ("dock", "pinnedApps"))) is not MISSING:
        clean["dock"]["pinnedApps"], wrong = clean_pins(pins)
        bad += [f"dock.pinnedApps[{i}]" for i in wrong]
    if (styles := dig(clean, ("bar", "widgetStyles"))) is not MISSING:
        clean["bar"]["widgetStyles"] = clean_styles(styles, bad, moved)
    layouts, seen = {}, set()
    vertical = dig(clean, ("bar", "vertical")) is True
    for name in LAYOUTS:
        raw = dig(clean, ("bar", "layouts", name))
        layouts[name] = []
        for i, item in enumerate([] if raw is MISSING else raw):
            where = f"bar.layouts.{name}[{i}]"
            if not isinstance(item, str) or item not in BAR_ITEMS:
                bad.append(where)  # not a bar item: a path, a file name, anything else
                continue
            if item in NEVER_ITEMS:
                continue
            if (item in MIDDLE_ONLY_ITEMS and (name != "middleLayout" or vertical)
                    or item in seen and item not in REPEATABLE_ITEMS):
                bad.append(where)
                continue
            seen.add(item)
            if item not in supported:
                if item not in unported:
                    unported.append(item)
                continue
            layouts[name].append(item)
    merge_into(tree, clean)
    tree["bar"]["layouts"] = layouts
    return tree, {"bad": bad, "moved": moved, "unported": unported}


def bar_family(ii, preset, tree, unported, vertical_supported=None):
    """("ii" or "caelestia", why not end-4's bar): end-4's bar only with presets on, for a preset that carries one
    (end4-pC's panelFamily "ii" and a bar), drawn from at least one item the shell has, and vertical only while the
    vertical bar is ported (vertical_supported: VERTICAL_SUPPORTED, now True; tests pass others). tree: clean_end4pc's"""
    vertical_ok = VERTICAL_SUPPORTED if vertical_supported is None else vertical_supported
    if not presets_on(ii):
        return "caelestia", "presets are off"
    if preset.get("panelFamily") != "ii" or not isinstance(preset.get("bar"), dict):
        return "caelestia", "the preset has no end-4 bar"
    # Unreachable in the shell since VERTICAL_SUPPORTED is True; kept so the tests can still pin the fallback (and a
    # future switch-off of the vertical bar falls back the same way) through vertical_supported=False
    if tree["bar"]["vertical"] and not vertical_ok:
        return "caelestia", "its vertical bar isn't ported yet"
    if not any(item not in SEPARATOR_ITEMS for name in LAYOUTS for item in tree["bar"]["layouts"][name]):
        return "caelestia", "its bar items aren't ported yet" if unported else "its bar has no items"
    return "ii", ""


def arranged(ii):
    """Do these settings hold a bar that a preset arranged? panelFamily "ii" alone doesn't say: it is also end-4's own
    default, in a config.json brought along from end-4. A preset's apply writes "ii" together with its whole end4pc
    tree; in end-4's file that tree is missing, or Config.qml's defaults once this shell wrote the file"""
    tree = ii.get("end4pc")
    return ii.get("panelFamily") == "ii" and isinstance(tree, dict) and tree != END4PC_DEFAULTS


def preset_bar(preset):
    """--list's "bar": "end4" when applying the preset gives end-4's bar, else "caelestia". Nexus shows it on each
    installed preset as the bar it gives, so it asks bar_family() exactly what an apply asks (SUPPORTED_ITEMS, and
    VERTICAL_SUPPORTED by default): a preset whose only bar item is one never ported (liveWallpaper) is tagged
    Caelestia's, as it gets on apply. Presets off is left out ({} for ii): the tag is about the preset, not the switch"""
    try:
        tree, info = clean_end4pc(preset, supported=SUPPORTED_ITEMS)
        family, _ = bar_family({}, preset, tree, info["unported"])
    except (AttributeError, TypeError, ValueError, RecursionError):
        return "caelestia"
    return "end4" if family == "ii" else "caelestia"


# --- dock pins kept per preset (DOCK_PINS) -----------------------------------------------------------------------------

class PinStoreUnread(Exception):
    """DOCK_PINS is there but couldn't be read as a pin store: writers refuse rather than replace it"""


def load_pin_store():
    """The pin store's raw "presets" entries, unchecked ({} when there's no file). Raises PinStoreUnread when there is
    something at DOCK_PINS that isn't a readable pin store of version 1 (unreadable, a folder, too big, broken)"""
    if not os.path.lexists(DOCK_PINS):
        return {}
    try:
        # opened without waiting (a pipe swapped in would otherwise block every apply), then checked on that very
        # descriptor: a plain file of a sane size, not a device or a pipe that would never end
        fd = os.open(DOCK_PINS, os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC)
        with os.fdopen(fd, "rb") as f:
            st = os.fstat(f.fileno())
            if not stat.S_ISREG(st.st_mode) or st.st_size > MAX_PINS_FILE:
                raise ValueError("not a small plain file")
            doc = json.loads(f.read(MAX_PINS_FILE + 1).decode("utf-8"))
    except (OSError, ValueError, RecursionError) as e:
        raise PinStoreUnread(f"not read ({type(e).__name__})") from None
    # the type as well: True and 1.0 equal 1 in Python
    version = doc.get("version") if isinstance(doc, dict) else None
    presets = doc.get("presets") if type(version) is int and version == 1 else None
    if not isinstance(presets, dict):
        raise PinStoreUnread("not a pin store of version 1")
    return presets


def read_pin_store():
    """{preset name: [app id, ...]} from DOCK_PINS. Every entry is checked as --set-pins checks it; one that fails
    (a file edited by hand) is left out whole, said on stderr, and that preset keeps its own pins. A store that can't
    be read at all: every preset its own pins (and the writers refuse until it's fixed)"""
    try:
        presets = load_pin_store()
    except PinStoreUnread as e:
        print(f"{DOCK_PINS}: {e}: each preset's own dock pins", file=sys.stderr)
        return {}
    out, dropped = {}, 0
    for name, pins in presets.items():
        kept, bad = clean_pins(pins)
        if not pin_key(name) or kept is None or bad or len(out) >= MAX_PIN_PRESETS:
            dropped += 1
            continue
        out[name] = kept
    if dropped:
        print(f"{DOCK_PINS}: {dropped} entries left out (not a preset name with app ids)", file=sys.stderr)
    return out


def stored_pins(name):
    """The dock pins kept for this installed preset, or None (then the preset's own)"""
    return read_pin_store().get(name) if pin_key(name) else None


def write_pin_store(change):
    """change(presets) on the store's raw entries, then saved, under the store's lock. Only the entry change() touches
    is new: every other one is written back as it was, even one the reader leaves out, so a write for one preset never
    loses another's pins (a hand edit gone wrong stays for the owner to fix). A store that is there but can't be read
    is never replaced: refused in one line, with the file as it was. change() returns False for nothing to write"""
    with held("dock-pins.lock"):
        try:
            presets = load_pin_store()
        except PinStoreUnread as e:
            sys.exit(f"{DOCK_PINS}: {e}; left as it is, and no pins changed (fix or move it, then again)")
        if change(presets) is False:
            return False
        try:
            save(DOCK_PINS, {"version": 1, "presets": presets})
        except OSError as e:
            sys.exit(f"{DOCK_PINS}: not written ({type(e).__name__}); no pins changed")
    return True


def set_pins(name, apps):
    """--set-pins: these app ids (none: an empty dock) kept as this installed preset's pins, applied over its own from
    the next apply on. Refused whole if any of them isn't an app id. The dock shows its own change at once; this keeps
    it for later"""
    # a folder of the library itself, as apply() takes pins for: not a link out of it, whose pins would never be used
    if not pin_key(name) or not (LIBRARY / name).is_dir() or (LIBRARY / name).resolve() != LIBRARY.resolve() / name:
        sys.exit(f"no installed preset {name} (installed ones: tools/preset-import.py --list)")
    kept, bad = clean_pins(list(apps))
    if kept is None:
        sys.exit(f"at most {MAX_PINS} pins")
    if bad:  # by position: the value itself may be anything, and isn't echoed
        sys.exit("not an app id: pin " + ", ".join(str(i + 1) for i in bad))

    def change(presets):
        presets.pop(name, None)
        if len(presets) >= MAX_PIN_PRESETS:
            sys.exit(f"pins are kept for {MAX_PIN_PRESETS} presets at most (--reset-pins one first)")
        presets[name] = kept
    write_pin_store(change)
    print(f"dock pins of {name}: {len(kept)} kept (used from the next apply)")


def reset_pins(name):
    """--reset-pins: this preset's own pins again from the next apply"""
    if not pin_key(name):
        sys.exit(f"no preset {name}")
    if not write_pin_store(lambda presets: presets.pop(name, None) is not None):
        print(f"no dock pins kept for {name}")
        return
    print(f"dock pins of {name}: the preset's own from the next apply")


def preset_json(pdir):
    jsons = [p for p in pdir.iterdir() if p.is_file() and p.suffix.lower() == ".json" and p.name != "meta.json"] \
        if pdir.is_dir() else []
    if len(jsons) > 1:  # renamed upstream with changes of yours in the old one: the one the repo has now
        jsons = [p for p in jsons if (pdir / ".upstream" / p.name).is_file()] or jsons
    return jsons[0] if len(jsons) == 1 else None


def safe_name(name):
    """A preset folder or file name from GitHub that stays where it's put: one name, not a path, not hidden"""
    return (isinstance(name, str) and bool(name) and not name.startswith(".") and "/" not in name and "\\" not in name
            and all(ord(c) >= 32 and c != "\x7f" for c in name))


def added_source(repo, branch):
    """A repo added by link, as MAIN_SOURCE has it; None if the file's entry isn't one"""
    if not (isinstance(repo, str) and isinstance(branch, str) and REPO.fullmatch(repo) and valid_branch(branch)):
        return None
    owner, name = repo.split("/")
    return {"id": repo.lower(), "repo": repo, "branch": branch, "prefix": f"{owner}--{name}--", "author": owner,
            "rootWallpapers": True, "added": True}


def valid_branch(branch):
    return bool(BRANCH.fullmatch(branch)) and ".." not in branch and not branch.endswith("/")


def added_entries():
    try:
        entries = load(ADDED_SOURCES)
    except (OSError, ValueError, RecursionError):
        return []
    return [e for e in entries if isinstance(e, dict)] if isinstance(entries, list) else []


def added_sources():
    found = [added_source(e.get("repo"), e.get("branch")) for e in added_entries()]
    return [s for s in found if s]


def blapples_off():
    """Blapples taken out of the list by hand"""
    return any(e.get("repo") == BLAPPLES["repo"] and e.get("off") is True for e in added_entries())


def save_added_sources(added, off=None):
    off = blapples_off() if off is None else off
    save(ADDED_SOURCES, ([{"repo": BLAPPLES["repo"], "off": True}] if off else [])
         + [{"repo": s["repo"], "branch": s["branch"]} for s in added])


def third_parties():
    return ([] if blapples_off() else [BLAPPLES]) + added_sources()


def all_sources():
    return [MAIN_SOURCE] + third_parties()


def plain_name(name):
    """A name from a repo someone added that's safe wherever a shell may meet it: double quotes in a generated script,
    a path in a bash -c. Pictures' names only need the first (they're often full of symbols)"""
    return safe_name(name) and not re.search(r'[$`"\\]', name) and len(name.encode()) <= MAX_NAME_BYTES


def plain_folder(name):
    return plain_name(name) and bool(re.fullmatch(r"[\w .+@-]+", name))


def source_of(name):
    # the longest prefix: pctrade's own other repos start as its community presets do
    for src in sorted(added_sources(), key=lambda s: -len(s["prefix"])):
        if name.startswith(src["prefix"]):
            return src["id"]
    if name.startswith(COMMUNITY):
        return "community"
    return "added" if "--" in name else "blapples"  # "added": of a repo taken out of the list since


def title_of(name):
    """end4-pC's titles: the folder's name with spaces and capitals (pctrade--hu_tao: Hu Tao)"""
    folder = name.rsplit("--", 1)[-1]
    return re.sub(r"\b\w", lambda m: m.group().upper(), re.sub(r"[-_]+", " ", folder)).strip()


def presets_on(ii=None):
    try:
        ii = load(II_CONFIG) if ii is None else ii
    except (OSError, ValueError):
        return True
    return ii.get("background", {}).get("presetsEnabled", True) is not False


# --- GitHub ------------------------------------------------------------------------------------------------------------

_token = None


def github_token():
    """GITHUB_TOKEN / GH_TOKEN, else gh's (60 listings an hour become 5000); never printed"""
    global _token
    if _token is None:
        _token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN") or ""
        if not _token and shutil.which("gh"):
            try:
                _token = subprocess.run(["gh", "auth", "token"], capture_output=True, text=True, timeout=10,
                                        stdin=subprocess.DEVNULL).stdout.strip()
            except (OSError, subprocess.TimeoutExpired):
                _token = ""
    return _token


def http(url, api=False, timeout=30):
    """The response (open: read it, then close it). api: GitHub's API, with the token when there is one"""
    global _token
    headers = {"User-Agent": "caelestia4-presets"}
    if api:
        headers["Accept"] = "application/vnd.github+json"
        if github_token():
            headers["Authorization"] = f"Bearer {github_token()}"
    try:
        return urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=timeout)
    except urllib.error.HTTPError as e:
        if api and e.code == 401 and "Authorization" in headers:  # a token that's expired: without one then
            _token = ""
            return http(url, api, timeout)
        if e.code in (403, 429) and e.headers.get("X-RateLimit-Remaining") == "0":
            reset = e.headers.get("X-RateLimit-Reset", "")
            when = datetime.datetime.fromtimestamp(int(reset)).strftime("%H:%M") if reset.isdigit() else "an hour"
            raise NetError(f"GitHub's limit of listings is reached, try again after {when} "
                           "(or sign in with gh auth login)", e.code, limited=True) from None
        raise NetError(f"GitHub said {e.code} {e.reason} for {urllib.parse.unquote(url.split('/', 3)[-1])}", e.code) from None
    except (urllib.error.URLError, OSError, ValueError) as e:
        reason = getattr(e, "reason", e)
        raise NetError(f"can't reach {urllib.parse.urlsplit(url).hostname} ({reason})") from None


def fetch(url, api=False):
    try:
        with http(url, api) as r:
            return r.read()
    except (OSError, http_client.HTTPException) as e:  # cut off mid-way
        raise NetError(f"can't reach {urllib.parse.urlsplit(url).hostname} ({e})") from None


def download(url, dest):
    """url into dest, whole or not at all"""
    part = dest.with_name(f".{dest.name}.part")
    try:
        with http(url, timeout=60) as r, open(part, "wb") as f:
            shutil.copyfileobj(r, f, 1 << 20)
            length = r.headers.get("Content-Length")
            if length and length.isdigit() and f.tell() != int(length):
                raise OSError("cut off")
    except (OSError, http_client.HTTPException) as e:
        part.unlink(missing_ok=True)
        raise NetError(f"can't download {dest.name} ({e})") from None
    except NetError:
        part.unlink(missing_ok=True)
        raise
    os.replace(part, dest)


def raw_url(src, path):
    return f"https://raw.githubusercontent.com/{src['repo']}/{urllib.parse.quote(src['branch'])}/{urllib.parse.quote(path)}"


def git_sha(path):
    """The id GitHub's tree gives a file: a file here with the same one needn't be downloaded again"""
    h = hashlib.sha1(b"blob %d\0" % path.stat().st_size)
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def preview_of(images):
    """end4-pC's pick (PresetsOnline): preview.png, else a picture of the desktop, else one that isn't an avatar"""
    exact = [i for i in images if i.lower() == "preview.png"]
    others = [i for i in images if not re.fullmatch(r"previews?\.png", i, re.I)] or images
    return (exact or [i for i in others if re.search("desktop", i, re.I)]
            or [i for i in others if not re.search("pfp|avatar|banner", i, re.I)] or others)[0]


def entry_url(src, entry, fname):
    return raw_url(src, f"{entry.get('path') or 'presets/' + entry['folder']}/{fname}")


def looks_like_preset(src, entry):
    """A repo someone added: is this folder's .json a preset (end4-pC's config: a "background")? Only a folder that
    can't be read for good (gone) says no: any other failure stops the listing"""
    if entry["files"][entry["json"]]["size"] > MAX_ADDED_JSON:
        return False
    try:
        doc = json.loads(fetch(entry_url(src, entry, entry["json"])))
    except (ValueError, RecursionError):
        return False
    except NetError as e:
        if e.code == 404:
            return False
        raise
    return isinstance(doc, dict) and isinstance(doc.get("background"), dict)


def list_source(src, known=None):
    """One source's presets, from GitHub's tree of its repo (one API call): {folder files, json, preview}.
    known: the source's last list (a repo someone added: a .json checked then isn't fetched again)"""
    url = f"https://api.github.com/repos/{src['repo']}/git/trees/{urllib.parse.quote(src['branch'])}?recursive=1"
    try:
        tree = json.loads(fetch(url, api=True))
    except ValueError:
        raise NetError(f"{src['repo']}: GitHub's answer isn't a list") from None
    if not isinstance(tree.get("tree"), list):
        raise NetError(f"{src['repo']}: GitHub's answer isn't a list")
    groups, root, top = {}, {}, {}
    for e in tree["tree"]:
        parts = e.get("path", "").split("/") if e.get("type") == "blob" and e.get("mode") != "120000" else []
        info = {"size": e.get("size", 0), "sha": e.get("sha", "")}
        if len(parts) == 1 and src.get("rootWallpapers") and safe_name(parts[0]) \
                and Path(parts[0]).suffix.lower() in IMAGE_TYPES:
            root[parts[0]] = info
        elif len(parts) == 3 and parts[0] == "presets" and safe_name(parts[1]) and safe_name(parts[2]):
            groups.setdefault(parts[1], {})[parts[2]] = info  # deeper files aren't the preset's: left out
        elif len(parts) == 2 and src.get("added") and safe_name(parts[0]) and safe_name(parts[1]):
            top.setdefault(parts[0], {})[parts[1]] = info
    layout = "presets/"
    if not groups and src.get("added"):  # no presets/ folder: <name>/ at the top of the repo
        groups, layout = top, ""
    if src.get("added"):
        groups = {folder: {f: i for f, i in files.items() if plain_name(f)} for folder, files in groups.items()
                  if plain_folder(folder) and len((src["prefix"] + folder).encode()) <= MAX_NAME_BYTES}
        root = {n: i for n, i in root.items() if plain_name(n)}
    presets = {}
    for folder, files in groups.items():
        jsons = [f for f in files if f.lower().endswith(".json") and f != "meta.json"]
        images = sorted(f for f in files if Path(f).suffix.lower() in IMAGE_TYPES)
        if len(jsons) == 1 and images and safe_name(src["prefix"] + folder):
            presets[src["prefix"] + folder] = {"folder": folder, "path": layout + folder, "files": files,
                                               "json": jsons[0], "preview": preview_of(images)}
    if src.get("added"):  # anything can look like a preset folder: its .json says
        if len(presets) > MAX_ADDED_FOLDERS:
            raise NetError(f"{src['repo']} has too many folders to check", 413)
        seen = (known or {}).get("presets", {})

        def checked(item):
            name, entry = item
            sha = entry["files"][entry["json"]]["sha"]
            old = seen.get(name)
            return name, (old and old["files"][old["json"]]["sha"] == sha) or looks_like_preset(src, entry)

        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            presets = {n: presets[n] for n, ok in pool.map(checked, list(presets.items())) if ok}
    authors = {}
    if src.get("authors"):  # not there: no authors, the list is still good
        try:
            index = json.loads(fetch(raw_url({**src, "branch": src["authors"]}, "index.json")))
            authors = {src["prefix"] + k: v.get("author", "") for k, v in index.get("presets", {}).items()
                       if isinstance(v, dict)}
        except (NetError, ValueError, AttributeError):
            pass
    return {"fetched": int(time.time()), "presets": presets, "root": root, "authors": authors,
            "truncated": bool(tree.get("truncated"))}


def good_entry(p):
    def good_file(i):
        return isinstance(i, dict) and isinstance(i.get("sha"), str) and isinstance(i.get("size"), int)
    return (isinstance(p, dict) and isinstance(p.get("folder"), str) and isinstance(p.get("files"), dict)
            and all(good_file(i) for i in p["files"].values())
            and p.get("json") in p["files"] and p.get("preview") in p["files"])


def load_catalog():
    """The list kept, without anything in it that isn't what a listing writes (fetched again then)"""
    try:
        cache = load(CATALOG)
        sources = cache["sources"]
        if not isinstance(sources, dict):
            raise ValueError
    except (OSError, ValueError, KeyError, TypeError, RecursionError):
        return {"version": 1, "sources": {}}
    for sid, s in list(sources.items()):
        if not isinstance(s, dict) or not isinstance(s.get("presets", {}), dict) \
                or not isinstance(s.get("root", {}), dict) or not isinstance(s.get("authors", {}), dict) \
                or not all(good_entry(p) for p in s.get("presets", {}).values()):
            del sources[sid]
            continue
        if not isinstance(s.get("fetched", 0), (int, float)):
            s.pop("fetched")
        failed = s.get("failed")
        if failed is not None and not (isinstance(failed, dict) and isinstance(failed.get("at", 0), (int, float))
                                       and isinstance(failed.get("error", ""), str)):
            s.pop("failed")
    return cache


def catalog(refresh=False, by_source=False):
    """(both sources' lists, an error or ""): a source listed less than 6 h ago isn't asked again; one that can't be
    reached keeps its last list, and isn't asked again for 10 min. by_source: the errors as {source id: error}"""
    cache = load_catalog()
    errors, changed = {}, False
    for src in all_sources():
        have = cache["sources"].get(src["id"])
        if not refresh and have and time.time() - have.get("fetched", 0) < CATALOG_AGE:
            continue
        failed = (have or {}).get("failed", {})
        if not refresh and time.time() - failed.get("at", 0) < CATALOG_RETRY:
            errors[src["id"]] = failed.get("error", "")  # a network that drops packets: not 30 s for each listing
            continue
        try:
            cache["sources"][src["id"]] = list_source(src, have)
        except NetError as e:
            errors[src["id"]] = str(e) if src["repo"] in str(e) else f"{src['repo']}: {e}"
            cache["sources"].setdefault(src["id"], {})["failed"] = {"at": int(time.time()), "error": errors[src["id"]]}
        except Exception as e:  # noqa: BLE001: whatever a repo someone added holds, the others stay listed
            if not src.get("added"):
                raise
            errors[src["id"]] = f"{src['repo']}: {type(e).__name__}"
            cache["sources"].setdefault(src["id"], {})["failed"] = {"at": int(time.time()), "error": errors[src["id"]]}
        changed = True
    if changed:
        CACHE.mkdir(parents=True, exist_ok=True)
        save(CATALOG, cache)
    return cache, errors if by_source else "; ".join(dict.fromkeys(e for e in errors.values() if e))


def same_name(folder):
    """A folder's name as two repos might each spell it: Asuka_V2, asuka-v2 (and pctrade--Asuka_V2, in a fork)"""
    return re.sub(r"[\W_]+", "", folder.removeprefix(COMMUNITY).lower())


def duplicates(cache):
    """{preset: the preset it's a copy of}: each other repo's against the main repo's and those before it, never against
    its own. A copy has the same preset file, the same preview.png, or the same name and a picture in common. A name alone
    says nothing (Blapples' asa_mitaka and pctrade's are different presets; many names are like Nord or Black), and nor
    does a picture alone (the main repo's own different presets share wallpapers)"""
    shas, names, dup = {}, {}, {}
    for src in all_sources():
        new_shas, new_names = {}, {}
        for name, p in sorted(((cache["sources"].get(src["id"]) or {}).get("presets") or {}).items()):
            files = p["files"]
            keys = [files[p["json"]]["sha"]]
            if p["preview"].lower() == "preview.png":  # not a wallpaper picked to stand in for one
                keys.append(files[p["preview"]]["sha"])
            pics = {i["sha"] for f, i in files.items() if Path(f).suffix.lower() in IMAGE_TYPES
                    and not re.fullmatch(r"previews?(-lock)?\.png", f, re.I)}
            nick = same_name(p["folder"])
            first = next((shas[k] for k in keys if k in shas), None) \
                or next((n for n, other in names.get(nick, []) if other & pics), None)
            if first and src is not MAIN_SOURCE:
                dup[name] = first
                continue
            for k in keys:
                new_shas.setdefault(k, name)
            if nick:
                new_names.setdefault(nick, []).append((name, pics))
        for k, v in new_shas.items():
            shas.setdefault(k, v)
        for k, v in new_names.items():
            names.setdefault(k, []).extend(v)
    return dup


def find_entry(cache, name):
    """(source, its list, the preset's entry) for a preset in the catalog, else None"""
    for src in all_sources():
        listed = cache["sources"].get(src["id"])
        if listed and name in listed.get("presets", {}):
            return src, listed, listed["presets"][name]
    return None


def thumb_of(name):
    for ext in [".jpg", *sorted(IMAGE_TYPES - {".jpg"})]:
        if (THUMBS / (name + ext)).is_file():
            return THUMBS / (name + ext)
    return None


def widgets_of(preset):
    """(the widgets a preset has on that this shell has, those it hasn't)"""
    bg = preset.get("background") if isinstance(preset, dict) else None
    pw = bg.get("widgets", {}) if isinstance(bg, dict) else {}
    on = [k for k, v in pw.items() if isinstance(v, dict) and v.get("enable")] if isinstance(pw, dict) else []
    return [k for k in on if k in WIDGETS], [k for k in on if k not in WIDGETS]


def widget_info():
    try:
        info = load(WIDGET_INFO)
        return {k: v for k, v in info.items() if isinstance(v, dict)} if isinstance(info, dict) else {}
    except (OSError, ValueError):
        return {}


def catalog_entries(cache):
    """Every preset, as --catalog lists them: the sources' and any installed one they don't list (yours, or gone)"""
    info, entries, dup = widget_info(), {}, duplicates(cache)
    for src in all_sources():
        listed = cache["sources"].get(src["id"]) or {}
        for name, p in listed.get("presets", {}).items():
            if name in dup and not preset_json(LIBRARY / name):  # the main repo has it: only yours stays listed
                continue
            entries[name] = {"name": name, "title": title_of(name), "source": src["id"],
                             "author": src.get("author") or listed.get("authors", {}).get(name, ""),
                             "_json_sha": p["files"][p["json"]]["sha"]}
    for d, _ in installed():
        entries.setdefault(d.name, {"name": d.name, "title": title_of(d.name), "source": source_of(d.name), "author": ""})
    out = []
    for name, e in entries.items():
        d = LIBRARY / name
        js = preset_json(d) if d.is_dir() else None
        e["installed"] = bool(js)
        widgets, missing = [], []
        if js:
            try:
                widgets, missing = widgets_of(load(js))
            except (OSError, ValueError):
                pass
        elif info.get(name, {}).get("sha") == e.get("_json_sha"):
            widgets, missing = info[name].get("widgets", []), info[name].get("missing", [])
        thumb = thumb_of(name) or (d / "preview.png" if js and (d / "preview.png").is_file() else None)
        e.pop("_json_sha", None)
        out.append({**e, "preview": str(thumb) if thumb else "", "widgets": widgets, "missing": missing})
    return sorted(out, key=lambda e: (e["title"].lower(), e["source"], e["name"]))


def show_catalog(refresh, as_json):
    cache, error = catalog(refresh)
    entries = catalog_entries(cache)
    fetched = [s["fetched"] for s in cache["sources"].values() if "fetched" in s]
    if as_json:
        # (not the installed ones it doesn't list: a preset of a plain name may be yours)
        added = [{"repo": s["repo"], "count": sum(e["source"] == s["id"] and e["name"] in
                                                  (cache["sources"].get(s["id"]) or {}).get("presets", {}) for e in entries)}
                 for s in third_parties()]
        print(json.dumps({"presets": entries, "fetched": min(fetched) if fetched else 0, "error": error,
                          "sources": added}, ensure_ascii=False))
        return
    for e in entries:
        print(f"{'*' if e['installed'] else ' '} {e['name']:32} {e['source']:9} {e['author']}")
    print("(* = installed)")
    if error:
        print(f"error: {error}", file=sys.stderr)


def make_thumb(name, src, entry):
    """The preset's preview, 480 px wide, into the thumbs (from the library when it's installed)"""
    THUMBS.mkdir(parents=True, exist_ok=True)
    fname = entry["preview"]
    if src.get("added") and entry["files"][fname]["size"] > MAX_ADDED_PREVIEW:
        raise OSError(f"its preview is too big ({fname})")
    local = LIBRARY / name / fname
    tmp = None
    if not local.is_file():
        tmp = THUMBS / f".{name}.{os.getpid()}.src{Path(fname).suffix.lower()}"
        download(entry_url(src, entry, fname), tmp)
        local = tmp
    out, part = THUMBS / f"{name}.jpg", THUMBS / f".{name}.{os.getpid()}.part.jpg"
    try:
        made = False
        if shutil.which("magick"):
            # a repo someone added: read as the picture its name says, never as whatever else magick can read
            coder = {".jpg": "jpeg", ".jpeg": "jpeg"}.get(Path(fname).suffix.lower(), Path(fname).suffix.lower()[1:])
            made = subprocess.run(["magick", f"{coder + ':' if src.get('added') else ''}{local}[0]", "-auto-orient", "-resize", f"{THUMB_WIDTH}x>",
                                   "-quality", "82", f"jpg:{part}"], capture_output=True, timeout=120).returncode == 0
        elif shutil.which("ffmpeg"):
            made = subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(local), "-frames:v", "1",
                                   "-vf", f"scale='min({THUMB_WIDTH},iw)':-2", str(part)],
                                  capture_output=True, timeout=120, stdin=subprocess.DEVNULL).returncode == 0
        if made and part.is_file():
            os.replace(part, out)
        else:  # nothing to make it smaller with (or it couldn't): the picture as it is
            out = THUMBS / (name + Path(fname).suffix.lower())
            shutil.copyfile(local, out)
    finally:
        part.unlink(missing_ok=True)
        if tmp:
            tmp.unlink(missing_ok=True)
    for ext in IMAGE_TYPES:  # one thumb a preset
        if (other := THUMBS / (name + ext)) != out:
            other.unlink(missing_ok=True)


def thumbs(names):
    """The thumbs (and widget lists) the catalog's presets don't have yet, each said as it's ready ("thumb NAME")"""
    cache, error = catalog()
    if not any(s.get("presets") for s in cache["sources"].values()):
        sys.exit(f"no catalog: {error or 'nothing listed'}")
    info, failed = widget_info(), 0
    dup = duplicates(cache)
    wanted = names or [n for s in all_sources() for n in sorted((cache["sources"].get(s["id"]) or {}).get("presets", {}))
                       if n not in dup]
    for name in wanted:
        found = find_entry(cache, name)
        if not found:
            print(f"  - not in the catalog: {name}", file=sys.stderr)
            failed += 1
            continue
        src, _, entry = found
        changed = False
        try:
            if not thumb_of(name):
                make_thumb(name, src, entry)
                changed = True
            sha = entry["files"][entry["json"]]["sha"]
            is_installed = (LIBRARY / name).is_dir() and preset_json(LIBRARY / name)
            if not is_installed and info.get(name, {}).get("sha") != sha:  # what it has on, for the list, before it's installed
                widgets, missing = widgets_of(json.loads(fetch(entry_url(src, entry, entry["json"]))))
                info[name] = {"sha": sha, "widgets": widgets, "missing": missing}
                CACHE.mkdir(parents=True, exist_ok=True)
                save(WIDGET_INFO, info)
                changed = True
        except (NetError, OSError, ValueError, subprocess.TimeoutExpired) as e:
            print(f"  - {name}: {e}", file=sys.stderr)
            failed += 1
        if changed:
            print(f"thumb {name}", flush=True)
    if failed and failed == len(wanted):
        sys.exit(1)


# --- the library -------------------------------------------------------------------------------------------------------

def sync(repo):
    """Every wallpaper and preset of a clone of Blapples/wallpapers into this computer (no download)"""
    repo = repo.resolve()
    if (repo / "presets").is_symlink():  # a clone's link: to any folder on this computer
        sys.exit(f"{repo / 'presets'}: a link, not the repo's own folder")

    # every wallpaper: the ones wallpapers.json lists, and any other picture at the top of the repo
    listed = [w["filename"] for w in load(repo / "wallpapers.json")] if (repo / "wallpapers.json").is_file() else []
    names = dict.fromkeys(listed + sorted(p.name for p in repo.iterdir() if p.suffix.lower() in IMAGE_TYPES))
    BLAPPLES_PICS.mkdir(parents=True, exist_ok=True)
    copied = missing = 0
    for n in names:
        src, dst = repo / n, BLAPPLES_PICS / n
        if not safe_name(n) or not inside(src, repo):
            missing += 1
            print(f"  - listed but not in the repo: {n}")
        elif not dst.is_file() or dst.stat().st_size != src.stat().st_size:
            shutil.copy2(src, dst)
            copied += 1
    print(f"wallpapers: {len(names) - missing} in {BLAPPLES_PICS} ({copied} new or changed)")

    # every preset, whole (its json, meta.json, previews and pictures), into the library
    presets = [d for d in sorted((repo / "presets").iterdir()) if d.is_dir() and not d.is_symlink() and preset_json(d)]
    for d in presets:
        sync_preset(d, LIBRARY / d.name)
    print(f"presets: {len(presets)} in {LIBRARY}  (apply one: tools/preset-import.py NAME)")


def sync_preset(src_dir, dst_dir):
    """Copy one preset from the clone into the library without losing what was changed there by hand."""
    base = dst_dir / ".upstream"  # each file as the last sync left it, to tell an edit here from a change upstream
    base.mkdir(parents=True, exist_ok=True)
    for src in sorted(src_dir.iterdir()):
        if not src.is_file() or src.is_symlink():  # a clone's link: to anything on this computer
            continue
        dst, old = dst_dir / src.name, base / src.name
        # a file changed here since the last sync (or, before the first one, one that differs at all) is kept
        edited = dst.is_file() and not filecmp.cmp(dst, old if old.is_file() else src, shallow=False)
        upstream_changed = not old.is_file() or not filecmp.cmp(src, old, shallow=False)
        if not edited:
            shutil.copy2(src, dst)
        elif upstream_changed:  # said once, when there's an update it doesn't take
            print(f"  - kept your changes: {dst_dir.name}/{src.name} (the upstream version: {old})")
        shutil.copy2(src, old)
    for old in sorted(base.iterdir()):  # gone upstream (renamed, say): out of here too, unless changed here
        if not (src_dir / old.name).is_file():
            dst = dst_dir / old.name
            if dst.is_file() and filecmp.cmp(dst, old, shallow=False):
                dst.unlink()
            old.unlink()


def referenced_pictures(*docs):
    """The picture names a preset's json and meta.json name anywhere (paths or names)"""
    names = set()
    def walk(v):
        if isinstance(v, dict):
            for x in v.values():
                walk(x)
        elif isinstance(v, list):
            for x in v:
                walk(x)
        elif isinstance(v, str) and Path(v).suffix.lower() in IMAGE_TYPES:
            names.add(v.rsplit("/", 1)[-1])
    for d in docs:
        walk(d)
    return names


def install(name, cache):
    """One preset from the catalog into the library: its folder (a file already here as GitHub has it isn't
    downloaded again; one changed here is kept, as --sync did) and, for Blapples', the wallpapers it names from the
    top of the repo. Not applied"""
    found = find_entry(cache, name)
    if not found:
        raise NetError(f"no preset {name} in the catalog")
    src, listed, entry = found
    dst, staging = LIBRARY / name, STAGING / name
    shutil.rmtree(staging, ignore_errors=True)
    staging.mkdir(parents=True)
    try:
        files = sorted(entry["files"].items())
        total = sum(i["size"] for _, i in files)
        got = 0
        if src.get("added") and total > MAX_ADDED_PRESET:  # before its pictures are known, what's listed
            raise NetError(f"{name} is too big to install")
        for i, (fname, info) in enumerate(files, 1):
            here = [p for p in (dst / ".upstream" / fname, dst / fname) if p.is_file()]
            same = next((p for p in here if p.stat().st_size == info["size"] and git_sha(p) == info["sha"]), None)
            if same:
                shutil.copy2(same, staging / fname)
                continue
            print(f"  {i}/{len(files)} {fname}", flush=True)
            download(entry_url(src, entry, fname), staging / fname)
            got += 1
        walls = 0
        if src.get("rootWallpapers"):
            docs = []
            for fname in (entry["json"], "meta.json"):
                try:
                    docs.append(load(staging / fname))
                except (OSError, ValueError, RecursionError):
                    pass
            wanted = sorted(n for n in referenced_pictures(*docs) if n in listed.get("root", {}) and n not in entry["files"])
            total += sum(listed["root"][n]["size"] for n in wanted)
            if src.get("added") and total > MAX_ADDED_PRESET:
                raise NetError(f"{name} is too big to install")
            for n in wanted:
                # another repo's picture of the same name isn't Blapples': it goes with the preset
                out = staging / n if src.get("added") else BLAPPLES_PICS / n
                have = dst / n if src.get("added") else out
                if have.is_file() and have.stat().st_size == listed["root"][n]["size"]:
                    if have != out:
                        shutil.copy2(have, out)
                    continue
                print(f"  wallpaper {n}", flush=True)
                BLAPPLES_PICS.mkdir(parents=True, exist_ok=True)
                download(raw_url(src, n), out)
                walls += 1
        LIBRARY.mkdir(parents=True, exist_ok=True)
        with held("preset.lock"):  # only the copy into the library waits for an apply, not the download
            sync_preset(staging, dst)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
        try:
            STAGING.rmdir()  # when no other preset is being downloaded
        except OSError:
            pass
    walls = f", {walls} wallpaper{'s' if walls > 1 else ''}" if walls else ""
    print(f"{name}: {got} of {len(files)} files downloaded{walls} ({dst})")


def update(name):
    """One installed preset (all of them: None) fetched again, from a catalog listed now"""
    cache, errors = catalog(refresh=True, by_source=True)
    if name and not (safe_name(name) and (LIBRARY / name).is_dir() and preset_json(LIBRARY / name)):
        sys.exit(f"no preset {name} installed")
    names = [name] if name else [d.name for d, _ in installed()]
    failed = []
    for n in names:
        if source_of(n) in errors:  # the list kept from before would say nothing changed
            print(f"  - {n}: can't update ({errors[source_of(n)]})", file=sys.stderr)
            failed.append(n)
            continue
        if not find_entry(cache, n):
            print(f"  - {n}: not in the catalog, kept as it is")
            continue
        try:
            install(n, cache)
        except (NetError, OSError) as e:
            print(f"  - {n}: {e}", file=sys.stderr)
            failed.append(n)
    if failed:
        sys.exit(f"not updated: {', '.join(failed)}")


def parse_link(link):
    """(owner/repo, the branches it may name) from what was typed: a GitHub link of any page of the repo, git@..., or
    owner/repo. A /tree/ path may hold more than the branch (a folder), and a branch may hold a /: list_added tries them"""
    link = link.strip()
    if not link:
        raise SourceError("bad_link", "give a link to a GitHub repo")
    if m := re.fullmatch(r"(?:ssh://)?git@github\.com[:/](.+)", link, re.I):
        path = m.group(1)
    elif "://" in link or re.match(r"(www\.)?[\w-]+\.[a-z]{2,}/", link, re.I):
        url = urllib.parse.urlsplit(link if "://" in link else "https://" + link)
        if (url.hostname or "").lower() not in ("github.com", "www.github.com"):
            raise SourceError("not_github", f"only GitHub repos can be added, not {url.hostname}")
        if url.scheme not in ("https", "http", "ssh", "git"):
            raise SourceError("bad_link", f"not a link to a GitHub repo: {link}")
        path = urllib.parse.unquote(url.path)
    else:
        path = link
    parts = [p for p in path.split("/") if p]
    if len(parts) < 2:
        raise SourceError("bad_link", f"not a link to a GitHub repo: {link}")
    repo = f"{parts[0]}/{parts[1].removesuffix('.git')}"
    if not REPO.fullmatch(repo):
        raise SourceError("bad_link", f"not a link to a GitHub repo: {link}")
    tree = parts[3:] if len(parts) > 3 and parts[2] == "tree" else []
    return repo, [b for b in ("/".join(tree[:i]) for i in range(1, min(len(tree), 3) + 1)) if valid_branch(b)]


def net_problem(e):
    return SourceError("limit" if e.limited else "network", str(e))


def list_added(src, wanted):
    """The repo's list: from the shortest of the branches the link may name (git can't have both a and a/b), else from
    its default branch"""
    for branch in [*wanted, src["branch"]]:
        s = {**src, "branch": branch}
        try:
            return s, list_source(s)
        except NetError as e:
            if e.code == 409:  # an empty repo has no tree
                return s, {"presets": {}}
            if e.code == 413:
                raise SourceError("too_many", str(e)) from None
            if e.code != 404:
                raise net_problem(e) from None
        except RecursionError:
            raise SourceError("no_presets", f"{src['repo']}: GitHub's answer can't be read") from None
    raise SourceError("not_found", f"{src['repo']} has no branch {src['branch']}")


def compare_and_keep(src, listed, keep, drop):
    """A source's list against the main repo's as it is now: kept (keep()) if it has something new, else dropped (drop()).
    What the result says"""
    if not listed["presets"]:
        raise SourceError("no_presets", f"{src['repo']} has no presets (each one a folder with one .json and a picture)")
    cache, _ = catalog()
    stale = False
    try:  # not with a list hours old
        cache["sources"][MAIN_SOURCE["id"]] = list_source(MAIN_SOURCE)
    except NetError as e:
        stale = True
        if not (cache["sources"].get(MAIN_SOURCE["id"]) or {}).get("presets"):
            raise net_problem(e) from None
    cache["sources"][src["id"]] = listed
    keep()  # duplicates() and the list below go by the file
    dup = duplicates(cache)
    new = sorted(n for n in listed["presets"] if n not in dup)
    if not new:  # nothing to show: not kept
        drop()
        del cache["sources"][src["id"]]
    CACHE.mkdir(parents=True, exist_ok=True)
    save(CATALOG, cache)
    return {"ok": True, "repo": src["repo"], "total": len(listed["presets"]), "added": len(new), "names": new,
            "skipped": [{"name": n, "of": dup[n]} for n in sorted(listed["presets"]) if n in dup],
            "saved": bool(new), "stale": stale}


def add_source(link):
    """A repo's presets into the catalog, against the main repo's list as it is now: what the result says"""
    repo, wanted = parse_link(link)
    if repo.lower() == BLAPPLES["repo"].lower() and blapples_off():  # back in the list: it comes with the shell
        try:
            listed = list_source(BLAPPLES)
        except NetError as e:
            raise net_problem(e) from None
        added = added_sources()
        return compare_and_keep(BLAPPLES, listed, lambda: save_added_sources(added, off=False),
                                lambda: save_added_sources(added, off=True))
    known = {s["repo"].lower() for s in all_sources()}
    if repo.lower() in known:
        raise SourceError("already", f"{repo} is in the list already")
    try:
        meta = json.loads(fetch(f"https://api.github.com/repos/{repo}", api=True))
        if not isinstance(meta, dict):
            raise ValueError
    except (ValueError, RecursionError):
        raise SourceError("network", f"{repo}: GitHub's answer isn't a repo") from None
    except NetError as e:
        if e.code == 404:
            raise SourceError("not_found", f"no public repo {repo} on GitHub") from None
        raise net_problem(e) from None
    if meta.get("private"):  # its pictures couldn't be fetched
        raise SourceError("private", f"{repo} is private")
    # moved: its name now
    full = meta.get("full_name") if isinstance(meta.get("full_name"), str) and REPO.fullmatch(meta["full_name"]) else repo
    if full.lower() in known:
        raise SourceError("already", f"{full} is in the list already")
    default = meta.get("default_branch")
    src = added_source(full, default if isinstance(default, str) else "main")
    if not src:
        raise SourceError("bad_link", f"not a link to a GitHub repo: {link}")
    src, listed = list_added(src, wanted)
    added = added_sources()
    return compare_and_keep(src, listed, lambda: save_added_sources(added + [src]), lambda: save_added_sources(added))


def remove_source(repo):
    gone = repo.strip().lower()
    if gone == MAIN_SOURCE["repo"].lower():
        sys.exit(f"{repo} is the main repo: it stays")
    added = added_sources()
    kept = [s for s in added if s["repo"].lower() != gone]
    if gone == BLAPPLES["repo"].lower() and not blapples_off():
        save_added_sources(added, off=True)
        gone = BLAPPLES["id"]
    elif len(kept) == len(added):
        sys.exit(f"no repo {repo} in the list")
    else:
        save_added_sources(kept)
    try:
        cache = load_catalog()
        if cache["sources"].pop(gone, None) is not None:
            save(CATALOG, cache)
    except OSError:
        pass
    print(f"{repo}: out of the list (its installed presets stay)")


def uninstall(name):
    if not safe_name(name) or not (LIBRARY / name).is_dir():
        sys.exit(f"no preset {name} installed")
    shutil.rmtree(LIBRARY / name)
    mapping = workspaces()
    if any(v == name for v in mapping.values()):
        save(WORKSPACES, {k: v for k, v in mapping.items() if v != name})
    for f in (CURRENT, CURRENT_LIBRARY, LAST):
        if f.is_file() and f.read_text().strip() == name:
            f.unlink()
    # its kept dock pins go with it: installed again later, it starts from its own pins. Last, so a pin store that
    # can't be read or written (left for the owner to fix: the writers refuse it, said on stderr) never stops the
    # cleanup above, and the uninstall still stands
    try:
        if name in load_pin_store():
            write_pin_store(lambda presets: presets.pop(name, None) is not None)
    except PinStoreUnread:
        pass
    except SystemExit as e:  # write_pin_store's one-line refusal
        print(e.code, file=sys.stderr)
    print(f"{name}: uninstalled (its pictures are still in {PICTURES / 'Wallpapers'})")


def installed():
    """The library's presets, by name (the order of --list, Nexus and --next)"""
    dirs = sorted((d for d in LIBRARY.iterdir() if d.is_dir() and not d.name.startswith(".")),
                  key=lambda d: d.name.lower()) if LIBRARY.is_dir() else []
    return [(d, js) for d in dirs if (js := preset_json(d))]


def step(by):
    """The name of the preset `by` places from the one applied last (from the first or last, when none is)"""
    names = [d.name for d, _ in installed()]
    if not names:
        sys.exit("no presets installed (tools/preset-import.py --install NAME)")
    current = CURRENT.read_text().strip() if CURRENT.is_file() else ""
    if current not in names:
        return names[0 if by > 0 else -1]
    return names[(names.index(current) + by) % len(names)]


def workspaces():
    try:
        mapping = load(WORKSPACES)
        return mapping if isinstance(mapping, dict) else {}
    except (OSError, ValueError):
        return {}


def focused_workspace():
    """The workspace a preset is picked on, with background.workspacePresets on (else None): read when the apply
    starts, not when it's done (the focus may have moved on by then)"""
    try:
        if not load(II_CONFIG).get("background", {}).get("workspacePresets"):
            return None
        out = subprocess.run(["hyprctl", "activeworkspace", "-j"], capture_output=True, text=True, timeout=5).stdout
        ws = json.loads(out).get("name")  # a special workspace is never the active one
        return str(ws) if ws else None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


def give_workspace(name, ws):
    """Workspace `ws`'s preset is `name` from now on. Under the lock"""
    if ws:
        mapping = workspaces()
        mapping[ws] = name
        save(WORKSPACES, mapping)


def forget(ws):
    mapping = workspaces()
    if ws is True:
        mapping = {}
    else:
        mapping.pop(ws, None)
    save(WORKSPACES, mapping)


def tr(text):
    """The text in the shell's language (caelestia4/tr.py); English when that can't be loaded. Only the notifications go
    through it: Nexus says the rest in its own words, and what is printed is for a terminal"""
    try:
        sys.dont_write_bytecode = True  # no __pycache__ among the shell's files
        spec = importlib.util.spec_from_file_location("c4_tr", Path(__file__).resolve().parent.parent / "caelestia4/tr.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module.tr(text)
    except Exception:  # a notification is never worth a preset that isn't applied
        return text


def notify(text):
    # one notification, replaced by the next press's; none without libnotify
    if shutil.which("notify-send"):
        subprocess.run(["notify-send", "-a", "Presets", "-i", "palette",
                        "-h", "string:x-canonical-private-synchronous:preset", tr("Preset"), text], check=False)


def list_presets(as_json):
    presets = []
    kept = read_pin_store() if as_json else {}
    for d, js in installed():
        try:
            doc = load(js)
            widgets, missing = widgets_of(doc)
            bar = preset_bar(doc)
        except (OSError, ValueError, AttributeError, RecursionError):
            # edited by hand, or being copied by --update: listed all the same
            widgets, missing, bar = [], [], "caelestia"
        presets.append({
            "name": d.name,
            "title": title_of(d.name),
            "source": source_of(d.name),
            "preview": str(d / "preview.png") if (d / "preview.png").is_file() else "",
            "previewLock": str(d / "preview-lock.png") if (d / "preview-lock.png").is_file() else "",
            "widgets": widgets,
            "missing": missing,
            # the bar applying the preset gives: end-4's ("end4") or Caelestia's (preset_bar())
            "bar": bar,
            # dock pins changed on the dock are kept for it (--set-pins) and win over its own at each apply; Nexus
            # offers "Reset dock pins" (--reset-pins, then the preset applied again when it's the current one)
            "ownPins": d.name in kept,
        })
    if as_json:
        current = CURRENT.read_text().strip() if CURRENT.is_file() else ""
        undo = bool(usable_backups())
        print(json.dumps({"presets": presets, "current": current, "canUndo": undo, "library": str(LIBRARY),
                          "workspaces": workspaces(), "enabled": presets_on()}, ensure_ascii=False))
        return
    for p in presets:
        print(f"{p['name']:24} " + ", ".join(p["widgets"] + [k + "*" for k in p["missing"]]))
    print("(* = a widget this shell doesn't have yet)")


def tidy(field, value):
    """Whole pixels on the canvas (a grid step on this screen is a fraction of one there), angles to a tenth: a preset
    file that reads like one made by hand. On a wider screen than the canvas a widget can land up to ~1.5 px off"""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return value
    return round(value, 1) if field == "rotation" else round(value)


def save_layout():
    """The widgets' layout from the config back into the preset applied last, in the library (the copy --update
    keeps): places and sizes, and which widgets are on (one turned off is off in the preset, one added comes whole)"""
    name = CURRENT.read_text().strip() if CURRENT.is_file() else ""
    js = preset_json(LIBRARY / name) if name else None
    if not js:
        return  # no preset applied, or it's gone from the library
    widgets = load(II_CONFIG).get("background", {}).get("widgets", {})
    if widgets.get("canvas") != PRESET_CANVAS:
        return  # the widgets were placed on another canvas since: their numbers don't mean the same in the preset
    preset = load(js)
    pwidgets = preset.setdefault("background", {}).setdefault("widgets", {})
    changed = []
    for key in WIDGETS:
        entry, pentry = widgets.get(key), pwidgets.get(key)
        if not isinstance(entry, dict):
            continue
        on, pon = bool(entry.get("enable")), isinstance(pentry, dict) and bool(pentry.get("enable"))
        if not on:
            if pon:  # taken off the desktop: off in the preset too, kept as it was for turning on again
                pentry["enable"] = False
                changed.append(f"{key} off")
            continue  # a widget that's off wasn't moved, and the preset keeps it as it came
        if not pon:  # put on the desktop: the config's whole widget, on the preset's canvas
            pwidgets[key] = {k: tidy(k, v) if k in LAYOUT_FIELDS else v for k, v in entry.items()}
            # a picture of yours goes into the preset's folder: apply finds pictures there by name, not by path
            pic = Path(entry.get("path") or "") if isinstance(entry.get("path"), str) else None
            if pic and pic.suffix.lower() in IMAGE_TYPES and pic.is_file() and pic.parent != js.parent \
                    and not (js.parent / pic.name).exists():
                shutil.copy2(pic, js.parent / pic.name)
            changed.append(f"{key} on")
            continue
        for field in LAYOUT_FIELDS:
            if field in entry and pentry.get(field) != (value := tidy(field, entry[field])):
                pentry[field] = value
                changed.append(f"{key}.{field}")
    if changed:
        save(js, preset)
        print(f"{name}: saved {', '.join(changed)}")


def settle_layout():
    """"Use its layout too" (background.usePresetLayout), decided once from what a version without it left: that
    version showed every preset's bar, and an update must change nothing on screen. On when a preset's bar
      - is in use: presets on, panelFamily "ii", and a preset really arranged that bar: one was applied
        (preset-current, or a backup: the preset in use may have been uninstalled since) and the bar's settings are
        a preset's (arranged(): a version from before presets set the bar left end-4's own "ii" under any preset);
      - would come back: presets off, and the preset they were turned off on (preset-last) brings one. "Use presets"
        puts that preset back as it was, and without its bar it would differ only because of the update;
      - is another workspace's: presets per workspace on, and any workspace's preset brings one.
    Off otherwise: a new install, or a preset without a bar. panelFamily "ii" that no preset arranged is end-4's
    own default in a config.json brought along from end-4, no preset's bar: it becomes "caelestia", so turning the
    setting on later can't show a bar that no preset arranged. The setting already on stays on: the person turned it
    on before this could answer. Nothing once decided: the setting is the person's then.
    Both keys go in with one save, so a version that drops them drops both, and the next start decides again.
    Under the lock"""
    ii = load(II_CONFIG)
    bg = ii.setdefault("background", {})
    if bg.get("usePresetLayoutDecided") is True:
        return

    def brings(name):
        js = preset_json(LIBRARY / name) if isinstance(name, str) and name and safe_name(name) else None
        try:
            return bool(js) and preset_bar(load(js)) == "end4"
        except (OSError, ValueError, AttributeError, RecursionError):
            return False

    if ii.get("panelFamily") == "ii" and not (arranged(ii) and (CURRENT.is_file() or usable_backups())):
        ii["panelFamily"] = "caelestia"
    if presets_on(ii):
        used = ii.get("panelFamily") == "ii"
    else:
        used = brings(LAST.read_text().strip() if LAST.is_file() else "")
    if not used and bg.get("workspacePresets") is True:
        used = any(brings(name) for name in workspaces().values())
    bg["usePresetLayout"], bg["usePresetLayoutDecided"] = used or bg.get("usePresetLayout") is True, True
    save(II_CONFIG, ii)


def backup(changed):
    """The desktop as it is, kept for undo, with what the preset about to go on changes (preset_changes())"""
    # to the microsecond: two presets in a second (Ctrl+Super+P) each keep theirs; still in order by name
    dest = STATE / datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    # filled under another name: one cut off halfway (a full disk) is never taken for a backup, since an undo would take
    # a file it lacks, ~/.face say, for one that wasn't there and delete it. Under the lock: no other apply's is removed
    for cut in STATE.glob("*.part"):
        shutil.rmtree(cut)
    part = dest.with_name(dest.name + ".part")
    part.mkdir(parents=True)
    for src in (II_CONFIG, SHELL_CONFIG, LOCKWALL, FACE, CURRENT, CURRENT_LIBRARY, CURRENT_WALLPAPER, PRESET_FACE):
        if src.is_file():
            shutil.copy2(src, part / src.name)
    # always, empty or not: the workspaces' presets before this one is given to one (an undo takes that back too)
    save(part / WORKSPACES.name, workspaces())
    save(part / CHANGED, sorted(changed))
    part.rename(dest)
    return dest


def usable_backups():
    """The preset backups, oldest first. One still named .part, or without a config.json (an older version's), was cut
    off before its preset went on: nothing of that preset to take back"""
    return [b for b in sorted(STATE.glob("*")) if b.suffix != ".part" and (b / II_CONFIG.name).is_file()] \
        if STATE.is_dir() else []


def preset_changes(ii, shell, wallpaper, avatar):
    """Which of the things presets change this one does (the keys of OWN_II and OWN_SHELL, and "face"): `ii` and `shell`
    are the settings about to be written, over the files as they are; switchwall.sh writes the wallpaper later"""
    was = own_settings(load(II_CONFIG), load(SHELL_CONFIG) if SHELL_CONFIG.is_file() else {})
    to = own_settings(ii, shell)
    if wallpaper:
        to["ii"]["background.wallpaperPath"] = str(wallpaper)
    changed = {key for part in to for key, value in to[part].items()
               if was[part].get(key, OWN_DEFAULTS.get(key)) != value}
    return changed | ({"face"} if avatar else set())


def changed_since(b):
    """What the preset after backup `b` changed; None: not known (an older version's backup)"""
    try:
        changed = load(b / CHANGED)
        return {k for k in changed if isinstance(k, str)} if isinstance(changed, list) else None
    except (OSError, ValueError):
        return None


def undo():
    """What the last preset changed back as it was before it, out of the table presets off goes by (OWN_II, OWN_SHELL).
    Something of it changed again since goes back too, as presets off does: the widgets lie on the preset's canvas, and
    switchwall.sh changes the accent colour by itself. Everything else stays as it is now"""
    backups = usable_backups()
    if not backups:
        sys.exit("no preset backup to restore")
    last = backups[-1]

    def settings(path):
        try:
            doc = load(path)
        except (OSError, ValueError, RecursionError) as e:
            sys.exit(f"{path}: can't read it ({type(e).__name__}), nothing changed")
        if not isinstance(doc, dict):
            sys.exit(f"{path}: not a settings file, nothing changed")
        return doc

    # all read before the first write: a damaged backup must not leave half of it on
    ii, shell = settings(II_CONFIG), settings(SHELL_CONFIG) if SHELL_CONFIG.is_file() else {}
    old_shell = last / SHELL_CONFIG.name
    old_ii = settings(last / II_CONFIG.name)
    before = own_settings(old_ii, settings(old_shell) if old_shell.is_file() else {})
    # the widgets' size, blur and shadow lie next to them in the file, but no preset sets those: as they are now
    now, was = ({} if not isinstance(w, dict) else w for w in
                (dig(ii, ("background", "widgets")), before["ii"].get("background.widgets")))
    preset_keys = {"canvas", *WIDGETS}
    before["ii"]["background.widgets"] = {**{k: v for k, v in now.items() if k not in preset_keys},
                                          **{k: v for k, v in was.items() if k in preset_keys}}
    changed = changed_since(last)
    if changed is None:  # an older version's backup: all a preset can change
        changed = {".".join(path) for path in (*OWN_II, *OWN_SHELL)} | {"face"}
    if "background.wallpaperPath" in changed and not dig(ii, ("appearance", "palette", "accentColor")):
        # switchwall.sh clears the accent colour for every new wallpaper: back with the one it belongs to
        changed.add("appearance.palette.accentColor")
    old_face = last / FACE.name if (last / FACE.name).is_file() else None
    if "face" in changed:
        keep_face(old_face)  # before the first write too: a copy that can't be made leaves nothing half undone
    put_back(ii, shell, before, changed)
    if "background.wallpaperPath" in changed and not before["ii"].get("background.wallpaperPath"):
        put(ii, ("background", "wallpaperPath"), "")  # none picked before the preset: the shell's own picture again
    if not (last / CURRENT.name).is_file() and not arranged(old_ii):
        # back to before the first preset: no preset, so no preset's bar, whatever that config.json said (end-4's own
        # has panelFamily "ii" by default, and "Use its layout too" would show end-4's bar with nothing in it chosen).
        # Not when that backup holds a bar a preset arranged: its preset was uninstalled while its bar was up (that
        # takes the name away and leaves the bar), and the bar comes back as it was
        ii["panelFamily"] = "caelestia"
    save(II_CONFIG, ii)
    save(SHELL_CONFIG, shell)
    # PRESET_FACE after FACE: the picture there now is judged by the record of the preset that is on
    for dst in (LOCKWALL, FACE, CURRENT, CURRENT_LIBRARY, CURRENT_WALLPAPER, PRESET_FACE):
        src = last / dst.name
        if dst == FACE and "face" not in changed:
            continue  # the preset brought none: this one is yours, picked since or before
        if dst == FACE:
            replace_face(old_face)  # none before: not the preset's left on; one set since is kept (keep_face)
        elif src.is_file():
            shutil.copy2(src, dst)
        elif dst == LOCKWALL:
            dst.write_text(LOCKWALL_DEFAULT)
        else:  # there was none: not the preset's left on (a backup from before CURRENT_LIBRARY: pins stay in memory only)
            dst.unlink(missing_ok=True)
    if (last / WORKSPACES.name).is_file():  # a backup from before presets per workspace has none: left as it is
        shutil.copy2(last / WORKSPACES.name, WORKSPACES)
    palette = ii.get("appearance", {}).get("palette", {})
    set_wallpaper(ii.get("background", {}).get("wallpaperPath"), accent=palette.get("accentColor", ""))
    shutil.rmtree(last)
    print(f"what the last preset changed is back as it was (from {last.name})")


# --- presets on / off --------------------------------------------------------------------------------------------------

def dig(d, path):
    for k in path:
        if not isinstance(d, dict) or k not in d:
            return MISSING
        d = d[k]
    return d


def put(d, path, value):
    """value at path (MISSING: taken out, the shell's default then)"""
    for k in path[:-1]:
        if not isinstance(d.get(k), dict):
            if value is MISSING:
                return
            d[k] = {}
        d = d[k]
    if value is MISSING:
        d.pop(path[-1], None)
    else:
        d[path[-1]] = value


def current_mode():
    """light / dark now: caelestia-cli's scheme (switchwall.sh keeps it), else GNOME's preference"""
    try:
        mode = load(CAELESTIA_SCHEME).get("mode")
        if mode in ("light", "dark"):
            return mode
    except (OSError, ValueError, AttributeError):
        pass
    try:
        out = subprocess.run(["gsettings", "get", "org.gnome.desktop.interface", "color-scheme"],
                             capture_output=True, text=True, timeout=5).stdout
        return "dark" if "dark" in out else "light" if "light" in out else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def own_settings(ii, shell):
    """What presets change, out of the two settings files: {"ii": {dotted key: value}, "shell": {...}}"""
    return {"ii": {".".join(p): v for p in OWN_II if (v := dig(ii, p)) is not MISSING},
            "shell": {".".join(p): v for p in OWN_SHELL if (v := dig(shell, p)) is not MISSING}}


def take_own(ii, shell, lockwall, face, mode, origin, widgets_off=False):
    """What presets change, as it is in these files, kept as your own desktop (preset-own.json + preset-own.face)"""
    own = {"origin": origin, "taken": datetime.datetime.now().isoformat(timespec="seconds"),
           **own_settings(ii, shell), "lockwall": lockwall, "face": bool(face and face.is_file()), "mode": mode or ""}
    if widgets_off and isinstance(own["ii"].get("background.widgets"), dict):
        # the desktop as it is, but the preset's widgets aren't yours: all off, each kept where it was
        for key, entry in own["ii"]["background.widgets"].items():
            if isinstance(entry, dict) and "enable" in entry:  # not the canvas
                entry["enable"] = False
    STATE.parent.mkdir(parents=True, exist_ok=True)
    if own["face"]:
        shutil.copyfile(face, OWN_FACE)
    else:
        OWN_FACE.unlink(missing_ok=True)
    save(OWN, own)
    return own


def first_own():
    """Your own desktop the first time presets go off: the oldest preset backup's (from before presets were used),
    else the desktop now without the preset's widgets"""
    backups = usable_backups()
    if backups:
        b = backups[0]
        shell = load(b / SHELL_CONFIG.name) if (b / SHELL_CONFIG.name).is_file() else {}
        lockwall = (b / LOCKWALL.name).read_text() if (b / LOCKWALL.name).is_file() else None
        face = next((f for f in (b / FACE.name, b / ".face") if f.is_file()), None)
        # light / dark then wasn't kept: as it is now
        return take_own(load(b / II_CONFIG.name), shell, lockwall, face, "", f"backup {b.name}")
    shell = load(SHELL_CONFIG) if SHELL_CONFIG.is_file() else {}
    lockwall = LOCKWALL.read_text() if LOCKWALL.is_file() else None
    return take_own(load(II_CONFIG), shell, lockwall, FACE, current_mode(), "the desktop, widgets off", widgets_off=True)


def own_widgets(now, own):
    """Your own widgets over the ones on now: a widget yours doesn't have is turned off (kept where it is), and the
    canvas and scale are yours (none: the screen's own)"""
    out = copy.deepcopy(now) if isinstance(now, dict) else {}
    own = own if isinstance(own, dict) else {}
    for key, entry in out.items():
        if key not in own and isinstance(entry, dict) and "enable" in entry:
            entry["enable"] = False
    out.update(copy.deepcopy(own))
    if "canvas" not in own:
        out["canvas"] = {"width": 0, "height": 0}
    if "scale" not in own:
        out["scale"] = 0
    return out


def put_back(ii, shell, own, keys=None):
    """What presets change as it is in `own` (own_settings()) into the two settings, for presets off and for undo (only
    `keys` of it then); nothing else in them is touched"""
    for path in OWN_II:
        key = ".".join(path)
        if keys is not None and key not in keys:
            continue
        if path == ("background", "widgets"):
            put(ii, path, own_widgets(dig(ii, path), own["ii"].get(key)))
        elif key == "background.wallpaperPath":
            # none of yours, the one on stays (undo() then takes it off)
            wp = own["ii"].get(key)
            if wp and Path(wp).is_file():
                put(ii, path, wp)
            elif wp:
                print(f"your wallpaper {wp} is gone: the one on stays, pick one of yours", file=sys.stderr)
        else:
            put(ii, path, copy.deepcopy(own["ii"].get(key, OWN_DEFAULTS[key])))
    for path in OWN_SHELL:
        key = ".".join(path)
        if keys is not None and key not in keys:
            continue
        put(shell, path, own["shell"].get(key, OWN_DEFAULTS[key]))


def disable():
    """Presets off: your own desktop back, and presets refused until --enable (the one on is remembered for it)"""
    ii = load(II_CONFIG)
    if not presets_on(ii):
        print("presets are off already")
        return
    try:
        own = load(OWN)
        if not isinstance(own.get("ii"), dict):
            raise ValueError
    except (OSError, ValueError, AttributeError):
        own = first_own()
    shell = load(SHELL_CONFIG) if SHELL_CONFIG.is_file() else {}
    # always the Caelestia bar and the defaults: only presets set these, so a kept value can only be a preset's
    bar = {".".join(path) for path in PRESET_BAR}
    put_back(ii, shell, {"ii": {k: v for k, v in own["ii"].items() if k not in bar}, "shell": own.get("shell", {})})
    ii.setdefault("background", {})["presetsEnabled"] = False
    current = CURRENT.read_text().strip() if CURRENT.is_file() else ""
    if current:
        LAST.write_text(current + "\n")
    own_face = OWN_FACE if own.get("face") and OWN_FACE.is_file() else None
    keep_face(own_face)  # before the first write too, as in undo()
    save(II_CONFIG, ii)
    if SHELL_CONFIG.is_file() or shell:
        save(SHELL_CONFIG, shell)
    LOCKWALL.parent.mkdir(parents=True, exist_ok=True)
    LOCKWALL.write_text(own.get("lockwall") or LOCKWALL_DEFAULT)
    replace_face(own_face)  # there was none: not the preset's left on
    PRESET_FACE.unlink(missing_ok=True)
    CURRENT.unlink(missing_ok=True)
    CURRENT_LIBRARY.unlink(missing_ok=True)
    CURRENT_WALLPAPER.unlink(missing_ok=True)
    print(f"presets off: your own desktop back (from {own.get('origin', 'preset-own.json')})"
          + (f"; {current} goes back on with --enable" if current else ""))
    palette = ii.get("appearance", {}).get("palette", {})
    scheme = palette.get("type")
    set_wallpaper(ii.get("background", {}).get("wallpaperPath"), own.get("mode") or None,
                  None if scheme in (None, "", "auto") else scheme, palette.get("accentColor", ""))


def enable(args):
    """Presets on: the desktop as it is now kept as your own (picks made while presets were off), then the preset that
    was on applied again, with a backup as any apply"""
    ii = load(II_CONFIG)
    if presets_on(ii):
        print("presets are on already")
        return
    shell = load(SHELL_CONFIG) if SHELL_CONFIG.is_file() else {}
    take_own(ii, shell, LOCKWALL.read_text() if LOCKWALL.is_file() else None, FACE, current_mode(), "presets turned on")
    ii.setdefault("background", {})["presetsEnabled"] = True
    save(II_CONFIG, ii)
    def usable(n):
        return bool(n and safe_name(n) and (LIBRARY / n).is_dir() and preset_json(LIBRARY / n))
    last = LAST.read_text().strip() if LAST.is_file() else ""
    # the focused workspace's own preset when it has one (presets per workspace on), else the one that was on
    ws = focused_workspace()
    name = target if (target := workspaces().get(ws) if ws else None) and usable(target) else last
    if usable(name):
        print(f"presets on: {name} again")
        args.keep_workspaces = True  # no workspace given this one: each keeps its own
        apply(LIBRARY / name, args)
        LAST.unlink(missing_ok=True)
    else:
        print("presets on (no preset to put back: pick one)")


def set_wallpaper(path, mode=None, scheme=None, accent=""):
    # end-4's switchwall.sh, waited for (the shell follows the wallpaper it saves), so its colour runs don't overlap:
    # a new wallpaper always clears the accent colour, so a preset's accent goes on after it, with the wallpaper kept
    # (--noswitch). mode: light / dark, None keeps the current one; scheme: the colour style (scheme-rainbow, ...)
    if not (path and Path(path).is_file()):
        return
    if not os.access(SWITCHWALL, os.X_OK):
        subprocess.run(["qs", "-c", "ii", "ipc", "call", "wallpaper", "set", str(path)], check=False)
        return
    opts = (["--mode", mode] if mode else []) + (["--type", scheme] if scheme else [])
    runs = [["--image", str(path)]] + ([["--noswitch", "--color", accent]] if accent else [])
    for run in runs:
        # its upscale question (notify-send) waits in the background: on a pipe of ours it would keep a reader (Nexus,
        # `| tail`) waiting for the answer, so its errors go through a file
        with tempfile.TemporaryFile("w+") as err:
            try:
                r = subprocess.run([str(SWITCHWALL), *run, *opts], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                   stderr=err, check=False, timeout=120)
            except subprocess.TimeoutExpired:
                print(f"switchwall.sh {' '.join(run)}: no answer in 2 min", file=sys.stderr)
                continue
            err.seek(0)
            if r.returncode:
                print(f"switchwall.sh {' '.join(run)}: exit {r.returncode}\n{err.read()}", file=sys.stderr)


def apply(preset_arg, args):
    """A preset onto the desktop (args: mode, wallpapers, dry_run, step, workspace)"""
    # picked by hand: given to the workspace that's focused (with presets per workspace on); by a switch or --enable: not
    picked_on = None if args.workspace or getattr(args, "keep_workspaces", False) else focused_workspace()
    pdir = preset_arg if preset_arg.is_dir() else LIBRARY / preset_arg
    if not pdir.is_dir():
        sys.exit(f"no preset {preset_arg} (installed ones: tools/preset-import.py --list)")
    pdir = pdir.resolve()
    def as_dict(v):
        return v if isinstance(v, dict) else {}

    # read as data from someone else: anything of the wrong kind is as good as not there
    try:
        meta = as_dict(load(pdir / "meta.json")) if (pdir / "meta.json").is_file() else {}
        js = preset_json(pdir)
        if not js:
            sys.exit(f"{pdir}: expected one preset .json next to meta.json")
        preset = as_dict(load(js))
    except (ValueError, RecursionError) as e:
        sys.exit(f"{pdir}: can't read it ({type(e).__name__})")
    name = pdir.name
    search = [pdir, (args.wallpapers or pdir.parent.parent).resolve(), BLAPPLES_PICS]
    # no linked folder: presets/zz -> ~/Pictures/private in a clone passes inside(), which follows the folder's link too
    search += [d for d in sorted(pdir.parent.iterdir()) if d.is_dir() and not d.is_symlink() and d != pdir]

    pbg = as_dict(preset.get("background"))
    pwidgets = {k: v for k, v in as_dict(pbg.get("widgets")).items() if isinstance(v, dict)}
    applied, skipped = [], []

    # pictures: copied next to each other in Pictures/Wallpapers/presets/<name> (the shell's wallpaper browser has that
    # path in a bash -c: nothing of a folder's name that a shell would act on)
    out = PICTURES / "Wallpapers/presets" / re.sub(r"[^\w .+@-]", "_", name)
    def picture(path_or_name):
        if not path_or_name or not isinstance(path_or_name, str):
            return None
        pic = Path(path_or_name).name
        # a picture, not any file; and not a name that does something in the scripts it goes through
        if Path(pic).suffix.lower() not in IMAGE_TYPES | VIDEO_TYPES or not plain_name(pic):
            skipped.append(f"not a picture: {pic}")
            return None
        src = find_picture(pic, search)
        if not src:
            skipped.append(f"picture not found: {pic}")
            return None
        if src.parent == BLAPPLES_PICS:
            return src  # already on this computer
        dst = out / src.name
        same = dst.is_file() and dst.stat().st_size == src.stat().st_size and dst.stat().st_mtime == src.stat().st_mtime
        if not args.dry_run and not same:  # copied already: a workspace switch doesn't copy them all again
            out.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        return dst

    for w in meta["wallpapers"] if isinstance(meta.get("wallpapers"), list) else []:
        picture(w)
    wallpaper = picture(pbg.get("wallpaperPath"))
    lockwall = picture(pbg.get("lockWall"))
    avatar = picture(meta.get("avatar") or as_dict(preset.get("profile")).get("avatarPicture"))
    banner = picture(meta.get("banner") or as_dict(preset.get("sidebar")).get("bannerImage"))

    ii = load(II_CONFIG)
    widgets = ii.setdefault("background", {}).setdefault("widgets", {})
    widgets["canvas"] = dict(PRESET_CANVAS)
    for key in WIDGETS:
        if key not in pwidgets:
            widgets.setdefault(key, {})["enable"] = False
            continue
        entry, bad, moved = clean_widget(key, pwidgets[key])
        skipped += [f"{b} (not a value this shell takes)" for b in bad] + moved
        if key == "visualizer":
            entry = {**VISUALIZER_DEFAULTS, **entry}
        if key in ("customImage", "imageCard", "sticker"):
            img = picture(meta.get(key) or entry.get("path"))
            entry["path"] = str(img) if img else ""
        widgets[key] = entry
        applied.append(f"widget {key}" + ("" if entry.get("enable") else " (off)"))
    for key in sorted(set(pwidgets) - set(WIDGETS)):
        if isinstance(pwidgets[key], dict) and pwidgets[key].get("enable"):
            skipped.append(f"widget {key} (not ported)")

    # the user card shows these
    ii["background"]["lockWall"] = str(lockwall) if lockwall else ""
    ii.setdefault("sidebar", {})["bannerImage"] = str(banner) if banner else ""
    if banner:
        applied.append(f"banner {banner.name}")

    # the colours: the style, the accent colour they're made from (none: from the wallpaper) and light / dark. end4-pC
    # keeps light / dark out of presets, so meta.json "mode" (or --mode) says which one the preview was taken in
    palette = as_dict(as_dict(preset.get("appearance")).get("palette"))
    # "auto" (most presets) goes into the config too: switchwall.sh then picks the style from the wallpaper
    # (scheme_for_image.py) for an accent colour's scheme, as end-4 did for the preview; left as it was, the last
    # preset's style (a grey neutral, say) made it. It isn't passed as --type, which would also leave a named scheme
    # picked in Nexus (and Caelestia's smart scheme) for wallpaper colours
    scheme = palette.get("type") or "auto"
    if not (isinstance(scheme, str) and re.fullmatch(r"auto|scheme-[a-z-]+", scheme)):
        skipped.append(f"colour style {scheme!r}")
        scheme = "auto"
    accent = palette.get("accentColor") or ""
    if accent and not (isinstance(accent, str) and re.fullmatch(r"#?[0-9A-Fa-f]{6}", accent)):  # else: switchwall's picker
        skipped.append(f"accent colour {accent!r}")
        accent = ""
    mode = args.mode or meta.get("mode")
    if mode and mode not in ("light", "dark"):
        skipped.append(f"mode {mode!r}")
        mode = None
    iipalette = ii.setdefault("appearance", {}).setdefault("palette", {})
    if scheme:
        iipalette["type"] = scheme
        applied.append(f"scheme {scheme}")
    iipalette["accentColor"] = accent
    applied.append(f"accent colour {accent}" if accent else "colours from the wallpaper")
    if mode:
        applied.append(f"{mode} mode")

    # the bar: end-4's as the preset arranges it, or Caelestia's, never both (bar_family()). The whole end4pc tree is
    # written either way, so the next preset starts from the defaults and not from this one's values
    end4pc, info = clean_end4pc(preset)
    skipped += [f"{b} (not a value this shell takes)" for b in info["bad"]] + info["moved"]
    # pins changed by hand on the dock for this installed preset win over its own (a preset run from a folder has none)
    from_library = pdir.parent == LIBRARY.resolve()
    pins = stored_pins(name) if from_library else None
    if pins is not None:
        end4pc["dock"]["pinnedApps"] = pins
    family, why = bar_family(ii, preset, end4pc, info["unported"])
    if family != "ii":
        end4pc["dock"]["enable"] = False  # the dock only ever goes with end-4's bar
    ii["panelFamily"] = family
    ii["end4pc"] = end4pc
    if family == "ii":
        items = sum(len(end4pc["bar"]["layouts"][k]) for k in LAYOUTS)
        dock = ", dock" + (" (your pins)" if pins is not None else "") if end4pc["dock"]["enable"] and DOCK_SUPPORTED else ""
        # written either way (the setting acts at once on the preset in use); said as what the screen shows
        used = dig(ii, ("background", "usePresetLayout")) is True
        (applied if used else skipped).append(f"end-4 bar ({items} items){dock}"
                                              + ("" if used else ' ("Use its layout too" is off: the Caelestia bar stays)'))
    else:
        applied.append(f"Caelestia bar ({why})")
    if info["unported"]:
        skipped.append("bar items not ported yet: " + ", ".join(info["unported"]))

    shell = load(SHELL_CONFIG) if SHELL_CONFIG.is_file() else {}
    sbg = shell.setdefault("background", {})
    # one visualiser: the preset's (the visualizer widget, on or off), not Caelestia's bars as well
    sbg.setdefault("visualiser", {})["enabled"] = False
    applied.append("Caelestia visualiser off")
    if as_dict(pwidgets.get("clock")).get("enable"):
        # one clock: the preset's, not Caelestia's desktop clock as well
        sbg.setdefault("desktopClock", {})["enabled"] = False
        applied.append("Caelestia desktop clock off")

    if wallpaper:
        applied.append(f"wallpaper {wallpaper.name}")
    if lockwall:
        applied.append(f"lock wallpaper {lockwall.name}")
    if avatar:
        applied.append(f"avatar {avatar.name}")
    skipped += ["the bar's weather, player and screens, the dock's ignore list, AI, apps, Hyprland options "
                "(not taken from presets)"]

    print(f"preset {name}:")
    for a in applied:
        print(f"  + {a}")
    for s in skipped:
        print(f"  - {s}")
    if args.dry_run:
        print("dry run: nothing changed")
        return
    if args.step:  # said before the colour pass, the slow part
        notify(name)

    changed = preset_changes(ii, shell, wallpaper, avatar)
    if avatar:
        # a switch makes no backup, and an undo deletes the one made here: an avatar you set yourself gets a copy that
        # stays. Before the first write, as in undo()
        keep_face(avatar)
    if not args.workspace:  # a switch isn't something to undo: Undo stays for the presets picked
        print(f"backup: {backup(changed)}  (undo: tools/preset-import.py --undo)")
    elif (last := usable_backups()) and (before := changed_since(last[-1])) is not None and changed - before:
        # but undoing the one picked goes back to before both, so what the switch changes counts as changed since then
        save(last[-1] / CHANGED, sorted(before | changed))
    save(II_CONFIG, ii)
    save(SHELL_CONFIG, shell)
    # always: a preset without one goes back to the desktop wallpaper, not the last preset's
    LOCKWALL.parent.mkdir(parents=True, exist_ok=True)
    LOCKWALL.write_text(LOCKWALL_DEFAULT + (f"$background_image = {lockwall}\n" if lockwall else ""))
    if avatar:
        replace_face(avatar, preset=True)
    # before the name: the shell reads both, and must not take the last preset's wallpaper for this one's
    CURRENT_WALLPAPER.write_text(f"{wallpaper or ''}\n")
    CURRENT.write_text(name + "\n")
    if from_library:
        CURRENT_LIBRARY.write_text(name + "\n")
    else:
        CURRENT_LIBRARY.unlink(missing_ok=True)
    give_workspace(name, picked_on)
    set_wallpaper(wallpaper, mode, None if scheme == "auto" else scheme, accent)


def main():
    sys.stdout.reconfigure(line_buffering=True)  # progress for Nexus as it comes, on a pipe too
    sys.stdout = Progress(sys.stdout)
    ap =argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("preset", nargs="?", type=Path)
    ap.add_argument("--wallpapers", type=Path)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--mode", choices=["light", "dark"], help="light or dark colours (default: the preset's meta.json \"mode\", else the current one)")
    ap.add_argument("--undo", action="store_true")
    ap.add_argument("--next", dest="step", action="store_const", const=1)
    ap.add_argument("--previous", dest="step", action="store_const", const=-1)
    ap.add_argument("--sync", nargs="?", const=True, metavar="REPO_DIR")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--save-layout", action="store_true")
    ap.add_argument("--settle-layout", action="store_true")
    ap.add_argument("--workspace", metavar="WS")
    ap.add_argument("--forget", nargs="?", const=True, metavar="WS")
    ap.add_argument("--catalog", action="store_true")
    ap.add_argument("--refresh", action="store_true")
    ap.add_argument("--thumbs", nargs="*", metavar="NAME")
    ap.add_argument("--install", metavar="NAME")
    ap.add_argument("--update", nargs="?", const=True, metavar="NAME")
    ap.add_argument("--uninstall", metavar="NAME")
    ap.add_argument("--add-source", metavar="LINK")
    ap.add_argument("--remove-source", metavar="OWNER/REPO")
    ap.add_argument("--enable", action="store_true")
    ap.add_argument("--disable", action="store_true")
    ap.add_argument("--set-pins", nargs="+", metavar=("NAME", "APP"))
    ap.add_argument("--reset-pins", metavar="NAME")
    args = ap.parse_args()
    commands = [c for c in ("preset", "step", "workspace", "undo", "sync", "list", "save_layout", "settle_layout", "forget",
                            "catalog", "install", "update", "uninstall", "enable", "disable", "add_source", "remove_source",
                            "set_pins", "reset_pins") if getattr(args, c)]
    commands += ["thumbs"] if args.thumbs is not None else []
    if len(commands) > 1:
        ap.error(f"one at a time: {', '.join('--' + c.replace('_', '-') for c in commands)}")

    try:
        # only reading GitHub and the library (and caches of their own): no lock, beside an apply
        if args.list:
            return list_presets(args.json)
        if args.catalog:
            return show_catalog(args.refresh, args.json)
        if args.thumbs is not None:
            return thumbs(args.thumbs)
    except NetError as e:
        sys.exit(str(e))

    # the dock's pins kept per preset: a file of their own with a lock of its own, beside applies (on or off)
    if args.set_pins:
        return set_pins(args.set_pins[0], args.set_pins[1:])
    if args.reset_pins:
        return reset_pins(args.reset_pins)

    # downloads one after another (two of the same preset would share its staging folder), beside applies and switches
    try:
        if args.add_source is not None or args.remove_source:
            with held("preset-download.lock"):  # its list and the catalog: one change at a time
                if args.remove_source:
                    return remove_source(args.remove_source)
                try:
                    result = add_source(args.add_source)
                except SourceError as e:
                    if args.json:
                        print(json.dumps({"ok": False, "code": e.code, "error": str(e)}, ensure_ascii=False))
                        sys.exit(1)
                    sys.exit(str(e))
                if args.json:
                    print(json.dumps(result, ensure_ascii=False))
                else:
                    print(f"{result['repo']}: {result['added']} of {result['total']} presets added, "
                          f"{len(result['skipped'])} duplicates skipped")
                    for d in result["skipped"]:
                        print(f"  - {d['name']}: the same as {d['of']}")
                return
        if args.install or args.update or args.sync is True:
            with held("preset-download.lock"):
                if args.install:
                    if not safe_name(args.install):
                        sys.exit(f"no preset {args.install} in the catalog")
                    cache, error = catalog()
                    if not find_entry(cache, args.install):  # new since the list was made, maybe
                        cache, error = catalog(refresh=True)
                    if not find_entry(cache, args.install):
                        sys.exit(f"no preset {args.install} in the catalog" + (f" ({error})" if error else ""))
                    return install(args.install, cache)
                return update(None if args.update in (None, True) else args.update)
    except (NetError, OSError) as e:
        sys.exit(str(e))

    # one at a time: an apply, an undo and a layout save each read preset-current and write the config, and a key held
    # down or pressed again mid-apply (switchwall takes seconds) would step from the same preset-current and run two
    # colour passes over each other; a --next / --previous then is dropped, the others wait
    STATE.parent.mkdir(parents=True, exist_ok=True)
    lock = open(STATE.parent / "preset.lock", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | (fcntl.LOCK_NB if args.step or args.workspace else 0))
    except BlockingIOError:
        # a workspace switch mid-apply: the shell asks again once this one is done (the last switch wins)
        sys.exit(BUSY if args.workspace else 0)
    # before anything below changes the settings: the first command after an update may be a preset (Ctrl+Super+P),
    # and "Use its layout too" is decided from what was on before it (settle_layout(); nothing once decided)
    if not args.dry_run:
        try:
            settle_layout()
        except (OSError, ValueError, AttributeError, TypeError, RecursionError) as e:
            if args.settle_layout:
                sys.exit(f"{II_CONFIG}: can't read it ({type(e).__name__}), nothing changed")
            # any other command says what is wrong with the settings itself, or doesn't need them
    if args.settle_layout:
        return
    try:
        if args.forget:
            return forget(args.forget)
        if args.sync:
            return sync(Path(args.sync))
        if args.uninstall:
            return uninstall(args.uninstall)
        if args.disable:
            return disable()
        if args.enable:
            return enable(args)
    except NetError as e:
        sys.exit(str(e))

    # presets off: none goes on (the keys, a workspace switch, Nexus), nor is a layout saved into one
    if (args.preset or args.step or args.workspace or args.undo or args.save_layout) and not presets_on():
        if not args.save_layout:
            print("presets are off (turn them on: Nexus > Wallpaper & style > Presets, or --enable)")
            if args.step:
                notify(tr("Presets are off"))
        return
    if args.save_layout:
        return save_layout()
    if args.undo:
        return undo()
    if args.step:
        args.preset = LIBRARY / step(args.step)
    if args.workspace:
        name = workspaces().get(args.workspace)
        current = CURRENT.read_text().strip() if CURRENT.is_file() else ""
        if not name or name == current:
            return  # none given, or on already
        args.preset = LIBRARY / name
    if not args.preset:
        ap.error("give a preset (or --next, --previous, --catalog, --install, --list, --undo, ...)")
    apply(args.preset, args)


if __name__ == "__main__":
    main()
