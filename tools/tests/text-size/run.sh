#!/usr/bin/env bash
# caelestia4: the text size (Nexus > Look & feel > Text size) and the screen's scale, in Quickshell without a desktop.
# shell.qml reads the real Appearance and WidgetScale at 70, 100, 125 and 150 % text on screens of
# different scales: at 100 % every size is exactly the one it always was, at the others it keeps its proportion, a
# desktop widget doesn't follow, and a picture is decoded at the pixels it covers. Then static checks: no setting's
# default follows the text size, and everything beside the Caelestia bar uses the bar's own width.
#
# Isolation: a temporary copy of the files under test, the offscreen Qt platform, env -i, a made-up HOME and runtime
# directory; no D-Bus. Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/text-size/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs timeout; do
  command -v "$tool" >/dev/null || { echo "text-size: $tool is not installed"; exit 2; }
done
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-text-size.XXXXXX") || exit 2
trap 'rm -rf -- "$T"' EXIT
# Only what Appearance and Config need: the rest of qs.services, and Session.qml, need a compositor to load at all
mkdir -p "$T/shell/modules/common" "$T/shell/services"
cp "$here/shell.qml" "$T/shell/"
cp "$II"/modules/common/*.qml "$T/shell/modules/common/"
cp -R "$II/modules/common/functions" "$T/shell/modules/common/"
rm -f "$T/shell/modules/common/functions/Session.qml"
mkdir "$T/shell/modules/common/widgets" # the lock screen's toolbar and password field
cp "$II"/modules/common/widgets/{Toolbar,ToolbarTextField,StyledRectangularShadow}.qml "$T/shell/modules/common/widgets/"
cp "$II/services/Translation.qml" "$T/shell/services/"

fail=0
for run in "0.7 1" "1 1" "1 1.5" "1.25 1.25" "1.5 1.5" "1.5 2"; do
  read -r text screen <<<"$run"
  home="$T/$text-$screen"
  mkdir -p "$home"/{.config/caelestia,.local/state,.cache,.local/share,run}; chmod 700 "$home/run"
  printf '{"appearance": {"font": {"scale": %s}}}\n' "$text" >"$home/.config/caelestia/shell.json"
  out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
    XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
    XDG_RUNTIME_DIR="$home/run" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 \
    QML_IMPORT_PATH="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}" SCALE="$text" QT_SCALE_FACTOR="$screen" \
    timeout 60 qs -p "$T/shell" --no-color 2>&1); status=$?
  if grep -q 'TEXT SIZE DONE fails=0' <<<"$out"; then
    echo "ok: text $text on a screen at $screen: $(grep -c 'PASS ' <<<"$out") sizes"
  else
    echo "FAIL: text $text on a screen at $screen (qs exit $status)"; fail=1
    grep -E 'FAIL |ERROR|caused by|is not a type|rror:' <<<"$out" | sed "s#$T#T#g" | tail -15
  fi
done

if grep -nE 'property [A-Za-z]+ [A-Za-z]+: *Appearance\.' "$II/modules/common/Config.qml"; then
  echo "FAIL: a setting's default above follows Appearance, so it would be saved into config.json"; fail=1
else echo "ok: no setting's default follows the text size"; fi
# the bar is innerWidth times the text size: a bare innerWidth would leave things under it, or apart from it
if grep -rnE --include='*.qml' 'sizes\.bar\.innerWidth' "$II/modules" | grep -vE 'innerWidth \* Math\.max\(1, '; then
  echo "FAIL: the lines above use the Caelestia bar's width without the text size"; fail=1
else echo "ok: the Caelestia bar has one width everywhere"; fi

[[ $fail -eq 0 ]] && echo "SMOKE OK" || exit 1
