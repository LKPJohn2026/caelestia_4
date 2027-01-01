#!/usr/bin/env bash
# Build ONLY the Caelestia C++ QML plugin from the vendored subtree and install it
# user-locally (~/.local/lib/qt6/qml/Caelestia). Nothing is installed system-wide.
# The import path is added only in the Hyprland session (QML_IMPORT_PATH in env.lua).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/third_party/caelestia-shell"
BUILD="$REPO_ROOT/build/caelestia-plugin"
PREFIX="${PREFIX:-$HOME/.local}"

# caelestia4: what this build comes from: its source and our translations, as git has them (install-main.sh compares it)
source_id() { git -C "$REPO_ROOT" rev-parse HEAD:third_party/caelestia-shell/plugin HEAD:tools/i18n 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
[[ "${1:-}" == --source-id ]] && { source_id; exit 0; }

# Vendored: caelestia-dots/shell main acd4024b (v2.5.0+92, 2026-12-12; plugin/ only); before that 4b1dae84 (v2.5.0+50), 2e1c51fa (v2.5.0+48), 29fcf69a (v2.5.0+39), 21a75375 (v2.5.0+20); originally v2.5.0 -> d999d487
VERSION="2.5.0"
GIT_REVISION="acd4024b2"

# caelestia4: our translations (tools/i18n/caelestia-<lang>.po) go into the plugin's catalogs (trs/<lang>.po)
TRS="$SRC/plugin/src/Caelestia/I18n/trs"
mkdir -p "$TRS"
rm -f -- "$TRS"/*.po # a language taken out of tools/i18n leaves the plugin too (trs/ is git-ignored)
for po in "$REPO_ROOT"/tools/i18n/caelestia-*.po; do
  [[ -e "$po" ]] || continue
  lang=$(basename "$po" .po); lang=${lang#caelestia-}
  cp "$po" "$TRS/$lang.po"
done

# caelestia4: what its CMake needs, named at once (./setup install-deps installs them: illogical-impulse-caelestia4)
command -v cmake >/dev/null && command -v ninja >/dev/null && command -v pkg-config >/dev/null || {
  echo "cmake, ninja and pkgconf are needed: yay -S --needed cmake ninja pkgconf" >&2; exit 1; }
missing=()
for mod in libqalculate:libqalculate libpipewire-0.3:pipewire aubio:aubio; do
  pkg-config --exists "${mod%%:*}" || missing+=("${mod##*:}")
done
pkg-config --exists libcava || pkg-config --exists cava || missing+=(libcava)
[[ ${#missing[@]} -eq 0 ]] || { echo "Missing to build the plugin: yay -S --needed ${missing[*]}" >&2; exit 1; }

cmake -S "$SRC" -B "$BUILD" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DENABLE_MODULES=plugin \
  -DVERSION="$VERSION" \
  -DGIT_REVISION="$GIT_REVISION" \
  -DDISTRIBUTOR="caelestia_4" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DINSTALL_QMLDIR="lib/qt6/qml"

cmake --build "$BUILD"
[[ "${1:-}" == --build-only ]] && exit 0 # install-main.sh builds everything before it installs any of it
cmake --install "$BUILD"

# caelestia4: what this build was made from, for Nexus > Plugins (the plugin uses Qt's private API: a Qt minor update
# needs a rebuild, and the .so files don't say which Qt they were built with)
printf '{"qt": "%s", "revision": "%s", "version": "%s", "built": "%s", "source": "%s"}\n' \
  "$(/usr/lib/qt6/bin/qtpaths6 --qt-version 2>/dev/null || pacman -Q qt6-base | cut -d' ' -f2 | cut -d- -f1)" "$GIT_REVISION" "$VERSION" \
  "$(date -Iseconds)" "$(source_id)" > "$PREFIX/lib/qt6/qml/Caelestia/caelestia4-build.json"

echo "Installed Caelestia QML plugin to $PREFIX/lib/qt6/qml/Caelestia"
