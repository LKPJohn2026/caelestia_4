#!/usr/bin/env bash
# caelestia4: the Phase 3 shortcuts of modules/caelestia/KeybindBridge.qml run for real in Quickshell without a
# desktop: Super+Ctrl+A (the agent backend, kept, the drawer open, the input focused), Super+Ctrl+Shift+A (the
# terminal hand-off; a refusal opens the sidebar), Super+Ctrl+D (off: nothing runs and a line says so; toggle; hold
# to talk), Super+Ctrl+E (the selected text asked for with the focused window's class; a toast when nothing came),
# Super+Shift+Esc (panic(false): its exec twin runs the script) and a staged hand-off opening the sidebar
# (shell.qml). Then the `assistant` IPC target through `qs ipc` on this test instance only: `show` lists exactly
# agent and panic (C18), `call assistant panic` is panic(true), dictate and terminal do not exist. With policies.ai 0
# (no AI) the agent keys, `call assistant agent` and a staged hand-off do nothing (the panic key still works).
# Super+J and its aliases reach the bar that is up (stub End4PcState).
# Isolation: a temporary shell root with a copy of KeybindBridge.qml and stub services (stubs/: no agent, no Voxtype,
# no Hyprland), offscreen, env -i, a made-up HOME and runtime directory (so `qs ipc` can only reach this instance), a
# private D-Bus. Run by tools/ci-qml.sh (QMLRUN). Prints "SMOKE OK" when all passed.
# Usage: tools/tests/agent-binds-loop/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "agent-binds-loop: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-agent-binds-loop.XXXXXX) || exit 2
qspid=
trap '[[ -n $qspid ]] && kill "$qspid" 2>/dev/null; rm -rf -- "$T"' EXIT
shell="$T/shell" home="$T/home"
mkdir -p "$shell/modules/caelestia" "$T/run" "$home"/{.config,.local/state,.cache,.local/share}
chmod 700 "$T/run"
mkdir -p "$T/bin" || exit 2
for name in systemctl systemd-run notify-send ydotool voxtype; do
  printf '#!/bin/sh\nexit 1\n' > "$T/bin/$name" && chmod 700 "$T/bin/$name" || exit 2
done
cp -R "$here/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"
cp "$II/modules/caelestia/KeybindBridge.qml" "$shell/modules/caelestia/"

envs=(env -i PATH="$T/bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config"
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share"
  XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1
  QML_IMPORT_PATH="$here/stubs-imports")
# One D-Bus session for the shell and the qs ipc calls (IPC itself goes through the runtime directory)
cat > "$T/session.sh" <<'SH'
#!/bin/sh
qs -p "$1" --no-color > "$2" 2>&1 &
echo $! > "$3"
wait
SH
chmod +x "$T/session.sh"
"${envs[@]}" dbus-run-session -- timeout 120 "$T/session.sh" "$shell" "$T/out.log" "$T/qs.pid" &
qspid=$!
fail=0
ready=
for _ in $(seq 1 300); do
  grep -q 'READY-IPC' "$T/out.log" 2>/dev/null && { ready=1; break; }
  grep -q 'LOOP DONE' "$T/out.log" 2>/dev/null && break
  kill -0 "$qspid" 2>/dev/null || break
  sleep 0.1
done
ipc() { "${envs[@]}" timeout 20 qs ipc -p "$shell" --no-color "$@" 2>&1; }
if [[ -n $ready ]]; then
  show=$(ipc show)
  # The assistant target's functions: exactly agent() and panic()
  fns=$(awk '/^target /{t=$2} t=="assistant" && /^  function /{print $2}' <<<"$show" |
    sed 's/(.*//' | sort | tr '\n' ' ')
  if [[ $fns == "agent panic reviews " ]]; then echo "ok: qs ipc show: target assistant has exactly agent, panic and reviews"
  else echo "FAIL: qs ipc show: the assistant target has: ${fns:-nothing}"; printf '%s\n' "$show" | head -20; fail=1; fi
  for f in panic agent; do
    r=$(ipc call assistant "$f") && ! grep -qi 'not found' <<<"$r" ||
      { echo "FAIL: qs ipc call assistant $f: $r"; fail=1; }
  done
  for f in dictate terminal selection; do
    r=$(ipc call assistant "$f"); rc=$?
    [[ -n ${AGENT_BINDS_LOOP_DEBUG:-} ]] && echo "call $f: exit $rc: $r"
    if [[ $rc -ne 0 ]] || grep -qi 'function not found' <<<"$r"; then
      echo "ok: qs ipc call assistant $f does not exist"
    else echo "FAIL: qs ipc call assistant $f worked"; fail=1; fi
  done
  # `assistant reviews`: nothing with Review off; with it on, the page is set and the drawer opens, the backend and
  # the agent untouched (checked by test reviewsOff / reviewsOn)
  ipc call test reviewsStart >/dev/null
  ipc call assistant reviews >/dev/null
  ipc call test reviewsOff >/dev/null
  ipc call assistant reviews >/dev/null
  ipc call test reviewsOn >/dev/null
  # policies.ai 0: `assistant agent` and `assistant reviews` do nothing, `assistant panic` still runs (checked by
  # test finish)
  ipc call test aiOff >/dev/null
  for f in agent reviews panic; do ipc call assistant "$f" >/dev/null; done
  ipc call test finish >/dev/null
fi
wait "$qspid"; status=$?
qspid=
out=$(cat "$T/out.log" 2>/dev/null)
[[ -n ${AGENT_BINDS_LOOP_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
grep -E "PASS |FAIL " <<<"$out" | sed -e 's/^.*qml: //' -e "s#$T#T#g" -e 's/^PASS /ok: /'
grep -q 'LOOP DONE fails=0' <<<"$out" || fail=1
if ! grep -q 'LOOP DONE' <<<"$out"; then
  echo "FAIL: the run did not finish (exit $status${ready:+, after the IPC calls})"
  grep -E 'ERROR|WARN|caused by|is not a type|rror:' <<<"$out" | sed "s#$T#T#g" | tail -15
fi
# A binding of the bridge that fails shows as a warning of its file
if grep -E 'WARN.*KeybindBridge\.qml' <<<"$out" | sed "s#$T#T#g"; then
  echo "FAIL: KeybindBridge.qml has warnings"; fail=1
fi

if [[ $fail -eq 0 ]]; then echo "agent-binds-loop tests: OK"; echo "SMOKE OK"
else echo "agent-binds-loop tests: FAILED"; fi
exit $fail
