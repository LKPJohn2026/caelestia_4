#!/usr/bin/env bash
# caelestia4: the AI chat's tool loop, run for real in Quickshell without a desktop. The node tests (ai-safety,
# ai-tools, ai-turn) run the decisions; this runs services/Ai.qml itself, with its Process, FileView and Timer objects:
# a request to a stand-in server on 127.0.0.1 (server.py), a tool call read from the stream, the approval, the command,
# the result sent back, the reply; Stop and the time limit; the step cap; the rules file; a note; a saved chat loaded
# again; a local model's small context; the sandbox; output with no line break; what taints a chat.
#
# Isolation: a temporary shell root holding a copy of Ai.qml and services/ai with stub singletons (stubs/), the
# offscreen Qt platform (no compositor, no window), env -i, a made-up HOME and runtime directory, a private D-Bus
# session. The only change to Ai.qml is its `import Quickshell.Wayland` line (ToplevelManager is a stub). The
# temporary folder is under /var/tmp, not /tmp: /tmp is empty inside the sandbox, so a home there can't be bound.
# A second run builds the approval box (box.qml) with stub colours and controls (stubs-box/) and reads back what it
# shows; it needs the Caelestia plugin (~/.local/lib/qt6/qml, tools/build-caelestia-plugin.sh) and is skipped, with a
# note, without it.
# Not run by ci-lint.sh (MANUAL): it needs this fork's Quickshell. The sandbox part is skipped, with a note, where
# bubblewrap can't make one.
# Usage: tools/tests/ai-loop/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs python3 curl dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "ai-loop: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-ai-loop.XXXXXX) || exit 2
trap 'kill "${server:-}" "${sockets:-}" 2>/dev/null; rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
# No ~/.config/illogical-impulse/ai: Ai.qml makes it, and the rules file written after the start is read (shell.qml)
mkdir -p "$shell/services" "$shell/modules/common/functions" "$T/run" \
  "$home"/{.local/state/quickshell/user/ai/chats,.cache,.local/share,.ssh,.codex,Documents,dotfiles/aws,.config/gh,.config/hypr}
chmod 700 "$T/run"
cp -R "$here/stubs/." "$shell/"
mkdir -p "$shell/scripts/caelestia4"
cp "$II/scripts/caelestia4/"{agent-panic.py,team-workers.py,team-room.py} "$shell/scripts/caelestia4/"
cp "$here/shell.qml" "$shell/shell.qml"
grep -v '^import Quickshell\.Wayland$' "$II/services/Ai.qml" > "$shell/services/Ai.qml"
cp -R "$II/services/ai" "$shell/services/ai"
# The Review preview: its state (AssistantReview.qml) and the brief it builds (services/team/plan.js)
cp -R "$II/services/team" "$shell/services/team"
# Single and Review run together. Only the Review transport gets the inert
# fixture. The independent panic helper keeps its real supervisor.
cp tools/tests/team-loop/helper.py "$shell/scripts/caelestia4/review-fixture.py"
sed -i 's/team-workers.py/review-fixture.py/' "$shell/services/team/ReviewTransport.qml"
# The route gate is closed in the shipped controller; the scenario that runs a review beside Single opens it in a
# copy of its own. The review box below is built with both single routes disabled
cp "$shell/services/team/TeamController.qml" "$T/TeamController.shipped.qml"
grep -q 'readonly property bool httpQualified: false' "$shell/services/team/TeamController.qml" || { echo "ai-loop: the route gate is not where it was"; exit 2; }
sed -i 's/localQualified: true/localQualified: false/;s/readonly property bool httpQualified: false/readonly property bool httpQualified: true/' "$shell/services/team/TeamController.qml"
cp "$II/services/AssistantReview.qml" "$shell/services/"
cp "$II/modules/common/functions/"{StringUtils,FileUtils,ObjectUtils}.qml "$shell/modules/common/functions/"
# curl, for the Ollama addresses only: /api/ps is answered from a file, and a chat request to localhost:11434 goes to
# the stand-in server, so a real Ollama on this machine is never asked. Everything else is the real curl
real_curl=$(command -v curl)
mkdir -p "$T/bin"
for name in systemctl systemd-run notify-send ydotool voxtype; do
  printf '#!/bin/sh\nexit 1\n' > "$T/bin/$name" && chmod 700 "$T/bin/$name" || exit 2
done
cat > "$T/bin/curl" <<CURL
#!/usr/bin/env bash
args=()
for a in "\$@"; do
  [[ \$a == http://localhost:11434/api/ps ]] && { cat "$T/ps.json"; exit 0; }
  args+=("\${a/#http:\/\/localhost:11434\//http://127.0.0.1:\$STUB_PORT/}")
done
exec "$real_curl" "\${args[@]}"
CURL
chmod +x "$T/bin/curl"
echo '{"models": [{"name": "stubby:2b", "model": "stubby:2b", "context_length": 4096}]}' > "$T/ps.json"
echo "not a key" > "$home/.ssh/id_test"
# For the sandbox: a visible folder, ~/.config with a private child and a plain one, a private place that is a
# symlink into a visible folder (as dotfile managers make them), and a live socket in a dot folder and in a visible one
echo "plain text" > "$home/Documents/readme"
echo "token" > "$home/.config/gh/hosts.yml"
echo "monitor=,preferred,auto,1" > "$home/.config/hypr/hyprland.conf"
echo "key" > "$home/dotfiles/aws/credentials"
# Children of ~/.config that hold keys and logins (each emptied inside), and a file an earlier run left in the scratch
# folder (a new, empty folder each run)
mkdir -p "$home/.config/sops/age" "$home/.config/kdeconnect" "$home/.config/containers" "$home/.config/syncthing" \
  "$home/.config/obs-studio/basic/profiles/P" "$home/.local/state/quickshell/user/ai/sandbox"
echo "AGE-SECRET-KEY-DECOY" > "$home/.config/sops/age/keys.txt"
echo "KDEC-PRIVKEY-DECOY" > "$home/.config/kdeconnect/privateKey.pem"
echo '{"auths": {"x": {"auth": "DECOY"}}}' > "$home/.config/containers/auth.json"
echo '{"settings": {"key": "STREAMKEY-DECOY"}}' > "$home/.config/obs-studio/basic/profiles/P/service.json"
echo "SYNCTHING-KEY-DECOY" > "$home/.config/syncthing/key.pem"
echo "old" > "$home/.local/state/quickshell/user/ai/sandbox/left-by-an-earlier-run"
ln -s dotfiles/aws "$home/.aws"
python3 -I "$here/sockets.py" "$T/sockets.log" "$home/.codex/ipc.sock" "$home/Documents/app.sock" &
sockets=$!

# The commands' sleeps are found by how long they sleep: these digits after it make them this run's alone
sleep_tag=$((RANDOM % 90000 + 10000))
python3 -I "$here/server.py" "$T/port" "$T/requests.jsonl" "$sleep_tag" &
server=$!
for _ in $(seq 1 200); do [[ -s $T/port ]] && break; sleep 0.1; done
[[ -s $T/port ]] || { echo "ai-loop: the stand-in server did not start"; exit 2; }

# The proxy is one nothing listens on: a request to a model on this machine that went through it would fail
out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
  XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" http_proxy=http://127.0.0.1:1 \
  STUB_PORT="$(cat "$T/port")" STUB_LOG="$T/requests.jsonl" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 \
  AI_LOOP_SLEEP_TAG="$sleep_tag" AI_LOOP_DECOY=decoy-not-a-secret dbus-run-session -- timeout 120 qs -p "$shell" --no-color 2>&1)
status=$?
[[ -n ${AI_LOOP_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL |NOTE " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'

fail=0
grep -q 'LOOP DONE fails=0' <<<"$out" || fail=1
if ! grep -q 'LOOP DONE' <<<"$out"; then
  echo "FAIL: the run did not finish (qs exit $status)"
  grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15
fi
# Stop and the time limit ended everything the commands had started, also children in a session of their own (S18)
if pgrep -x -a sleep | grep -E " (3[12]\.[79]|33\.[1234])$sleep_tag\$"; then echo "FAIL: a stopped command left a process behind"; fail=1; pkill -x -f "sleep (3[12]\.[79]|33\.[1234])$sleep_tag"; else echo "ok: no process left behind by a stopped command"; fi
notes="$home/.local/state/quickshell/user/ai/memory/notes.md"
if [[ $(stat -c %a "$notes" 2>/dev/null) == 600 ]]; then echo "ok: the notes file is the user's alone (0600)"; else echo "FAIL: the notes file's mode is $(stat -c %a "$notes" 2>/dev/null)"; fail=1; fi
if grep -q 'client-gone S4 slow' "$T/requests.jsonl.events" 2>/dev/null; then echo "ok: Stop closed the connection to the server"; else echo "FAIL: the stopped request's connection stayed open"; fail=1; fi
if ! grep -q 'client-gone S4 panic' "$T/requests.jsonl.events"; then echo "FAIL: panic left the connection open"; fail=1; fi
# The sandbox: the socket in a dot folder was never reached. One in a visible folder is (connect() is not stopped by a
# read-only mount): shown, and said in docs/agents.md
if grep -q 'S7 sandbox' "$T/requests.jsonl"; then
  if grep -q '\.codex/ipc\.sock got' "$T/sockets.log"; then echo "FAIL: a socket under a dot folder was reached from the sandbox"; fail=1; else echo "ok: no socket under a dot folder was reached from the sandbox"; fi
  echo "NOTE the socket in a visible folder: $(grep -c 'Documents/app\.sock got' "$T/sockets.log") connection(s) from the sandbox"
fi

# The approval box, built with the installed Caelestia plugin
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
if [[ -e $plugin/Caelestia/qmldir ]]; then
  box="$T/box"
  cp -R "$shell" "$box"
  cp -R "$here/stubs-box/." "$box/"
  mkdir -p "$box/modules/caelestia/assistant/aiChat"
  cp "$II/modules/caelestia/assistant/aiChat/AiApprovalBox.qml" "$box/modules/caelestia/assistant/aiChat/"
  cp "$here/box.qml" "$box/shell.qml"
  out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" STUB_PORT=1 \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
    dbus-run-session -- timeout 60 qs -p "$box" --no-color 2>&1)
  [[ -n ${AI_LOOP_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
  grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: the approval box: /'
  grep -q 'BOX DONE fails=0' <<<"$out" || { echo "FAIL: the approval box"; fail=1; }
  # a binding of the box that fails shows as a warning of its file
  if grep -E 'WARN.*AiApprovalBox\.qml' <<<"$out" | sed "s#$T#T#g"; then echo "FAIL: the approval box has warnings"; fail=1; fi
  # The Review preview box, the same way: what it shows for each of the two reviews, and that Copy is its own click
  cp "$II/modules/caelestia/assistant/aiChat/AiReviewBox.qml" "$box/modules/caelestia/assistant/aiChat/"
  sed 's/localQualified: true/localQualified: false/' "$T/TeamController.shipped.qml" > "$box/services/team/TeamController.qml"
  cp "$here/review-box.qml" "$box/shell.qml"
  out=$(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$T/run" STUB_PORT=1 \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
    dbus-run-session -- timeout 60 qs -p "$box" --no-color 2>&1)
  [[ -n ${AI_LOOP_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
  grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e 's/^PASS /ok: the review box: /'
  grep -q 'REVIEW BOX DONE fails=0' <<<"$out" || { echo "FAIL: the review box"; fail=1; }
  if grep -E 'WARN.*(AiReviewBox|AssistantReview)\.qml' <<<"$out" | sed "s#$T#T#g"; then echo "FAIL: the review box has warnings"; fail=1; fi
else
  echo "NOTE the Caelestia plugin is not in $plugin: the approval and review boxes were not built"
fi

[[ $fail -eq 0 ]] && echo "ai-loop tests: OK" || echo "ai-loop tests: FAILED"
exit $fail
