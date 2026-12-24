#!/usr/bin/env bash
# Tests the HyprIpc singleton (import Caelestia4.Native) in a throwaway offscreen `qs -p` shell.
#  1. Against fake_hypr.py on a temp XDG_RUNTIME_DIR: chunked JSON, "no such option", batch split,
#     a peer that closes without data, a server that never replies (3 s timeout), coalescing.
#  2. If a host Hyprland is running: read-only j/layers and j/getoption, compared with hyprctl
#     (only equal/not and sizes are printed), and 100 socket requests timed against 100 hyprctl forks.
#     Set NATIVE_HYPR_SKIP_REAL=1 to skip this part.
# NATIVE_PREFIX=<prefix> reuses an installed module; otherwise it builds into a temp prefix (never ~/.local).
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/../../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/native-hypr.XXXXXX")"
SERVER_PID=""
QS_PID=""
RT=""
cleanup() {
  [[ -n "$QS_PID" ]] && kill "$QS_PID" 2>/dev/null || true
  [[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$WORK" "${RT:-}"
}
trap cleanup EXIT

command -v qs >/dev/null || { echo "SKIP: qs (quickshell) not installed"; exit 0; }

if [[ -n "${NATIVE_PREFIX:-}" ]]; then
  PREFIX="$NATIVE_PREFIX"
else
  PREFIX="$WORK/prefix"
  PREFIX="$PREFIX" "$REPO_ROOT/tools/build-caelestia4-native.sh" >"$WORK/build.log" 2>&1 \
    || { cat "$WORK/build.log" >&2; echo "FAIL: build"; exit 1; }
fi
[[ -f "$PREFIX/lib/qt6/qml/Caelestia4/Native/qmldir" ]] || { echo "FAIL: no Caelestia4.Native under $PREFIX"; exit 1; }

mkdir -p "$WORK/shell"
cp "$HERE/shell.qml" "$WORK/shell/shell.qml"

# Runs the shell with the given env until it prints RESULT (or 30 s pass); output goes to $1
run_shell() {
  local log="$1"; shift
  ( cd "$WORK/shell" && exec env "$@" QT_QPA_PLATFORM=offscreen \
      QML_IMPORT_PATH="$PREFIX/lib/qt6/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}" \
      qs -p "$WORK/shell/shell.qml" ) >"$log" 2>&1 &
  QS_PID=$!
  local i
  for ((i = 0; i < 300; i++)); do
    grep -q "RESULT " "$log" && break
    kill -0 "$QS_PID" 2>/dev/null || break
    sleep 0.1
  done
  kill "$QS_PID" 2>/dev/null || true
  wait "$QS_PID" 2>/dev/null || true
  QS_PID=""
}

# Lines the shell printed, without quickshell's log prefix
lines() { grep -oE '(PASS|FAIL|REAL|RESULT) .*' "$1" || true; }

status=0

# --- 1. fake server ---
# Kept short: a unix socket path is limited to about 107 bytes
RT="$(mktemp -d "${TMPDIR:-/tmp}/nh.XXXXXX")"
SIG="t"
python3 -I "$HERE/fake_hypr.py" "$RT" "$SIG" &
SERVER_PID=$!
for ((i = 0; i < 50; i++)); do [[ -e "$RT/hypr/$SIG/.ready" ]] && break; sleep 0.1; done
[[ -e "$RT/hypr/$SIG/.ready" ]] || { echo "FAIL: fake server did not start"; exit 1; }

run_shell "$WORK/fake.log" XDG_RUNTIME_DIR="$RT" HYPRLAND_INSTANCE_SIGNATURE="$SIG" NATIVE_HYPR_MODE=fake
kill "$SERVER_PID" 2>/dev/null || true
wait "$SERVER_PID" 2>/dev/null || true
SERVER_PID=""
echo "== fake Hyprland socket =="
lines "$WORK/fake.log"
if ! grep -q "RESULT PASS" "$WORK/fake.log"; then
  status=1
  grep -q "RESULT " "$WORK/fake.log" || { echo "FAIL: shell never finished; log:"; tail -n 30 "$WORK/fake.log"; }
fi

# --- 1b. stale socket: the fake server is gone but its socket file stays (connect is refused) ---
echo "== stale Hyprland socket =="
if [[ -S "$RT/hypr/$SIG/.socket.sock" ]]; then
  run_shell "$WORK/stale.log" XDG_RUNTIME_DIR="$RT" HYPRLAND_INSTANCE_SIGNATURE="$SIG" NATIVE_HYPR_MODE=stale
  lines "$WORK/stale.log"
  if ! grep -q "RESULT PASS" "$WORK/stale.log"; then
    status=1
    grep -q "RESULT " "$WORK/stale.log" || { echo "FAIL: shell never finished; log:"; tail -n 30 "$WORK/stale.log"; }
  fi
else
  echo "FAIL: fake socket file missing after the server stopped"; status=1
fi

# --- 2. host Hyprland, read-only ---
REAL_SOCK="${XDG_RUNTIME_DIR:-}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-}/.socket.sock"
if [[ "${NATIVE_HYPR_SKIP_REAL:-0}" == 1 || -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" || ! -S "$REAL_SOCK" ]] \
   || ! command -v hyprctl >/dev/null; then
  echo "== host Hyprland: skipped =="
else
  echo "== host Hyprland (read-only) =="
  hyprctl -j layers >"$WORK/layers.hyprctl"
  hyprctl -j getoption general:gaps_in >"$WORK/gaps.hyprctl"
  run_shell "$WORK/real.log" NATIVE_HYPR_MODE=real
  lines "$WORK/real.log" | grep -v '^REAL' || true
  grep -q "RESULT PASS" "$WORK/real.log" || status=1

  # hyprctl prints the reply plus a final newline: compare without it (md5 of the UTF-8 text, as Qt.md5 does)
  compare() {
    local name="$1" file="$2" line md5 len
    line=$(grep -oE "REAL $name ok=[a-z]+ len=[0-9]+ md5=[0-9a-f]+" "$WORK/real.log" || true)
    [[ -n "$line" ]] || { echo "FAIL real $name: no reply line"; status=1; return; }
    md5=${line##*md5=}
    len=$(sed -E 's/.* len=([0-9]+).*/\1/' <<<"$line")
    if [[ "$md5" == "$(python3 -I -c 'import hashlib,sys; d=sys.stdin.buffer.read(); print(hashlib.md5(d[:-1] if d.endswith(b"\n") else d).hexdigest())' <"$file")" ]]; then
      echo "PASS real $name equal to hyprctl (socket ${len} chars, hyprctl $(wc -c <"$file") bytes)"
    else
      echo "FAIL real $name differs from hyprctl (socket ${len} chars, hyprctl $(wc -c <"$file") bytes; may change between calls)"
      status=1
    fi
  }
  compare layers "$WORK/layers.hyprctl"
  compare gaps "$WORK/gaps.hyprctl"

  socket_ms=$(grep -oE 'REAL time100 ms=[0-9]+' "$WORK/real.log" | cut -d= -f2 || true)
  socket_chars=$(grep -oE 'REAL time100 .* chars=[0-9]+' "$WORK/real.log" | sed 's/.*chars=//' || true)
  start=$(date +%s%N)
  for ((i = 0; i < 100; i++)); do hyprctl -j layers >/dev/null; done
  fork_ms=$(( ($(date +%s%N) - start) / 1000000 ))
  echo "TIME 100x j/layers: HyprIpc ${socket_ms:-?} ms (${socket_chars:-?} chars read), hyprctl forks ${fork_ms} ms"
fi

[[ $status == 0 ]] && echo "ALL PASS" || echo "SOME FAILED"
exit "$status"
