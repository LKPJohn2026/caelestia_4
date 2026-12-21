#!/usr/bin/env python3
"""caelestia4: offline test of the Default player mirror (owner decision 3, E4BAR-06): end-4's
bar.media.preferredPlayer follows Caelestia's services.defaultPlayer, so end-4's MprisController (the desktop media
widget, and a preset's end-4 bar media, dynamic island and dock) picks the player the Caelestia bar does.

  python3 -I tools/tests/player-mirror/run.py

Checked, reading files only (no shell is started): ServiceLoader.end4Wanted maps bar.media.preferredPlayer to
playerName(GlobalConfig.services.defaultPlayer); ignored.json says it is synced from c:services.defaultPlayer; and
MprisController still picks its player from bar.media.preferredPlayer. ServiceLoader's playerName itself is taken
out of the QML and run under node against stand-in aliases: an alias (services.playerAliases {from, to}) goes back
to the player's own identity, any other name is kept (trimmed), and an empty one stays empty (then the player played
last wins, as before). Without node the run part is skipped (a failure when CI=true).
"""
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
II = ROOT / "dots/.config/quickshell/ii"
fails = 0


def check(ok, what):
    global fails
    print(("ok: " if ok else "FAIL: ") + what)
    if not ok:
        fails += 1


loader = (II / "modules/caelestia/ServiceLoader.qml").read_text()
check(re.search(r'"bar\.media\.preferredPlayer":\s*root\.playerName\(GlobalConfig\.services\.defaultPlayer\)', loader)
      is not None, "ServiceLoader.end4Wanted: bar.media.preferredPlayer from playerName(services.defaultPlayer)")
ignored = json.loads((II / "modules/caelestia/nexus/registry/ignored.json").read_text())
check("Synced from c:services.defaultPlayer (ServiceLoader)" in ignored.get("e4:bar.media.preferredPlayer", ""),
      "ignored.json: e4:bar.media.preferredPlayer is synced from c:services.defaultPlayer")
mpris = (II / "services/MprisController.qml").read_text()
check(re.search(r"Config\.options\.bar\.media\.preferredPlayer", mpris) is not None,
      "MprisController picks its player from bar.media.preferredPlayer")

# playerName as plain JS: the QML function with its type annotations taken off
m = re.search(r"^    function playerName\(shown: string\): string \{\n(.*?)^    \}\n", loader, re.M | re.S)
check(m is not None, "ServiceLoader.playerName found")
node = shutil.which("node")
if m and not node:
    if os.environ.get("CI") == "true":
        check(False, "node is installed (needed to run playerName)")
    else:
        print("skip: node is not installed (playerName not run)")
elif m:
    js = (
        "const cases = JSON.parse(process.argv[1]); const out = [];\n"
        "for (const c of cases) {\n"
        "  const GlobalConfig = { services: { playerAliases: { values: c.aliases } } };\n"
        "  const playerName = function (shown) {\n" + m.group(1) + "  };\n"
        "  out.push(playerName(c.shown));\n"
        "}\n"
        "process.stdout.write(JSON.stringify(out));\n"
    )
    aliases = [{"from": "spotify", "to": "Spotify"}, {"from": " mpv ", "to": "Video"}]
    cases = [
        ({"aliases": aliases, "shown": "Spotify"}, "spotify", "an alias goes back to the identity"),
        ({"aliases": aliases, "shown": "Video"}, "mpv", "an alias's identity is trimmed"),
        ({"aliases": aliases, "shown": " Firefox "}, "Firefox", "a name with no alias is kept, trimmed"),
        ({"aliases": [], "shown": "Spotify"}, "Spotify", "no aliases: the name itself"),
        ({"aliases": aliases, "shown": ""}, "", "empty stays empty (the player played last wins)"),
    ]
    r = subprocess.run([node, "-e", js, json.dumps([c for c, _, _ in cases])], capture_output=True, text=True,
                       timeout=60)
    got = json.loads(r.stdout) if r.returncode == 0 and r.stdout else None
    check(got is not None, "playerName runs under node" + ("" if got is not None else f": {r.stderr.strip()}"))
    for i, (_, want, what) in enumerate(cases):
        if got is not None:
            check(got[i] == want, f"playerName: {what} ({got[i]!r})")

if fails:
    print(f"player-mirror tests: {fails} failed")
    sys.exit(1)
print("player-mirror tests: OK")
