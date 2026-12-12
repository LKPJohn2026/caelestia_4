#!/usr/bin/env bash
# caelestia4: animated desktop stickers (modules/caelestia/background/pcwidgets/images/StickerWidget.qml). Runs
# shell.qml in Quickshell offscreen (env -i, a made-up HOME and runtime dir) on small GIF and WebP fixtures, with the
# sticker's own `animated` regex put in, and checks:
#   - the file rule: GIF and WebP (any case) use AnimatedImage, other files keep the plain Image
#   - AnimatedImage decodes at sourceSize (the sticker keeps its decode at the drawn size)
#   - while paused (the sticker's gate: desktop covered, screen locked or hidden) no frame changes at all, so the
#     shadow layer is not rendered again; unpaused it plays again
#   - a single-frame GIF or WebP stops by itself after its first frame
# Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed. QS=<qs binary> tries a build not installed.
# Usage: tools/tests/sticker-animated/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
widget="$here/../../../dots/.config/quickshell/ii/modules/caelestia/background/pcwidgets/images/StickerWidget.qml"
QS=${QS:-qs}
for tool in "$QS" timeout sed grep; do
  command -v "$tool" >/dev/null || { echo "sticker-animated: $tool is not installed"; exit 2; }
done
re=$(sed -nE 's|^ *readonly property bool animated: .*(/\\\.\([a-z\|]+\)\$/i)\.test\(root\.imagePath\).*|\1|p' "$widget")
[[ -n $re ]] || { echo "sticker-animated: no 'animated' regex found in StickerWidget.qml"; exit 2; }
# caelestia4: the gate reads GlobalStates (module qs). Without `import qs` the binding throws and the sticker stays
# paused on its first frame, which the offscreen run below can't see (it drives its own gate)
if grep -q 'GlobalStates\.' "$widget" && ! grep -qx 'import qs' "$widget"; then
  echo "FAIL: StickerWidget.qml uses GlobalStates but does not import qs"; exit 1
fi
echo "ok: StickerWidget.qml imports qs for GlobalStates"
T=$(mktemp -d /var/tmp/c4-sticker-animated.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/shell" "$T/home"/{.config,.local/state,.cache,.local/share} "$T/run"
chmod 700 "$T/run"
cp -R "$here/fixtures" "$T/shell/"
qml=$(<"$here/shell.qml")
printf '%s\n' "${qml//@ANIMATED_RE@/$re}" >"$T/shell/shell.qml"
env -i PATH="$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" \
  XDG_CACHE_HOME="$T/home/.cache" XDG_DATA_HOME="$T/home/.local/share" XDG_RUNTIME_DIR="$T/run" \
  QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 ${QML_IMPORT_PATH:+QML_IMPORT_PATH="$QML_IMPORT_PATH"} \
  timeout 30 "$QS" -p "$T/shell" --no-color >"$T/out.log" 2>&1
grep -oE '(ok|FAIL): .*|SMOKE OK' "$T/out.log"
if grep -qx '.*SMOKE OK' "$T/out.log"; then exit 0; fi
grep -E 'ERROR|WARN|caused by' "$T/out.log" | tail -10
exit 1
