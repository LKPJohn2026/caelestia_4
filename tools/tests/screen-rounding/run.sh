#!/usr/bin/env bash
# caelestia4: screen rounding (upstream df1bf2a5) is off by default and only drawn while border.screenRounding is
# above 0, scaled away under a fullscreen window like the frame (and gone while a preset's end-4 bar hides the frame),
# and has a Nexus row. Static checks only; nothing runs the shell.
# Usage: tools/tests/screen-rounding/run.sh        Exit: 0 passed, 1 failed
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

II = "dots/.config/quickshell/ii/modules/caelestia/"
hpp = open("third_party/caelestia-shell/plugin/src/Caelestia/Config/borderconfig.hpp").read()
check("CONFIG_PROPERTY(int, screenRounding, 0)" in hpp, "the plugin's default is 0 (square corners, as before)")

win = open(II + "drawers/ContentWindow.qml").read()
check(re.search(r"property real screenRounding: contentItem\.Config\.border\.screenRounding \* \(1 - fsTransitionProg\) \* \(1 - frameHiddenProg\)\n", win),
      "the radius goes to 0 with the frame under a fullscreen window, and while the end-4 bar hides the frame")
check(re.search(r"\n    readonly property real frameHiddenProg: E4PC\.End4PcState\.caelestiaHidden \? 1 : 0\n", win)
      and not re.search(r"Behavior on frameHiddenProg", win),
      "the frame is hidden by End4PcState.caelestiaHidden alone, at once (no Behavior)")
m = re.search(r"\n    Loader \{(.*?)\n    \}", win, re.S)
check(m and "active: root.screenRounding > 0" in m.group(1), "the corners are loaded only while the radius is above 0")
check(m and "ScreenCorners {" in m.group(1) and "radius: root.screenRounding" in m.group(1), "the loader shows ScreenCorners")
check("mask: hasFullscreen ? emptyRegion : regions" in win, "the window's input mask is still the drawer regions only")

corners = open(II + "drawers/ScreenCorners.qml").read()
check(corners.count("    Corner {") == 4, "four corners")
check(all(f"rotation: {r}" in corners for r in (90, 180, 270)), "rotated for each corner")
check('fillColor: "black"' in corners, "filled black")

reg = open(II + "nexus/registry/RegAppearance.qml").read()
check('"c:border.screenRounding": {' in reg, "Nexus has a row for it")
check('setting: "c:border.screenRounding"' in open(II + "nexus/pages/wallandstyle/LookPage.qml").read(),
      "the row is on Look & feel")
check('"c:border.screenRounding"' not in open(II + "nexus/registry/ignored.json").read(), "it is not listed as unused")
print("screen-rounding: " + ("FAILED" if fail else "passed"))
sys.exit(fail)
PY
