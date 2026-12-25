#!/usr/bin/env python3
"""caelestia4: the "game" tag rules of hyprland/gaming.lua against window classes and titles that games and other apps
really have. Hyprland matches with RE2, a full match; Python's re takes these patterns the same way (\\d, (?i))."""
import re
import sys

src = open(sys.argv[1], encoding="utf-8").read()
fails = 0


def check(cond, what):
    global fails
    print(("ok: " if cond else "FAIL: ") + what)
    fails += 0 if cond else 1


def rule(name):
    """The match table of the rule named `name`, as {prop: lua string}"""
    m = re.search(r'name = "%s",\s*match = \{([^}]*)\}' % re.escape(name), src)
    assert m, name
    return {k: v.encode().decode("unicode_escape") for k, v in re.findall(r'(\w+) = "((?:[^"\\]|\\.)*)"', m.group(1))}


def full(pattern, text):
    return re.fullmatch(pattern, text) is not None


steam = rule("game-steam")["class"]
for c in ["steam_app_1086940", "steam_app_default", "gamescope"]:
    check(full(steam, c), f"game-steam: {c}")
for c in ["steam", "Steam", "steamwebhelper", "steam_app_"]:
    check(not full(steam, c), f"game-steam: not {c}")

wine = rule("game-wine")
check(wine.get("class") and "xwayland = true" in re.search(r'name = "game-wine",\s*match = \{([^}]*)\}', src).group(1),
      "game-wine: Xwayland windows only")
for c in ["eldenring.exe", "GAME.EXE", "Launcher.Exe"]:
    check(full(wine["class"], c), f"game-wine: {c}")
for c in ["firefox", "exe", "notes.exe.txt"]:
    check(not full(wine["class"], c), f"game-wine: not {c}")

mc = rule("game-minecraft")["class"]
mct = rule("game-minecraft-title")["initial_title"]
for c in ["Minecraft 1.21.4", "Minecraft* 1.20.1", "minecraft", "Minecraft"]:
    check(full(mc, c), f"game-minecraft: class {c}")
for c in ["minecraft-launcher", "Minecraft Launcher", "PrismLauncher"]:
    check(not full(mc, c), f"game-minecraft: not class {c}")
for t in ["Minecraft 1.21.4", "Minecraft* 1.20.1"]:
    check(full(mct, t), f"game-minecraft-title: {t}")
for t in ["minecraft - Google Search — Mozilla Firefox", "Minecraft Launcher", "Watching minecraft videos"]:
    check(not full(mct, t), f"game-minecraft-title: not {t}")

effects = re.search(r'name = "game-effects",\s*match = \{ tag = "game" \},([^}]*)\}', src)
defaults = re.search(r'effects = \{([^}]*)\}', src)
keys = ("immediate", "render_unfocused", "no_shortcuts_inhibit")
check(effects and all(f"{k} = e.{k} ~= false" in effects.group(1) for k in keys)
      and defaults and all(f"{k} = true" in defaults.group(1) for k in keys),
      "one effect rule on the tag: immediate, render_unfocused, no_shortcuts_inhibit (GAMING.effects, all on)")
# not_games: Lua patterns; the few signs these use mean the same in Python's re with % as \
not_games = [p.replace("%", "\\") for p in re.findall(r'"([^"]*)"', re.search(r"not_games = \{([^}]*)\}", src).group(1))]
for c in ["blender", "Blender", "krita", "org.kde.krita", "Godot", "obs", "com.obsproject.Studio",
          "firefox", "firefox-developer-edition", "org.mozilla.firefox", "librewolf", "LibreWolf", "zen", "zen-browser",
          "chromium", "Chromium", "google-chrome", "brave-browser", "vivaldi-stable", "microsoft-edge", "Opera",
          "discord", "vesktop", "Slack", "signal", "org.telegram.desktop", "Spotify"]:
    check(any(re.search(p, c) for p in not_games), f"not_games: {c}")
for c in ["dota2", "Celeste", "observer", "hl2_linux", "com.example.krita", "zenith", "chromium-bsu", "Operation", "Signalis", "bravery"]:
    check(not any(re.search(p, c) for p in not_games), f"not_games: not {c}")
check(len(re.findall(r"\bimmediate = true", src)) == 1, "immediate is set only by the rule on the tag")
sys.exit(1 if fails else 0)
