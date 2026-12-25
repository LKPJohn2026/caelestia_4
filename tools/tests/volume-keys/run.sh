#!/usr/bin/env bash
# scripts/caelestia4/volume.sh, what the volume keys run, with a stub wpctl and settings files of its own: the step and
# the limit are those of Nexus > Audio, and a file that is missing, broken or has nonsense in it still leaves the keys
# working. Then that the keys do run it, that Nexus > Keybinds knows them, and that the defaults are the plugin's.
# Usage: tools/tests/volume-keys/run.sh
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
shell="$repo/dots/.config/quickshell/ii"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # check WHAT GOT WANT
  if [[ "$2" == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: '$2', not '$3'"; fails=$((fails + 1)); fi
}
mkdir -p "$tmp/bin" "$tmp/config/caelestia"
printf '#!/bin/sh\necho "$@"\n' >"$tmp/bin/wpctl"
chmod +x "$tmp/bin/wpctl"
key() { env -i PATH="$tmp/bin:$PATH" HOME="$tmp" XDG_CONFIG_HOME="$tmp/config" "$shell/scripts/caelestia4/volume.sh" "$@" 2>&1; }
settings() { printf '%s' "$1" >"$tmp/config/caelestia/shell.json"; }
sink=@DEFAULT_AUDIO_SINK@

settings '{"services": {"audioIncrement": 0.05, "maxVolume": 1.5}}'
check "up: the step and the limit of the settings" "$(key up)" "set-volume -l 1.5 $sink 5%+"
check "down: the step of the settings" "$(key down)" "set-volume -l 1.5 $sink 5%-"
settings '{"services": {"audioIncrement": 0.07}}'
check "a step that isn't exact in binary" "$(key up)" "set-volume -l 1 $sink 7%+"
settings '{"services": {"audioIncrement": 0.02, "maxVolume": 0.85}}'
check "a limit below 100 %" "$(key up)" "set-volume -l 0.85 $sink 2%+"
settings '{"services": {"audioIncrement": 7, "maxVolume": 100}}'
check "numbers out of bounds: the largest Nexus allows" "$(key up)" "set-volume -l 2 $sink 50%+"
settings '{"services": {"audioIncrement": -1, "maxVolume": 0}}'
check "and the smallest" "$(key up)" "set-volume -l 0.5 $sink 1%+"
for text in '{}' '{"services": []}' '[]' '{"services": {"audioIncrement": "a; b", "maxVolume": null}}' 'not JSON' ''; do
  settings "$text"
  check "the defaults with ${text:-an empty file}" "$(key up)" "set-volume -l 1 $sink 10%+"
done
rm "$tmp/config/caelestia/shell.json"
check "the defaults without a file" "$(key down)" "set-volume -l 1 $sink 10%-"
rc=0; key louder >/dev/null || rc=$?
check "anything else is refused" "$rc" 2

plugin="$repo/third_party/caelestia-shell/plugin/src/Caelestia/Config/serviceconfig.hpp"
check "the defaults are the plugin's" "$(sed -nE 's/.*CONFIG_GLOBAL_PROPERTY\(qreal, (audioIncrement|maxVolume), ([0-9.]+)\).*/\1 \2/p' "$plugin" | tr '\n' ' ')" "audioIncrement 0.1 maxVolume 1.0 "
keys="$repo/dots/.config/hypr/hyprland/keybinds.lua"
check "the keys run it" "$(sed -nE 's/^hl\.bind\("XF86Audio(Raise|Lower)Volume", hl\.dsp\.exec_cmd\(qsScripts \.\. "\/caelestia4\/volume\.sh (up|down)"\),$/\1 \2/p' "$keys" | tr '\n' ' ')" "Raise up Lower down "
names="$shell/modules/caelestia/nexus/pages/hyprland/keybinds/KeyNames.qml"
check "Nexus > Keybinds knows them" "$(grep -cE '/volume\\\.sh (up|down)\$/\.test' "$names")" 2

[[ $fails -eq 0 ]] && echo "volume-keys tests: OK" || { echo "volume-keys tests: FAILED ($fails)"; exit 1; }
