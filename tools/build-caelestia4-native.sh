#!/usr/bin/env bash
# Build our own native QML module (native/caelestia4, import Caelestia4.Native) and install it
# user-locally (~/.local/lib/qt6/qml/Caelestia4). Nothing is installed system-wide.
# It sits next to the vendored Caelestia plugin, so the session's QML_IMPORT_PATH finds it unchanged.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/native/caelestia4"
BUILD="$REPO_ROOT/build/caelestia4-native"
PREFIX="${PREFIX:-$HOME/.local}"

# What this build comes from: the module source and this script, as git has them (install-main.sh compares it)
# (a path not committed yet gives no id, so an uncommitted tree never matches a stamp)
source_id() {
  local ids=() id path
  for path in native/caelestia4 tools/build-caelestia4-native.sh; do
    id=$(git -C "$REPO_ROOT" rev-parse --verify --quiet "HEAD:$path" 2>/dev/null) && ids+=("$id")
  done
  echo "${ids[*]}"
}
[[ "${1:-}" == --source-id ]] && { source_id; exit 0; }

VERSION="0.1.0"

# What its CMake needs, named at once (Qt 6.9+ comes with quickshell)
command -v cmake >/dev/null && command -v ninja >/dev/null && command -v pkg-config >/dev/null || {
  echo "cmake, ninja and pkgconf are needed: yay -S --needed cmake ninja pkgconf" >&2; exit 1; }

cmake -S "$SRC" -B "$BUILD" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DVERSION="$VERSION" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DINSTALL_QMLDIR="lib/qt6/qml"

cmake --build "$BUILD"
[[ "${1:-}" == --build-only ]] && exit 0 # install-main.sh builds everything before it installs any of it
cmake --install "$BUILD"

# What this build was made from, for Nexus > Plugins (a Qt minor update may need a rebuild)
printf '{"qt": "%s", "version": "%s", "built": "%s", "source": "%s"}\n' \
  "$(/usr/lib/qt6/bin/qtpaths6 --qt-version 2>/dev/null || pacman -Q qt6-base | cut -d' ' -f2 | cut -d- -f1)" "$VERSION" \
  "$(date -Iseconds)" "$(source_id)" > "$PREFIX/lib/qt6/qml/Caelestia4/caelestia4-build.json"

echo "Installed Caelestia4.Native QML module to $PREFIX/lib/qt6/qml/Caelestia4"
