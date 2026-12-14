#!/usr/bin/env bash
# caelestia4: the Assistant's two pages run for real, offscreen: the real SidebarLeftContent.qml and ReviewList.qml
# with the real TeamController.qml, attempts.js and AssistantReview.qml. The chat page is a stub that does to the
# shell what making the real AiChat does (starts the agent, takes a staged hand-off and a dictated text), so the
# run shows that opening the request list makes no chat page, and that going to the list and back keeps one.
# Needs the Caelestia plugin (Caelestia.Config): QML_IMPORT_PATH, or ~/.local/lib/qt6/qml. Offline; a temporary
# HOME; nothing of the user's session is touched.
# Usage: tools/tests/review-list/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "review-list: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "review-list: the Caelestia plugin is not in $plugin"; exit 2; }

T=$(mktemp -d /var/tmp/c4-review-list.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$shell" "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
mkdir -p "$T/bin" "$shell/scripts/caelestia4" || exit 2
for name in systemctl systemd-run notify-send ydotool voxtype; do
  ln -s /usr/bin/false "$T/bin/$name" || exit 2
done
cp tools/tests/team-loop/helper.py "$shell/scripts/caelestia4/team-workers.py" || exit 2
# Stub looks and controls shared with the approval and review boxes (ai-loop), then this test's own stubs
cp -R tools/tests/ai-loop/stubs-box/. "$shell/"
cp tools/tests/ai-loop/stubs/services/Translation.qml "$shell/services/" 2>/dev/null || { mkdir -p "$shell/services"; cp tools/tests/ai-loop/stubs/services/Translation.qml "$shell/services/"; }
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
# The real files under test
cp "$II/modules/caelestia/assistant/"{SidebarLeftContent.qml,ReviewList.qml} "$shell/modules/caelestia/assistant/"
cp -R "$II/services/team" "$shell/services/team"
cp "$II/services/AssistantReview.qml" "$shell/services/"

out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" \
  QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 60 qs -p "$shell" --no-color 2>&1)
[[ -n ${REVIEW_LIST_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
fail=0
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: /'
grep -q 'LIST DONE fails=0' <<<"$out" || { echo "FAIL: the run did not finish clean"; grep -E 'ERROR|WARN|not a type|caused by' <<<"$out" | sed "s#$T#T#g" | tail -15; fail=1; }
# a binding of the files under test that fails shows as a warning of its file
if grep -E 'WARN.*(SidebarLeftContent|ReviewList|TeamController|AssistantReview)\.qml' <<<"$out" | sed "s#$T#T#g"; then
  echo "FAIL: the files under test have warnings"; fail=1
fi
if [[ $fail -eq 0 ]]; then echo "SMOKE OK"; echo "review-list tests: OK"; else echo "review-list tests: FAILED"; fi
exit $fail
