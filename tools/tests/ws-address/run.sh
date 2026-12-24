#!/usr/bin/env bash
# caelestia4: the bar's workspaces by address (upstream 40bb89f2), built for real in Quickshell without a desktop,
# against fake_hypr.py: a stand-in Hyprland 0.57 with numbered workspaces and two special ones that have no id, as
# 0.57 gives them. shell.qml checks the Hypr adapter's helpers, one row per special with only its own windows
# (upstream #2261), a click on a special row showing that special (#2235) and the numbered rows; this checks the
# dispatches the fake got, in order: each click's target, Lua only, the names escaped.
#
# Isolation: a temporary copy of the shell under /var/tmp, the offscreen Qt platform with one made-up screen (no
# compositor; the window is offscreen), env -i, a made-up HOME and runtime directory (the fake's sockets are there,
# never the host's Hyprland), a private D-Bus session.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell, the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml), M3Shapes and python3. Prints "SMOKE OK" when all passed.
# Usage: tools/tests/ws-address/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout python3; do
  command -v "$tool" >/dev/null || { echo "ws-address: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "ws-address: no Caelestia plugin in $plugin"; exit 2; }
# Kept short: a unix socket path is limited to about 107 bytes
T=$(mktemp -d /var/tmp/c4-wsa.XXXXXX) || exit 2
fake=""
trap '[[ -n $fake ]] && kill "$fake" 2>/dev/null; wait 2>/dev/null; rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home" log="$T/requests"
mkdir -p "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# Only the services the bar's workspaces reach: the rest of qs.services needs a compositor (PanelWindow) to load at all
find "$shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml \
  ! -name AssistantHandoff.qml -delete
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cat >"$T/screens.json" <<'JSON'
{"synchronousWindowSystemEvents": false, "windowFrameMargins": false,
 "screens": [{"name": "FAKE-1", "x": 0, "y": 0, "width": 1600, "height": 900, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}]}
JSON

: >"$log"
python3 -I "$here/fake_hypr.py" "$T/run" wsa "$log" & fake=$!
for _ in $(seq 200); do [[ -e $T/run/hypr/wsa/.ready ]] && break; sleep 0.1; done
[[ -e $T/run/hypr/wsa/.ready ]] || { echo "ws-address: the fake Hyprland did not start"; exit 2; }

fail=0
out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" HYPRLAND_INSTANCE_SIGNATURE=wsa QT_QPA_PLATFORM="offscreen:configfile=$T/screens.json" \
  QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${WS_ADDRESS_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'WSADDR DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'WSADDR DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | sed "s#$T#T#g" | tail -15
fi
if grep -E 'WARN.*(workspaces/|adapters/Hypr\.qml)' <<<"$out" | sed "s#$T#T#g" | sed -n 1,20p | grep .; then
  echo "FAIL: the bar's workspaces or the Hypr adapter warn"; fail=1
else echo "ok: no warning from the bar's workspaces or the Hypr adapter"; fi

# The dispatches, in order, between the marks shell.qml sends
python3 -I - "$log" <<'PY' || fail=1
import json, sys
reqs = [json.loads(line) for line in open(sys.argv[1], encoding="utf-8")]
disp = [r[len("dispatch "):] for r in reqs if r.startswith("dispatch ")]
fail = 0

def check(cond, msg):
    global fail
    print(f"ok: {msg}" if cond else f"FAIL: {msg}")
    fail |= not cond

def after(mark):
    m = f'hl.dsp.no_op("{mark}")'
    if m not in disp:
        return []
    rest = disp[disp.index(m) + 1:]
    return [d for d in rest[:next((i for i, d in enumerate(rest) if d.startswith("hl.dsp.no_op(")), len(rest))]]

check(after("escape") == ['hl.dsp.workspace.toggle_special("x\\034y")'],
      f"toggleSpecial trims special: and escapes the quote ({after('escape')})")
check(after("click magic") == ['hl.dsp.workspace.toggle_special("magic")'],
      f"a click on the magic row toggles magic ({after('click magic')})")
check(after("click magic again") == ['hl.dsp.workspace.toggle_special("magic")'],
      f"a click on the shown magic row hides it ({after('click magic again')})")
check(after("click 4") == ['hl.dsp.focus({ workspace = "4" })'],
      f"a click on row 4 focuses workspace 4 ({after('click 4')})")
check(after("click active") == ['hl.dsp.workspace.toggle_special("special")'],
      f"a click on the active row toggles the scratchpad special ({after('click active')})")
check(any(r.startswith("[[BATCH]]eval hl.bind(") and "code:66" in r for r in reqs),
      "the Caps Lock and Num Lock binds go as Lua, code:66 included")
check(not any(r.startswith(("dispatch workspace ", "dispatch togglespecialworkspace", "keyword ")) or "keyword bindlni" in r for r in reqs),
      "no hyprlang dispatch or keyword")
sys.exit(fail)
PY

if [[ $fail -eq 0 ]]; then echo "ws-address tests: OK"; echo "SMOKE OK"; else echo "ws-address tests: FAILED"; fi
exit $fail
