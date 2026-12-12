#!/usr/bin/env bash
# Render test for the blob shader's SDF drop shadow (it replaced the drawers' layer + MultiEffect shadow). It renders
# shell.qml's scenes on a GPU-backed private display and checks them with check.py against expected_edge.csv (the
# MultiEffect { shadowEnabled; blurMax: 15 } edge profile, measured) and against the old layer + MultiEffect pipeline
# rendered in the same run. MANUAL: it needs a GPU-backed display, which the CI container does not have.
#   PLUGIN_PREFIX=<prefix>   reuse an installed plugin; otherwise the worktree's plugin is built into a temp prefix
#                            (never ~/.local)
#   BLOB_SHADOW_BASE=1       also render with main's plugin (BASE_PREFIX=<prefix>, or built from `git archive main`)
#                            and check that the disabled path matches it
#   BLOB_SHADOW_KEEP=<dir>   copy the rendered PNGs and the layout there
# Display: Xvfb (software GL) when installed, else a private `gamescope --backend headless`. The run is isolated
# (env -i, own HOME, XDG dirs and runtime dir; no WAYLAND_DISPLAY, DISPLAY, HYPRLAND_INSTANCE_SIGNATURE or SWAYSOCK),
# so the desktop session is never touched. Prints "ok: ..." per check and "SMOKE OK"; exits non-zero on a failure.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/../../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/blob-shadow.XXXXXX")"
XVFB_PID=""
cleanup() {
  [[ -n "$XVFB_PID" ]] && kill "$XVFB_PID" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

command -v qs >/dev/null || { echo "SKIP: qs (quickshell) not installed"; exit 0; }
command -v python3 >/dev/null || { echo "SKIP: python3 not installed"; exit 0; }
if command -v Xvfb >/dev/null; then backend=xvfb
elif command -v gamescope >/dev/null; then backend=gamescope
else echo "SKIP: no headless GPU display"; exit 0; fi

build_plugin() { # <source root> <prefix> <log>
  PREFIX="$2" "$1/tools/build-caelestia-plugin.sh" >"$3" 2>&1 || { tail -n 40 "$3" >&2; echo "FAIL: plugin build ($1)"; exit 1; }
}

if [[ -n "${PLUGIN_PREFIX:-}" ]]; then PREFIX="$PLUGIN_PREFIX"
else PREFIX="$WORK/prefix"; build_plugin "$REPO_ROOT" "$PREFIX" "$WORK/build.log"; fi
[[ -f "$PREFIX/lib/qt6/qml/Caelestia/Blobs/qmldir" ]] || { echo "FAIL: no Caelestia.Blobs under $PREFIX"; exit 1; }

BASE=""
if [[ "${BLOB_SHADOW_BASE:-0}" == 1 ]]; then
  if [[ -n "${BASE_PREFIX:-}" ]]; then BASE="$BASE_PREFIX"
  else
    mkdir -p "$WORK/base/src"
    git -C "$REPO_ROOT" archive main | tar -x -C "$WORK/base/src"
    BASE="$WORK/base/prefix"; build_plugin "$WORK/base/src" "$BASE" "$WORK/base/build.log"
  fi
  [[ -f "$BASE/lib/qt6/qml/Caelestia/Blobs/qmldir" ]] || { echo "FAIL: no Caelestia.Blobs under $BASE"; exit 1; }
fi

home="$WORK/home"
mkdir -p "$home"/{.config,.local/state,.cache,.local/share} "$WORK/run" "$WORK/shell" "$WORK/png"
chmod 700 "$WORK/run"
cp "$HERE/shell.qml" "$WORK/shell/shell.qml"

display=""
if [[ $backend == xvfb ]]; then
  for ((n = 90; n < 200; n++)); do [[ -e /tmp/.X11-unix/X$n || -e /tmp/.X$n-lock ]] || { display=":$n"; break; }; done
  [[ -n $display ]] || { echo "FAIL: no free X display number"; exit 1; }
  env -i PATH="$PATH" HOME="$home" XDG_RUNTIME_DIR="$WORK/run" \
    Xvfb "$display" -nolisten tcp -nolisten local >"$WORK/xvfb.log" 2>&1 &
  XVFB_PID=$!
  for ((i = 0; i < 50; i++)); do [[ -e /tmp/.X11-unix/X${display#:} ]] && break; sleep 0.1; done
fi

render() { # <plugin prefix> <out dir> <scenes>
  local prefix=$1 out=$2 scenes=$3 log="$2/shell.log"
  mkdir -p "$out"
  # no high-DPI scaling: the grabs are at the canvas size, one pixel per logical px
  local qsenv=(QT_QPA_PLATFORM=xcb QT_ENABLE_HIGHDPI_SCALING=0 QS_DISABLE_CRASH_HANDLER=1
    QML_IMPORT_PATH="$prefix/lib/qt6/qml" BLOB_SHADOW_OUT="$out" BLOB_SHADOW_SCENES="$scenes")
  local base=(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config"
    XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share"
    XDG_RUNTIME_DIR="$WORK/run")
  if [[ $backend == xvfb ]]; then
    timeout 90 "${base[@]}" DISPLAY="$display" LIBGL_ALWAYS_SOFTWARE=1 "${qsenv[@]}" \
      qs -p "$WORK/shell/shell.qml" --no-color >"$log" 2>&1 || true
  else
    # gamescope runs its own Xwayland; it may segfault while shutting down after qs quits (harmless once the PNGs exist)
    # (the subshell keeps bash's "Segmentation fault" job notice out of the output)
    ( timeout 90 "${base[@]}" gamescope --backend headless -- \
      env "${qsenv[@]}" qs -p "$WORK/shell/shell.qml" --no-color >"$log" 2>&1 || true ) 2>/dev/null
  fi
  local s
  for s in ${scenes//,/ }; do
    [[ -s "$out/$s.png" ]] || { echo "FAIL: scene $s was not rendered ($backend); log:"; tail -n 30 "$log"; exit 1; }
  done
  grep -q "NOSHADOWAPI\|BADSCENE" "$log" && { echo "FAIL: the plugin under $prefix has no shadow API"; exit 1; }
  grep -o 'LAYOUT .*' "$log" | head -n 1 | cut -c8- >"$out/layout.json"
}

render "$PREFIX" "$WORK/png" "A,B,B85,C,D,E,F"
args=(--png "$WORK/png" --expected "$HERE/expected_edge.csv")
if [[ -n $BASE ]]; then
  render "$BASE" "$WORK/png/base" "B,E"
  args+=(--base "$WORK/png/base")
fi

if [[ -n "${BLOB_SHADOW_KEEP:-}" ]]; then mkdir -p "$BLOB_SHADOW_KEEP" && cp -R "$WORK/png/." "$BLOB_SHADOW_KEEP/"; fi

echo "display: $backend"
if python3 -I "$HERE/check.py" "${args[@]}"; then echo "SMOKE OK"; else echo "SOME FAILED"; exit 1; fi
