#!/usr/bin/env bash
# caelestia4: Nexus > About says what is installed, with the real page (modules/caelestia/nexus/pages/AboutPage.qml),
# offscreen, in a made-up home. shell.qml prints every text the page shows. Each case starts with another
# caelestia4-install.json in the shell's folder, the file tools/install-main.sh writes (tools/tests/install-safe) and
# the return to the last good version brings back (tools/tests/install-stamp). Checked:
#   - the product is called caelestia_4, not Caelestia, and the Caelestia plugin's version is not given as its version:
#     not under the name, and not in the "Shell" row; the row "Caelestia plugin" has it;
#   - the installed commit and its date (year-month-day) are shown, and local changes when the file names them;
#   - one line says what it is based on: Caelestia with the plugin's version, end-4 and end4-pC;
#   - the address for reports is shown, the repository the README links, with /issues;
#   - without the file, or with one that isn't what the installer writes, no commit is shown, nothing of a bad file, and
#     no "undefined" or "NaN"; the name and the based-on line are there all the same.
# Usage: tools/tests/about-page/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout; do
  command -v "$tool" >/dev/null || { echo "about-page: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "about-page: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-about.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
shell="$T/shell"
mkdir -p "$T/run"
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As in terminal-choice and end4pc-load, whose stand-ins this takes too: only the services these files use
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/../end4pc-load/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
commit="0123456789abcdef0123456789abcdef01234567"
address=$(grep -oE 'github\.com/[A-Za-z0-9_.-]+/caelestia_4' README.md | head -1)
[[ -n $address ]] || { echo "about-page: the README links no repository"; exit 2; }

# show NAME STAMP-TEXT|-: the page's texts, one a line, in $T/NAME.texts; the plugin's version in $plugin_version
show() {
  local name=$1 home="$T/home-$1" out status
  mkdir -p "$home"/{.config,.local/state,.cache,.local/share}
  rm -f "$shell/caelestia4-install.json"
  [[ $2 == - ]] || printf '%s\n' "$2" >"$shell/caelestia4-install.json"
  out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" \
    XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
    XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" QS_DISABLE_CRASH_HANDLER=1 \
    dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
  [[ -n ${ABOUT_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
  sed -n 's/^.*ABOUT text=//p' <<<"$out" >"$T/$name.texts"
  sed -n 's/^.*ABOUT row=//p' <<<"$out" >"$T/$name.rows"
  plugin_version=$(sed -n 's/^.*ABOUT plugin=//p' <<<"$out" | head -1)
  if ! grep -q 'ABOUT DONE' <<<"$out"; then
    bad "$name: the page did not show (qs exit $status)"
    grep -E 'ABOUT FAIL|ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15
    return 1
  fi
}
# has NAME WHAT GREP-ARGS...: a text of the page matches; hasnt: none does
has() { local n=$1 what=$2; shift 2; if grep -q "$@" "$T/$n.texts"; then ok "$n: $what"; else bad "$n: $what"; fi; }
hasnt() {
  local n=$1 what=$2 hit; shift 2
  if hit=$(grep -m1 "$@" "$T/$n.texts"); then bad "$n: $what (it shows \"$hit\")"; else ok "$n: $what"; fi
}
# What every case must show, whatever the file holds
always() {
  has "$1" "the product is called caelestia_4" -xF "caelestia_4"
  hasnt "$1" "no text calls the product Caelestia" -xF "Caelestia"
  hasnt "$1" "the Caelestia plugin's version is not given as the product's" -xF "v$plugin_version"
  if grep -qxF "Shell=$plugin_version" "$T/$1.rows"; then bad "$1: the row Shell gives the Caelestia plugin's version ($plugin_version)"
  else ok "$1: the row Shell doesn't give the Caelestia plugin's version"; fi
  if grep -qxF "Caelestia plugin=$plugin_version" "$T/$1.rows"; then ok "$1: the row Caelestia plugin gives its version ($plugin_version)"
  else bad "$1: no row Caelestia plugin with its version ($plugin_version)"; fi
  has "$1" "one line says what it is based on: Caelestia $plugin_version, end-4 and end4-pC" \
    -E "^Based on .*Caelestia ${plugin_version//./\\.}.*end-4.*end4-pC|^Based on .*end-4.*end4-pC.*Caelestia ${plugin_version//./\\.}"
  has "$1" "the address for reports is shown ($address/issues)" -F "$address/issues"
  hasnt "$1" "nothing reads undefined, null or NaN" -wE "undefined|null|NaN|Invalid Date"
}

if show installed "{\"commit\": \"$commit\", \"date\": \"2026-12-30T10:11:12+07:00\", \"changed\": false}"; then
  always installed
  has installed "the installed commit is shown" -F "${commit:0:7}"
  has installed "with its date" -F "2026-12-30"
  hasnt installed "no local changes are claimed" -i "local changes"
fi
if show changed "{\"commit\": \"$commit\", \"date\": \"2026-12-30T10:11:12+07:00\", \"changed\": true}"; then
  has changed "the installed commit is shown" -F "${commit:0:7}"
  has changed "and that the clone had local changes" -i "local changes"
fi
if show nofile -; then
  always nofile
  hasnt nofile "no commit is shown" -F "${commit:0:7}"
fi
if show garbled '{"commit": "zzzz-not-a-commit", "date": "date-that-is-none", "changed": "perhaps-changed"}'; then
  always garbled
  hasnt garbled "nothing of the file is shown" -E "zzzz-not-a-commit|date-that-is-none|perhaps-changed"
fi
if show notjson 'not json at all'; then
  always notjson
  hasnt notjson "nothing of the file is shown" -F "not json"
fi

if [[ $fails -eq 0 ]]; then echo "about-page tests: OK"; echo "SMOKE OK"; exit 0; fi
echo "about-page tests: $fails FAILED"
exit 1
