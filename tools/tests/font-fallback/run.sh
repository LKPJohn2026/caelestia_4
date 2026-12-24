#!/usr/bin/env bash
# caelestia4: which font file draws 直 in Japanese, Korean, Simplified and Traditional Chinese (FontFallback in our
# native module), for the shell's own fonts, fixed-width and serif ones; and that Latin, Vietnamese, emoji and icons keep
# their fonts and glyphs. main.cpp loads the built module in a small offscreen program and reads the fonts from Qt's text
# layout. Without Noto CJK (CI) only the language names are checked, and that nothing changes; it says SKIP and passes.
# The module: QML_IMPORT_PATH (tools/ci-qml.sh gives it), or NATIVE_PREFIX=<prefix>, or a build into a temporary prefix.
# FONTCONFIG_FILE, when set, is passed on: another set of fonts.
# Prints "SMOKE OK" when all passed.
# Usage: tools/tests/font-fallback/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for tool in g++ pkg-config timeout; do
  command -v "$tool" >/dev/null || { echo "font-fallback: $tool is not installed"; exit 2; }
done
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-font-fallback.XXXXXX") || exit 2
trap 'rm -rf -- "$T"' EXIT
if [[ -n ${NATIVE_PREFIX:-} ]]; then qml="$NATIVE_PREFIX/lib/qt6/qml"
elif [[ -n ${QML_IMPORT_PATH:-} ]]; then qml=$QML_IMPORT_PATH
else
  qml="$T/prefix/lib/qt6/qml"
  PREFIX="$T/prefix" "$here/../../build-caelestia4-native.sh" >"$T/build.log" 2>&1 || { tail -30 "$T/build.log"; echo "FAIL: build"; exit 1; }
fi

# shellcheck disable=SC2046 # the flags are words
g++ -std=c++20 -fPIC -O1 "$here/main.cpp" -o "$T/test" $(pkg-config --cflags --libs Qt6Quick fontconfig) 2>"$T/gcc.log" ||
  { head -30 "$T/gcc.log"; echo "FAIL: main.cpp does not compile"; exit 1; }

# LANG is another language than all those tested, as in the shell of someone who picks one in the settings
mkdir -p "$T"/{home,run}; chmod 700 "$T/run"
env -i PATH="$PATH" LANG=C.UTF-8 HOME="$T/home" XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen \
  QT_QUICK_BACKEND=software QT_FORCE_STDERR_LOGGING=1 QML_IMPORT_PATH="$qml" \
  ${FONTCONFIG_FILE:+FONTCONFIG_FILE="$FONTCONFIG_FILE"} timeout 120 "$T/test" 2>"$T/log"
status=$?
if [[ $status -ne 0 ]]; then
  tail -20 "$T/log"; echo "font-fallback: FAILED ($status)"; exit 1
fi
echo "SMOKE OK"
