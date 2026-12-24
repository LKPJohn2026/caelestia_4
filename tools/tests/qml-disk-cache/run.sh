#!/usr/bin/env bash
# caelestia4: the QML disk cache of the config (packaging/caelestia4-quickshell/qml-disk-cache.patch, upstream PR #1049:
# `//@ pragma DiskCache` loads the config from a file mirror in the runtime dir, which Qt's disk cache accepts). Runs
# Quickshell offscreen on config/ (a shell.qml, a module qs.lib with a singleton and a JS library, a directory import
# and an asset), each run with env -i, a made-up HOME, XDG dirs and runtime dir, Qt's disk cache debug lines on, and
# checks:
#   control  the same config without the pragma: it runs, and Qt caches none of its files (qs: urls, as before)
#   (a)      first run with the pragma: the config is loaded from the mirror, one singleton instance, assets still
#            resolve to the real config, and compiled units (.qmlc, .jsc) appear for shell.qml, lib/Store.qml,
#            widgets/Widget.qml and lib/maths.js
#   (b)      second run: same results, no unit written again and no load error (a unit Qt did not take from the cache
#            would be compiled and saved again)
#   (c)      an edit between runs (Store's value 1 -> 2) shows on the next run (no stale unit): Qt rejects Store's unit
#            by its content checksum and writes it again (and those of the files that use Store), keeps maths.js's,
#            and the run after that writes nothing
#   (d)      hot reload: a running shell picks up an edit (2 -> 3) and still has one singleton instance
# Run by tools/ci-qml.sh (QMLRUN) and CI's QML job, which install this fork's Quickshell. Prints "SMOKE OK" when all
# passed. QS=<path to a qs binary> (and QML_IMPORT_PATH=<its lib/qt6/qml>) tries a build that is not installed.
# Usage: tools/tests/qml-disk-cache/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
QS=${QS:-qs}
for tool in "$QS" timeout find grep sed; do
  command -v "$tool" >/dev/null || { echo "qml-disk-cache: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-qml-disk-cache.XXXXXX) || exit 2
qspid=
trap '[[ -n $qspid ]] && kill "$qspid" 2>/dev/null; rm -rf -- "$T"' EXIT
home="$T/home" run="$T/run" shell="$T/shell"
mkdir -p "$home"/{.config,.local/state,.cache,.local/share} "$run"
chmod 700 "$run"
cache="$home/.cache"
fail=0
ok() { echo "ok: $*"; }
bad() { echo "FAIL: $*"; fail=1; }

qs_env() {
  env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    XDG_CACHE_HOME="$cache" XDG_DATA_HOME="$home/.local/share" XDG_RUNTIME_DIR="$run" \
    QT_QPA_PLATFORM=offscreen QS_DISABLE_CRASH_HANDLER=1 QT_LOGGING_RULES='qt.qml.diskcache.debug=true' \
    ${QML_IMPORT_PATH:+QML_IMPORT_PATH="$QML_IMPORT_PATH"} "$@"
}
# how many files and folders the running shell watches, as the kernel lists them
watches() {
  local pid
  for pid in $(pgrep -f -- "-p $shell"); do cat "/proc/$pid/fdinfo/"* 2>/dev/null; done | grep -c '^inotify wd'
}
# one run that quits once the config has loaded; its output in $T/<name>.log
run_once() {
  qs_env DC_QUIT=1 timeout 30 "$QS" -p "$shell" --no-color >"$T/$1.log" 2>&1
  grep -q 'DC VALUE' "$T/$1.log" || { bad "$1: the config did not load"; grep -E 'ERROR|WARN|caused by' "$T/$1.log" | tail -10; }
}
# the compiled units Qt wrote, with mtime and size
units() { find "$cache" -type f \( -name '*.qmlc' -o -name '*.jsc' -o -name '*.mjsc' \) -printf '%p %T@ %s\n' | sort; }
# the unit Qt keeps for a config file: Qt names it after the SHA-1 of the loaded file's local path, the file in the
# mirror (<runtime dir>/quickshell/vfs/<shell id>/qs/<file>); nothing when there is no mirror or no unit
unit_for() {
  local src sum
  src=$(find "$run/quickshell/vfs" -path "*/qs/$1" 2>/dev/null | head -1)
  [[ -n $src ]] || return 0
  sum=$(printf %s "$src" | sha1sum | cut -d' ' -f1)
  find "$cache" -type f \( -name "$sum.qmlc" -o -name "$sum.jsc" \) | head -1
}
expect() { # name log pattern description
  if grep -q -- "$3" "$T/$2.log"; then ok "$1: $4"; else bad "$1: $4 (no '$3' line)"; grep 'DC ' "$T/$2.log"; fi
}

# control: without the pragma, nothing of the config is cached
cp -R "$here/config" "$shell"
sed -i '/^\/\/@ pragma DiskCache$/d' "$shell/shell.qml"
run_once control
expect control control 'DC VALUE 1' 'the config runs without the pragma'
if [[ -z $(unit_for lib/Store.qml) ]] && grep -q 'qs:@/qs/.*has to be a local file' "$T/control.log"; then
  ok "control: no unit for the config, Qt refuses its qs: urls"
else
  bad "control: expected no unit for the config and Qt's 'has to be a local file' for its qs: urls"
fi
rm -rf -- "$shell" "$cache" "${run:?}"/*; mkdir -p "$cache"

# (a) first run: units appear
cp -R "$here/config" "$shell"
grep -q '^//@ pragma DiskCache$' "$shell/shell.qml" || { echo "qml-disk-cache: config/shell.qml lost its pragma"; exit 2; }
run_once first
expect a first 'DC VALUE 1' 'the config loads with the pragma'
expect a first 'DC SAME true' 'one Store instance for shell.qml and widgets/Widget.qml'
expect a first 'DC SUM 41' 'the JS library runs'
expect a first "DC ASSET file://$shell/assets/note.txt" 'an asset resolves to the real config'
expect a first "DC SELF file://$run/.*/qs/shell.qml" 'shell.qml is loaded from the mirror in the runtime dir'
for f in shell.qml lib/Store.qml widgets/Widget.qml lib/maths.js; do
  if [[ -n $(unit_for "$f") ]]; then ok "a: a unit for $f"; else bad "a: no unit for $f"; fi
done
if grep -q 'Error saving cached version of.*/qs/' "$T/first.log"; then
  bad "a: Qt could not save a unit"; grep 'Error saving' "$T/first.log" | head -5
fi
units >"$T/units.first"

# (b) second run: everything from the cache
run_once second
expect b second 'DC VALUE 1' 'same value'
expect b second 'DC SAME true' 'still one Store instance'
units >"$T/units.second"
if cmp -s "$T/units.first" "$T/units.second"; then ok "b: no unit written again (all taken from the cache)"
else bad "b: units changed on a warm run"; diff "$T/units.first" "$T/units.second" | head; fi
if grep -E 'Error loading .*/qs/|Checksum mismatch' "$T/second.log"; then bad "b: Qt rejected a cached unit"; else ok "b: no cache load error"; fi

# (c) an edit shows on the next run, Qt drops the stale units
store_unit=$(unit_for lib/Store.qml) js_unit=$(unit_for lib/maths.js)
sed -i 's/readonly property int value: 1$/readonly property int value: 2/' "$shell/lib/Store.qml"
grep -q 'value: 2$' "$shell/lib/Store.qml" || { echo "qml-disk-cache: could not edit lib/Store.qml"; exit 2; }
sleep 1 # a new mtime second, should anything still look at mtimes
run_once edited
expect c edited 'DC VALUE 2' 'the edit shows (no stale unit)'
expect c edited 'DC SUM 42' 'the JS library sees the new value'
expect c edited 'Store.qml" from disk cache: "QML source file has a different content checksum' \
  "Qt rejects Store's old unit by its content checksum"
# Store.qml is compiled again, and so are the documents that use it (Qt's checksum of their dependencies changed);
# maths.js uses nothing and stays
units >"$T/units.edited"
changed=$(diff <(cut -d' ' -f1,2 "$T/units.second") <(cut -d' ' -f1,2 "$T/units.edited") | grep '^>' | cut -d' ' -f2)
if grep -qxF -- "$store_unit" <<<"$changed"; then ok "c: lib/Store.qml's unit was written again"
else bad "c: lib/Store.qml's unit ($store_unit) was not written again"; fi
if grep -qxF -- "$js_unit" <<<"$changed"; then bad "c: lib/maths.js's unit was written again, nothing it uses changed"
else ok "c: lib/maths.js's unit was kept"; fi
run_once edited2
expect c edited2 'DC VALUE 2' 'the edit stays'
units >"$T/units.edited2"
if cmp -s "$T/units.edited" "$T/units.edited2"; then ok "c: the run after the edit writes nothing"
else bad "c: units changed on the run after the edit"; fi

# (d) hot reload while running
qs_env timeout 60 "$QS" -p "$shell" --no-color >"$T/live.log" 2>&1 &
qspid=$!
for _ in $(seq 100); do grep -q 'Configuration Loaded' "$T/live.log" && break; sleep 0.2; done
if grep -q 'DC VALUE 2' "$T/live.log"; then
  # The files are watched only just after "Configuration Loaded" (one watch, of something else, is there before it)
  for _ in $(seq 200); do [[ $(watches) -gt 1 ]] && break; sleep 0.1; done
  sleep 1
  # written in place: Quickshell (the pinned one too, with or without the pragma) misses some replaces by rename
  # (sed -i) of a watched file, about half of them here, which is not what this checks
  sed 's/readonly property int value: 2$/readonly property int value: 3/' "$shell/lib/Store.qml" >"$T/Store.qml"
  cat "$T/Store.qml" >"$shell/lib/Store.qml"
  for _ in $(seq 100); do grep -q 'DC VALUE 3' "$T/live.log" && break; sleep 0.2; done
  expect d live 'DC VALUE 3' 'a running shell reloads an edit'
  if [[ $(grep -c 'DC SAME true' "$T/live.log") -ge 2 ]] && ! grep -q 'DC SAME false' "$T/live.log"; then
    ok "d: one Store instance after the reload"
  else bad "d: Store doubled after the reload"; grep 'DC ' "$T/live.log"; fi
else
  bad "d: the live shell did not load"; grep -E 'ERROR|WARN|caused by' "$T/live.log" | tail -10
fi
kill "$qspid" 2>/dev/null; wait "$qspid" 2>/dev/null; qspid=

if [[ $fail -eq 0 ]]; then echo "SMOKE OK"; exit 0; fi
exit 1
