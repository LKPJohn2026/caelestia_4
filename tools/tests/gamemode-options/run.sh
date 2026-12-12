#!/usr/bin/env bash
# caelestia4: game mode applies utilities.gameMode.options (upstream b9a15ba9) and the plugin's default is the list
# the adapter used to apply, so nothing changes for a shell.json without the key. Static checks only; nothing runs
# the shell or Hyprland. Usage: tools/tests/gamemode-options/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
command -v python3 >/dev/null || { echo "skip: python3 is not installed"; exit 0; }
python3 -I - <<'PY'
import re, sys
fail = 0
def check(cond, msg):
    global fail
    print(("ok" if cond else "FAIL") + ": " + msg)
    if not cond:
        fail = 1

adapter = open("dots/.config/quickshell/ii/modules/caelestia/adapters/GameMode.qml").read()
check("Hypr.extras.applyOptions(GlobalConfig.utilities.gameMode.options)" in adapter,
      "the adapter applies utilities.gameMode.options")
check('"general:gaps_out"' not in adapter, "the adapter has no fixed option list of its own")

hpp = open("third_party/caelestia-shell/plugin/src/Caelestia/Config/utilitiesconfig.hpp").read()
m = re.search(r"class UtilitiesGameMode\b.*?CONFIG_PROPERTY\(QVariantMap, options,(.*?)\}\)\)", hpp, re.S)
check(m, "the plugin has UtilitiesGameMode.options")
defaults = dict((k, int(v)) for k, v in re.findall(r'\{ u"([^"]+)"_s, (-?\d+) \}', m.group(1))) if m else {}
before = {
    "animations:enabled": 0, "decoration:shadow:enabled": 0, "decoration:blur:enabled": 0, "general:gaps_in": 0,
    "general:gaps_out": 0, "general:border_size": 1, "decoration:rounding": 0, "general:allow_tearing": 1,
}
check(defaults == before, "the plugin's default is the list game mode applied before (%s)" % defaults)
check("CONFIG_GLOBAL_SUBOBJECT(UtilitiesGameMode, gameMode)" in hpp, "gameMode is a GlobalConfig subobject")
# The state at start-up is read from animations:enabled, so the default has to turn animations off
check(defaults.get("animations:enabled") == 0, "the default turns animations off")

reg = open("dots/.config/quickshell/ii/modules/caelestia/nexus/registry/RegHyprland.qml").read()
check('"c:utilities.gameMode.options": {' in reg, "Nexus has a row for it")
page = open("dots/.config/quickshell/ii/modules/caelestia/nexus/pages/hyprland/HyprRenderingPage.qml").read()
m = re.search(r'setting: "c:utilities\.gameMode\.options"(.*?)\n            \}', page, re.S)
check(m and 'type: "real"' in m.group(1), "the Nexus row takes numbers only (the plugin writes values into a Lua eval)")
ign = open("dots/.config/quickshell/ii/modules/caelestia/nexus/registry/ignored.json").read()
check('"c:utilities.gameMode.options"' not in ign, "it is not listed as unused")
print("gamemode-options: " + ("FAILED" if fail else "passed"))
sys.exit(fail)
PY
