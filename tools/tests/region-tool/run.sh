#!/usr/bin/env bash
# caelestia4: the region selector (modules/caelestia/regionSelector) with what it hands a selection to: the clipboard, a
# pinned picture, drawing in place, Swappy. The real RegionSelector, RegionSelection, Pins and ShotEditor on a made-up
# screen, in offscreen windows instead of layer surfaces, with QtTest events. grim, magick, the clipboard, swappy, pgrep and
# notify-send are stubs. shell.qml goes on when what it waits for is there, never after a time.
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/region-tool/run.sh        Exit: 0 passed, 1 failed
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT
ii=../../../dots/.config/quickshell/ii
mkdir -p "$tmp"/{bin,home,run}
chmod 700 "$tmp/run"
cp -R "$ii" "$tmp/shell"
# As in pins-ui: no compositor-only services, and windows without a compositor
find "$tmp/shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml ! -name RedrawWatch.qml -delete
cp -R ../network-spinner/stubs/. "$tmp/shell/"
cp shell.qml "$tmp/shell/"
sed -i -e '/WlrLayershell\./d' -e '/exclusionMode/d' -e '/^ *anchors {$/,/^ *}/d' \
  -e 's/property HyprlandMonitor hyprlandMonitor: .*/property var hyprlandMonitor: ({name: "one", scale: 1.25, x: 0, y: 0, activeWorkspace: null})/' \
  -e 's/ScreencopyView {/Item {/' -e '/^ *live: false$/d' -e '/captureSource: /d' \
  "$tmp"/shell/modules/caelestia/{regionSelector/RegionSelection,shot/ShotEditor}.qml
for kind in regionSelector/RegionSelection shot/ShotEditor; do
  sed -i "s/PanelWindow {/${kind#*/}Window {/" "$tmp/shell/modules/caelestia/$kind.qml"
  cat >"$tmp/shell/modules/caelestia/${kind}Window.qml" <<QML
import QtQuick
import Quickshell
import qs.services
FloatingWindow {
    id: win
    readonly property string kind: "${kind%/*}"
    implicitWidth: 800
    implicitHeight: 600
    Component.onCompleted: ToolWindows.list = [...ToolWindows.list, win]
    Component.onDestruction: ToolWindows.list = ToolWindows.list.filter(w => w !== win)
}
QML
done
cat >"$tmp/shell/services/ToolWindows.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { property var list: [] }
QML
cat >"$tmp/shell/services/HyprlandData.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton {
    property var windowList: []
    property var layers: ({})
}
QML
cat >"$tmp/screens.json" <<'JSON'
{"synchronousWindowSystemEvents": true, "windowFrameMargins": false, "screens": [
  {"name": "one", "x": 0, "y": 0, "width": 800, "height": 600, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}]}
JSON

# The frozen screen: 1000 x 750 pixels for 800 x 600
python3 -I -c 'import sys; w, h = 1000, 750; sys.stdout.buffer.write(b"P6\n%d %d\n255\n" % (w, h) + bytes([200, 60, 60]) * (w * h))' >"$tmp/screen"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
stub grim 'cp "$TEST_DIR/screen" "${!#}"'
# Says what it was asked for; the picture stays as large as it was
stub magick 'if [[ $1 == identify ]]; then echo 125x100; exit; fi
echo "$2 $3" >>"$HOME/cut"; to=${!#}; if [[ $to == PNG:- ]]; then cat "$1"; else cp -- "$1" "${to#PNG:}"; fi'
stub wl-copy 'cat >"$HOME/copied.part"; mv "$HOME/copied.part" "$HOME/copied"'
stub swappy 'cat >/dev/null; echo "$*" >"$HOME/swappy"'
stub pgrep 'exit 1'
stub notify-send 'printf "%s|" "$@" >>"$HOME/notified"'

status=0
env -i PATH="$tmp/bin:$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" TEST_DIR="$tmp" USER=test \
  QT_QPA_PLATFORM="offscreen:configfile=$tmp/screens.json" QT_QUICK_BACKEND=software \
  QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
  QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- timeout 100 qs -p "$tmp/shell" --no-color >"$tmp/log" 2>&1 || status=$?
grep -E "PASS |FAIL " "$tmp/log" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /' || true
if ! grep -q "REGION DONE 0" "$tmp/log" || grep -E "WARN.*(shot/|regionSelector/|Region Selector)|ERROR|TypeError|ReferenceError" "$tmp/log"; then
  echo "FAIL: region-tool (qs exit $status), the end of its log:"
  tail -20 "$tmp/log" | sed "s#$tmp#TMP#g"
  exit 1
fi
echo "SMOKE OK"
