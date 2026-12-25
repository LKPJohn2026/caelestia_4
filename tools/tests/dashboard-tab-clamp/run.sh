#!/usr/bin/env bash
# caelestia4: the dashboard's selected tab follows the tab count (upstream fd630ffe). Turning tabs off in Nexus
# (Todo, Timer, ...) while a later tab is selected left ScreenState.dashboardTab past the end: an empty view, and
# dashNext / dashPrev stepping from a tab that no longer exists. Static check, nothing runs: the view clamps its
# index to the pane count, the pane Repeater writes a clamped index back when its count changes, the dashboard has
# no size when every tab is off, dashNext never sets -1, and a pane's loader doesn't read the panes' sizes.
# Usage: tools/tests/dashboard-tab-clamp/run.sh        Exit: 0 passed, 1 failed
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 1
qml=dots/.config/quickshell/ii/modules/caelestia
python3 -I - "$qml/dashboard/Content.qml" "$qml/Shortcuts.qml" <<'PY'
import re, sys
content, shortcuts = (open(p, encoding="utf-8").read() for p in sys.argv[1:3])
fail = 0

def check(cond, msg):
    global fail
    print(f"ok: {msg}" if cond else f"FAIL: {msg}")
    if not cond:
        fail = 1

check(re.search(r"readonly property int currentIndex: Math\.min\(root\.screenState\.dashboardTab, repeater\.count - 1\)", content),
      "the view's currentIndex is clamped to the pane count")
m = re.search(r"id: repeater\n(.*?)delegate:", content, re.S)
body = m.group(1) if m else ""
check(re.search(r"onCountChanged: \{\s*if \(root\.screenState\.dashboardTab >= count\)\s*root\.screenState\.dashboardTab = Math\.max\(0, count - 1\);", body),
      "the pane Repeater moves a selected tab past the end back to the last one")
check(re.search(r"nonAnimWidth: dashboardTabs\.length > 0 \?.*: 0", content)
      and re.search(r"nonAnimHeight: dashboardTabs\.length > 0 \?.*: 0", content),
      "the dashboard has no size when every tab is off")
m = re.search(r'name: "dashNext".*?onPressed: \{(.*?)\n        \}', shortcuts, re.S)
check(m is not None and "Math.max(0, Math.min(screenState.dashboardTab + 1, screenState.dashboardTabCount - 1))" in m.group(1),
      "dashNext never selects tab -1")
# A pane's loader never reads a size: loading a pane changes its width, so that was a binding loop (seen in the VM test
# when a click went past a tab)
m = re.search(r"active = Qt\.binding\(\(\) => \{(.*?)\n {28}\}\)", content, re.S)
check(m is not None and "pane.passing" in m.group(1) and not re.search(r"[wW]idth|visibleArea|pane\.x", re.sub(r"//.*", "", m.group(1))),
      "loading a pane doesn't depend on the panes' sizes")
check("??=" not in content, "no ??= in Content.qml")
sys.exit(fail)
PY
