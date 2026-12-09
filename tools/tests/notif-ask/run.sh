#!/usr/bin/env bash
# caelestia4: the "Ask the agent about this" button on notifications (part I), built for real in Quickshell without a
# desktop: the popup (modules/caelestia/notifications/Notification.qml) and the sidebar's action list
# (modules/caelestia/sidebar/NotifActionList.qml), with askAgent.js, services/ai/handoff.js and safety.js,
# services/AssistantHandoff.qml, end-4's Config and the Caelestia plugin. CrashWatch is a stub (stubs/services) with
# the real one's owns(id), and NotifData a stub with its fields (stubs/modules; the real one needs a compositor).
# shell.qml has the steps; it takes each hand-off from AssistantHandoff as the sidebar would.
# Then static checks: the button calls only AssistantHandoff.stage (never Ai, AcpClient or a process), and passes the
# raw body (modelData.body / notif.body through askAgent.js), never the rendered Markdown; the real CrashWatch still
# has the owns(id) the stub stands in for.
#
# Isolation: a temporary copy of the shell (the stubs over it) under /var/tmp, the offscreen Qt platform (no
# compositor, no window), env -i, a made-up HOME and runtime directory, a private D-Bus session. Until part K adds
# ai.handoff to Config.qml, the copy's Config.qml gets that block (with a NOTE line); the shell's own file is never
# changed.
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job: it needs this fork's Quickshell and the Caelestia plugin
# (QML_IMPORT_PATH, else ~/.local/lib/qt6/qml). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/notif-ask/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs python3 dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "notif-ask: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "notif-ask: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-notif-ask.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# Only the services the button uses: the rest of qs.services needs a compositor (PanelWindow) to load at all
find "$shell/services" -maxdepth 1 -name '*.qml' ! -name Translation.qml ! -name SystemInfo.qml \
  ! -name AssistantHandoff.qml -delete
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

fail=0
# Part K's ai.handoff block, into the copy only, while Config.qml has none
if ! grep -q 'property JsonObject handoff: JsonObject' "$shell/modules/common/Config.qml"; then
  echo "NOTE Config.qml has no ai.handoff yet (part K): the test's copy gets the block from the spec"
  python3 -I - "$shell/modules/common/Config.qml" <<'PY' || exit 2
import sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
anchor = "\n            property JsonObject ai: JsonObject {\n"
if src.count(anchor) != 1:
    sys.exit("notif-ask: Config.qml's ai block is not where this test looks for it")
block = anchor + """                property JsonObject handoff: JsonObject {
                    property bool notifications: true
                    property list<string> blockApps: ["KeePassXC", "Bitwarden", "1Password", "Proton Pass",
                        "KDE Connect"]
                    property int maxChars: 6000
                }
"""
open(path, "w", encoding="utf-8").write(src.replace(anchor, block))
PY
fi

out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
  dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
[[ -n ${NOTIF_ASK_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
if ! grep -q 'ASK DONE fails=0' <<<"$out"; then
  fail=1
  grep -q 'ASK DONE' <<<"$out" || echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' |
    sed "s#$T#T#g" | tail -15
fi
# A binding of the button that fails shows as a warning of its file
if grep -E 'WARN.*(Notification|NotifActionList)\.qml|askAgent\.js' <<<"$out" | sed "s#$T#T#g"; then
  echo "FAIL: the notification files have warnings"; fail=1
else echo "ok: no warning from Notification.qml, NotifActionList.qml or askAgent.js"; fi

# Static: what the button may call. Only AssistantHandoff.stage pre-fills; no send, no process, no clipboard write
for f in "$II/modules/caelestia/notifications/Notification.qml" "$II/modules/caelestia/sidebar/NotifActionList.qml"; do
  body=$(sed -n '/function askAgent(): void {/,/^    }$/p' "$f")
  if [[ -z $body ]]; then echo "FAIL: no askAgent() in $f"; fail=1; continue; fi
  if grep -qE 'sendUserMessage|AcpClient|Ai\.|Process|execDetached|clipboardText|addTaint' <<<"$body"; then
    echo "FAIL: askAgent() in $(basename "$f") does more than stage the pre-fill"; fail=1
  elif ! grep -q 'E4.AssistantHandoff.stage(r.reason, r.text, r.warnKey)' <<<"$body"; then
    echo "FAIL: askAgent() in $(basename "$f") does not stage with AssistantHandoff.stage"; fail=1
  else echo "ok: askAgent() in $(basename "$f") only stages the pre-fill"; fi
done
prefill=$(sed -n '/^function prefill/,/^}/p' "$II/modules/caelestia/notifications/askAgent.js")
if grep -qE '"body": notif\.body,' <<<"$prefill" &&
  ! grep -qE 'notificationMarkdown|bodyPreview|\.text\b' <<<"$prefill"; then
  echo "ok: the pre-fill takes the raw body, never the rendered text"
else echo "FAIL: askAgent.js prefill does not take notif.body as it is"; fail=1; fi

# The sidebar fills its input as shell.qml does: through AssistantHandoff.merge (the same text once)
if sed -n '/^    function takeHandoff() {/,/^    }$/p' "$II/modules/caelestia/assistant/AiChat.qml" |
  grep 'AssistantHandoff.merge(messageInputField.text, staged.text)' >/dev/null; then
  echo "ok: AiChat fills the input with AssistantHandoff.merge"
else echo "FAIL: AiChat.takeHandoff does not use AssistantHandoff.merge"; fail=1; fi

if grep -qE '^    function owns\(id\): bool \{$' "$II/services/CrashWatch.qml"; then
  echo "ok: CrashWatch.qml has owns(id), as the stub"
else echo "FAIL: CrashWatch.qml has no owns(id): the button cannot hide on its notifications"; fail=1; fi

if [[ $fail -eq 0 ]]; then echo "notif-ask tests: OK"; echo "SMOKE OK"; else echo "notif-ask tests: FAILED"; fi
exit $fail
