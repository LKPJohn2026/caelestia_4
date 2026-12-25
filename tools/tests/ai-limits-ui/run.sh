#!/usr/bin/env bash
# caelestia4: the AI limits in the bar, in Quickshell without a desktop: the real adapter (adapters/AiLimits.qml), the
# bar's status icons and the popout, with a stand-in for scripts/caelestia4/ai-limits.py that notes each run and prints
# made-up answers (tools/tests/ai-limits tests the real one). shell.qml checks: with the setting off nothing runs and no
# icon shows; the icon, its number and its colour from 75 and 90 %; the popout's lines and what a screen reader gets;
# that opening it twice asks once and that fresh numbers aren't asked for again; a failure that keeps the last numbers;
# the limits a chat with Claude tells by itself; AI off, local models only, one of the two turned off, one not installed;
# that turning it off and on asks again after a failure, and Nexus' reason and Check now.
#
# Isolation: a temporary copy of the shell, the offscreen Qt platform, env -i, a made-up HOME and runtime directory, a
# private D-Bus. Run by tools/ci-qml.sh (QMLRUN); prints "SMOKE OK" when all passed.
# Usage: tools/tests/ai-limits-ui/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout python3; do
  command -v "$tool" >/dev/null || { echo "ai-limits-ui: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "ai-limits-ui: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-ai-limits-ui.XXXXXX") || exit 2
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
# The stand-in: the answer for this run of this program, the last one from then on
cat >"$shell/scripts/caelestia4/ai-limits.py" <<'PY'
import json, os, sys, time
folder, service = os.environ["T_ANSWERS"], sys.argv[1]
with open(folder + "/runs", "a") as f:
    f.write(service + "\n")
runs = open(folder + "/runs").read().split().count(service)
answers = json.load(open(folder + "/" + service))
answer = answers[min(runs, len(answers)) - 1]
now = int(time.time())
print(json.dumps({"service": service, "ok": answer[0] == "", "error": answer[0], "windows": [
    {"key": k, "minutes": m, "label": l, "percent": p, "resetsAt": None if r is None else now + r} for k, m, l, p, r in answer[1]]}))
PY
mkdir -p "$T"/{answers,run,home/.config,home/.local/state,home/.local/share,home/.cache}; chmod 700 "$T/run"
: >"$T/answers/runs"
cat >"$T/answers/claude" <<'EOJ'
[["", [["session", 300, "", 42, 9000], ["weekly_all", 10080, "", 7, 200000], ["weekly_scoped:2", 10080, "Fable", 3, null]]],
 ["", [["session", 300, "", 76, 9000], ["weekly_scoped:2", 10080, "Fable", 3, null]]],
 ["", [["session", 300, "", 95, 9000], ["weekly_scoped:2", 10080, "Fable", 3, null]]],
 ["notInstalled", []],
 ["timeout", []],
 ["", [["session", 300, "", 51, 9000]]],
 ["", [["session", 300, "", 52, 9000]]]]
EOJ
cat >"$T/answers/codex" <<'EOJ'
[["", [["codex:primary", 10080, "", 30, 200000], ["x:primary", 1440, "Mini", 1, null], ["y:primary", 7200, "", 1, null], ["z:primary", null, "", 0, null], ["gone", 60, "", 99, -5]]],
 ["timeout", []]]
EOJ
env -i PATH="$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" \
  XDG_CACHE_HOME="$T/home/.cache" XDG_DATA_HOME="$T/home/.local/share" XDG_RUNTIME_DIR="$T/run" T_ANSWERS="$T/answers" \
  QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 QML_IMPORT_PATH="$plugin" \
  dbus-run-session -- timeout 120 qs -p "$shell" --no-color >"$T/log" 2>&1
status=$?
grep -oE '(ok|FAIL): .*' "$T/log"
fail=0
grep -q 'LIMITS DONE fails=0' "$T/log" || { echo "FAIL: not all passed (qs exit $status)"; fail=1; }
if grep -E '(WARN|ERROR).*(AiLimits|StatusIcons)' "$T/log" | sed "s#$T#T#g" | sort -u | grep .; then
  echo "FAIL: a file under test warns"; fail=1
else echo "ok: no warning from the files under test"; fi
if [[ $fail -ne 0 ]]; then
  grep -E 'ERROR|caused by|is not a type|rror:' "$T/log" | sed "s#$T#T#g" | sort -u | tail -15
  exit 1
fi
echo "SMOKE OK"
