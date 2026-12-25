#!/usr/bin/env bash
# caelestia4: drawing on a screenshot (modules/caelestia/shot): what is saved, byte for byte, and the editor's own ways.
# The real ShotStage is exported from small made-up pictures and check.py reads the files: nothing is resampled at any
# monitor scale, and what "hide" covers can't be told from the result. Then the real ShotEditor, in an offscreen window
# instead of a layer surface, with QtTest events and stubs for magick, the clipboard and notify-send.
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/shot-export/run.sh        Exit: 0 passed, 1 failed
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")"
tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp:?}"' EXIT
ii=../../../dots/.config/quickshell/ii
mkdir -p "$tmp"/{bin,home,out,run/caelestia4-temp/shots}
chmod 700 "$tmp/run"
cp -R "$ii" "$tmp/shell"
# As in pins-ui: no compositor-only services, and windows without a compositor
find "$tmp/shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml ! -name RedrawWatch.qml -delete
cp -R ../network-spinner/stubs/. "$tmp/shell/"
cp shell.qml "$tmp/shell/"
sed -i -e '/WlrLayershell\./d' -e '/exclusionMode/d' -e '/^ *anchors {/,/^ *}/d' -e 's/PanelWindow {/ShotWindow {/' \
  "$tmp/shell/modules/caelestia/shot/ShotEditor.qml"
cat >"$tmp/shell/modules/caelestia/shot/ShotWindow.qml" <<'QML'
import QtQuick
import Quickshell
import qs.services
FloatingWindow {
    id: win
    implicitWidth: 800
    implicitHeight: 600
    Component.onCompleted: ShotWindows.list = [...ShotWindows.list, win]
    Component.onDestruction: ShotWindows.list = ShotWindows.list.filter(w => w !== win)
}
QML
cat >"$tmp/shell/services/ShotWindows.qml" <<'QML'
pragma Singleton
import Quickshell
Singleton { property var list: [] }
QML

python3 -I check.py make "$tmp"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
# The picture unchanged, so what the editor made can be read; its size from its own header
stub magick 'if [[ $1 == identify ]]; then f=${!#}; f=${f#PNG:}; read -r _ w h _ < <(head -c 40 "${f%"[0]"}" | tr "\n" " "); echo "${w}x$h"; exit; fi
[[ ! -e $HOME/fail ]] || exit 1
to=${!#}; cp -- "$1" "${to#PNG:}"'
stub wl-copy 'cat >"$HOME/copied.part"; mv "$HOME/copied.part" "$HOME/copied"'
stub notify-send 'printf "%s|" "$@" >>"$HOME/notified"; echo >>"$HOME/notified"'
stub xdg-user-dir 'echo "$HOME/Pictures"'

status=0
env -i PATH="$tmp/bin:$PATH" LANG=C.UTF-8 HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" TEST_DIR="$tmp" \
  QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" \
  QS_DISABLE_CRASH_HANDLER=1 dbus-run-session -- timeout 100 qs -p "$tmp/shell" --no-color >"$tmp/log" 2>&1 || status=$?
grep -E "PASS |FAIL " "$tmp/log" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /' || true
fails=0
python3 -I check.py read "$tmp" || fails=1
if ! grep -q "SHOT DONE 0" "$tmp/log" || grep -E "WARN.*shot/|ERROR|TypeError|ReferenceError" "$tmp/log" || [[ $fails -ne 0 ]]; then
  echo "FAIL: shot-export (qs exit $status), the end of its log:"
  tail -20 "$tmp/log" | sed "s#$tmp#TMP#g"
  exit 1
fi
echo "SMOKE OK"
