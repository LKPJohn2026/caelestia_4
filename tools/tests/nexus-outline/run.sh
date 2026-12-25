#!/usr/bin/env bash
# caelestia4: a Nexus page's outline ("On this page"), in Quickshell without a desktop. shell.qml checks the rules of
# common/outline.js on made-up headings, then builds the real PageBase, headings, AdvancedSection, sidebar list and the
# narrow layouts' button and works them: the headings in order, a closed section's left out until it opens, a hidden or
# renamed one, the one being read as the page scrolls, jumps by mouse, keyboard and menu, a short page without an
# outline, a sub-page on top, and a page that goes away.
#
# Isolation: a temporary copy of the shell, the offscreen Qt platform, env -i, a made-up HOME and runtime directory, no
# D-Bus. Animations are off in it (their duration's scale is 0), so nothing waits for one. Run by tools/ci-qml.sh
# (QMLRUN); it needs this fork's Quickshell and the Caelestia plugin. Prints "SMOKE OK" when all passed.
# Usage: tools/tests/nexus-outline/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs timeout; do
  command -v "$tool" >/dev/null || { echo "nexus-outline: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "nexus-outline: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-nexus-outline.XXXXXX") || exit 2
trap 'rm -rf -- "$T"' EXIT
shell=$T/shell
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
cp "$here/shell.qml" "$shell/shell.qml"
# A PanelWindow needs a compositor even to load: end4pc-load's stand-in, in the copy only (none of them is made here)
for f in services/Idle.qml modules/caelestia/adapters/NotifData.qml modules/caelestia/components/containers/StyledWindow.qml; do
  sed -i -E 's/^([[:space:]]*)PanelWindow \{/\1TestPanelWindow {/' "$shell/$f"
  cp "$here/../end4pc-load/stubs/modules/end4pc/widgets/TestPanelWindow.qml" "$shell/$(dirname "$f")/"
done
home=$T/home
mkdir -p "$home"/{.config/caelestia,.local/state,.cache,.local/share} "$T/run"; chmod 700 "$T/run"
echo '{"appearance": {"anim": {"durations": {"scale": 0}}}}' >"$home/.config/caelestia/shell.json"

env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" \
  QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 QML_IMPORT_PATH="$plugin" \
  timeout 90 qs -p "$shell" --no-color >"$T/log" 2>&1
status=$?
grep -oE '(ok|FAIL): .*' "$T/log"
fail=0
grep -q 'OUTLINE DONE fails=0' "$T/log" || { echo "FAIL: not all passed (qs exit $status)"; fail=1; }
if grep -E '(WARN|ERROR).*nexus/' "$T/log" | sed "s#$T#T#g" | sort -u | grep .; then
  echo "FAIL: Nexus warns"; fail=1
else echo "ok: no warning from Nexus"; fi
if [[ $fail -ne 0 ]]; then
  grep -E 'ERROR|caused by|is not a type|rror:' "$T/log" | sed "s#$T#T#g" | sort -u | tail -15
  exit 1
fi
echo "SMOKE OK"
