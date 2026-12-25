#!/usr/bin/env bash
# caelestia4: pinned pictures (modules/caelestia/shot): the real Pins, PinLayer and Pin on two made-up screens, in
# offscreen windows instead of layer surfaces, with QtTest events. shot.sh is the real one too, with stubs for magick,
# the clipboard and notify-send. shell.qml goes on when what it waits for is there, never after a time.
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/pins-ui/run.sh        Exit: 0 passed, 1 failed
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
ii=../../../dots/.config/quickshell/ii
mkdir -p "$tmp"/{bin,home,run/caelestia4-temp/shots}
chmod 700 "$tmp/run"
cp -R "$ii" "$tmp/shell"
# As in bt-receive-ui, omit compositor-only services from the temporary import tree
find "$tmp/shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml ! -name RedrawWatch.qml -delete
cp -R ../network-spinner/stubs/. "$tmp/shell/"
cp shell.qml "$tmp/shell/"
sed -i -e '/WlrLayershell\./d' -e '/exclusionMode/d' -e '/^ *anchors {/,/^ *}/d' "$tmp/shell/modules/caelestia/shot/PinLayer.qml"
cat >"$tmp/shell/modules/caelestia/components/containers/StyledWindow.qml" <<'QML'
import QtQuick
import Quickshell
import qs.services
FloatingWindow {
    id: win
    property string name
    property var screen // in place of the window's own: the offscreen platform puts every window on the first one
    implicitWidth: screen.width
    implicitHeight: screen.height
    Component.onCompleted: PinWindows.list = [...PinWindows.list, win]
    Component.onDestruction: PinWindows.list = PinWindows.list.filter(w => w !== win)
}
QML
cat >"$tmp/shell/services/PinWindows.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { property var list: [] }
QML

# Two screens side by side
cat >"$tmp/screens.json" <<'JSON'
{"synchronousWindowSystemEvents": true, "windowFrameMargins": false, "screens": [
  {"name": "one", "x": 0, "y": 0, "width": 800, "height": 600, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1},
  {"name": "two", "x": 800, "y": 0, "width": 1000, "height": 700, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}]}
JSON

picture() { python3 -I -c 'import sys; w, h = 300, 200; sys.stdout.buffer.write(b"P6 %d %d 255\n" % (w, h) + bytes([200, 60, 60]) * (w * h))'; }
picture >"$tmp/picture"
cp "$tmp/picture" "$tmp/run/frozen"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
# The size of the picture is always the same; a frozen screen named "broken" can't be read
stub magick 'if [[ $1 == identify ]]; then echo 300x200; exit; fi
[[ $1 != *broken* ]] || exit 1
to=${!#}; cp -- "$1" "${to#PNG:}"'
stub wl-paste '[[ -e $HOME/clipboard ]] || exit 1; if [[ $1 == --list-types ]]; then echo image/png; else cat "$HOME/clipboard"; fi'
stub wl-copy 'cat >"$HOME/copied.part"; mv "$HOME/copied.part" "$HOME/copied"'
stub notify-send 'printf "%s|" "$@" >>"$HOME/notified"'
# A list from an earlier start: one picture that is there, one on a screen that is gone, one that is no plain name, one
# whose picture is gone; and a file nothing knows
shots=$tmp/run/caelestia4-temp/shots
cp "$tmp/picture" "$shots/old.png"; cp "$tmp/picture" "$shots/far.png"; : >"$shots/left-behind.png"
cat >"$shots/pins.json" <<'JSON'
{"hidden": false, "pins": [
  {"file": "old.png", "pxW": 300, "pxH": 200, "w": 300, "h": 200, "x": 40, "y": 40, "zoom": 1, "fade": 0.5, "through": false},
  {"file": "far.png", "pxW": 300, "pxH": 200, "w": 300, "h": 200, "x": 5000, "y": 40, "zoom": 1, "fade": 1, "through": true},
  {"file": "../../../home/precious.png", "pxW": 300, "pxH": 200, "w": 300, "h": 200, "x": 40, "y": 40, "zoom": 1, "fade": 1, "through": false},
  {"file": "none-99.png", "pxW": 300, "pxH": 200, "w": 300, "h": 200, "x": 40, "y": 40, "zoom": 1, "fade": 1, "through": false}]}
JSON
: >"$tmp/home/precious.png"

grep -q 'PanelLoader { component: CShot.PinLayer {} }' "$ii/panelFamilies/CaelestiaFamily.qml" ||
  { echo "FAIL: CaelestiaFamily.qml does not load PinLayer"; exit 1; }
status=0
env -i PATH="$tmp/bin:$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" TEST_FROZEN="$tmp/run/frozen" \
  QT_QPA_PLATFORM="offscreen:configfile=$tmp/screens.json" QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
  QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- timeout 100 qs -p "$tmp/shell" --no-color >"$tmp/log" 2>&1 || status=$?
grep -E "PASS |FAIL " "$tmp/log" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /' || true
fails=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fails=1; fi; }
check "a name in the list that is a path is left alone" '[[ -e $tmp/home/precious.png ]]'
check "of the closed ones only the file that was dropped into an app stays" '[[ $(ls "$shots" | grep -v "^pins.json") =~ ^screenshot-[-0-9_.]*png$ ]]'
# (other.png and none-N.png are pins without a file)
if ! grep -q "PINS DONE 0" "$tmp/log" || grep -Ev "/(other|none-[0-9]+)\.png" "$tmp/log" | grep -E "WARN.*(shot/|Pin)|ERROR|TypeError|ReferenceError" || [[ $fails -ne 0 ]]; then
  echo "FAIL: pins-ui (qs exit $status), the end of its log:"
  tail -20 "$tmp/log" | sed "s#$tmp#TMP#g"
  exit 1
fi
echo "SMOKE OK"
