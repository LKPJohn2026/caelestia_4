#!/usr/bin/env bash
# Tests the ColourSampler singleton (import Caelestia4.Native) in a throwaway offscreen `qs -p` shell, against
# expected.json: what magick | scripts/images/text-color-venv.sh gave for the same synthetic fixtures and rects
# (generate.py regenerates both; CI has no cv2, so only the native side runs here). Cases: every fixture with all
# its rects in one call, 20 simultaneous calls on one file (decoded once), a file rewritten in place at the same
# path, a missing file, no rects and malformed rects. Then toneGrid(), the wallpaper's brightness map, against values
# worked out by generate.py (turned by EXIF, see-through, 16-bit, larger than it is read at), and its user, the real
# services/WallpaperTone.qml.
# NATIVE_PREFIX=<prefix> reuses an installed module; otherwise it builds into a temp prefix (never ~/.local).
# Prints PASS/FAIL per case and "SMOKE OK" when everything passed; exits non-zero otherwise.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/../../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/native-colour.XXXXXX")"
QS_PID=""
cleanup() {
  [[ -n "$QS_PID" ]] && kill "$QS_PID" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$WORK"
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

# An isolated HOME and XDG dirs: the shell never sees the desktop's config, state or runtime dir
home="$WORK/home"
mkdir -p "$home"/{.config,.local/state,.cache,.local/share} "$WORK/run" "$WORK/shell" "$WORK/tmp"
chmod 700 "$WORK/run"
cp "$HERE/shell.qml" "$WORK/shell/shell.qml"
mkdir "$WORK/shell/services"
cp "$REPO_ROOT/dots/.config/quickshell/ii/services/"{WallpaperTone.qml,wallpaperTone.js} "$WORK/shell/services/"

# The rewrite case needs two files of different sizes, so mtime granularity cannot hide the change
f1="$HERE/fixtures/f1-gradient.png"
f2="$HERE/fixtures/f2-solid.png"
[[ $(stat -c %s "$f1") != $(stat -c %s "$f2") ]] || { echo "FAIL: f1 and f2 have the same size"; exit 1; }
cp "$f1" "$WORK/tmp/conc.png"
cp "$f1" "$WORK/tmp/rw.png"
cp "$f1" "$WORK/tmp/tone.png"

log="$WORK/shell.log"
( cd "$WORK/shell" && exec env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
    HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" \
    XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$WORK/run" QT_QPA_PLATFORM=offscreen \
    QS_DISABLE_CRASH_HANDLER=1 NATIVE_COLOUR_DIR="$HERE" NATIVE_COLOUR_TMP="$WORK/tmp" \
    QML_IMPORT_PATH="$PREFIX/lib/qt6/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}" \
    qs -p "$WORK/shell/shell.qml" --no-color --log-rules "caelestia4.native.coloursampler.debug=true" ) >"$log" 2>&1 &
QS_PID=$!
for ((i = 0; i < 250; i++)); do
  grep -q "RESULT " "$log" && break
  kill -0 "$QS_PID" 2>/dev/null || break
  sleep 0.1
done
kill "$QS_PID" 2>/dev/null || true
wait "$QS_PID" 2>/dev/null || true
QS_PID=""

# The per-call lines of the 20 concurrent calls are noise when they pass
grep -oE '(PASS|FAIL|RESULT) .*' "$log" | grep -vE '^PASS (concurrent [0-9]+|tones .* async$)' || true

status=0
if ! grep -q "RESULT PASS" "$log"; then
  status=1
  grep -q "RESULT " "$log" || { echo "FAIL: shell never finished; log:"; tail -n 30 "$log"; }
fi

# In-flight dedupe: 20 calls on a file nobody had decoded give exactly one decode
decodes=$(grep -c "decoded \"$WORK/tmp/conc.png\"" "$log" || true)
if [[ $decodes == 1 ]]; then
  echo "PASS concurrent x20 decoded once"
else
  echo "FAIL concurrent x20 decoded $decodes times (want 1)"; status=1
fi
# The rewritten file is decoded again (two different {mtime, size} keys)
decodes=$(grep -c "decoded \"$WORK/tmp/rw.png\"" "$log" || true)
if [[ $decodes == 2 ]]; then
  echo "PASS rewrite decoded twice"
else
  echo "FAIL rewrite decoded $decodes times (want 2)"; status=1
fi
# A picture's map is made once for a file that stays the same, again for one rewritten in place
decodes=$(grep -c "decoded for its tones \"$WORK/tmp/tone.png\"" "$log" || true)
if [[ $decodes == 2 ]]; then
  echo "PASS tones read once, and again after the rewrite"
else
  echo "FAIL tones read $decodes times (want 2)"; status=1
fi

if [[ $status == 0 ]]; then echo "SMOKE OK"; else echo "SOME FAILED"; fi
exit "$status"
