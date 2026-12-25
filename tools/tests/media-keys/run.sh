#!/usr/bin/env bash
# caelestia4: the media keys are the shell's shortcuts, for the player it shows (tools/tests/media-player), and beside each
# is a playerctl command that only acts when the shell doesn't run: keybinds.lua as Nexus reads it, the commands run with
# stub qs and playerctl. Both of a pair work on the lock screen, and Nexus names every key.
# Usage: tools/tests/media-keys/run.sh
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in python3 lua jq; do
  command -v "$tool" >/dev/null || { echo "media-keys: $tool is not installed"; exit 2; }
done
T=$(mktemp -d /var/tmp/c4-media-keys.XXXXXX) || exit 2
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { # check WHAT GOT WANT
  if [[ $2 == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: '$2', not '$3'"; fail=1; fi
}

cp -R dots/.config/hypr "$T/hypr"
nexus() { env -i PATH="$PATH" HOME="$T/none" python3 -I "$II/scripts/caelestia4/nexus-keybinds.py" --hypr "$T/hypr" "$@"; }
env -i PATH="$PATH" HOME="$T/none" lua "$II/scripts/caelestia4/nexus-keybinds-dump.lua" "$T/hypr" >"$T/dump.json"
nexus list >"$T/list.json"
mkdir -p "$T/stub"
printf '#!/bin/sh\n[ "$*" = "-c ii ipc call TEST_ALIVE" ] && exit "$SHELL_GONE"\nexit 9\n' >"$T/stub/qs"
printf '#!/bin/sh\ncase "$*" in "metadata mpris:length") echo 200000000; exit ;; esac\necho "$*" >>"$LOG"\n[ "$*" != next ] || exit "$NO_NEXT"\n' >"$T/stub/playerctl"
# (bc does whole numbers here, as in the command)
printf '#!/bin/bash\nread -r sum\necho $((sum))\n' >"$T/stub/bc"
chmod +x "$T/stub/"*
ran() { # ran COMMAND SHELL_GONE NO_NEXT: what playerctl was told
  : >"$T/log"
  env -i PATH="$T/stub:$PATH" HOME="$T/none" qsConfig=ii LOG="$T/log" SHELL_GONE="$2" NO_NEXT="$3" bash -c "$1" >/dev/null 2>&1
  paste -sd, "$T/log"
}
while read -r keys shortcut word title locked; do
  keys=${keys//_/ } title=${title//_/ }
  is="$keys"
  pair=$(jq -c --arg k "$keys" '[.binds[] | select(.keys == $k)]' "$T/dump.json")
  check "$is: the shell's shortcut, then the command" "$(jq -r '[.[].action | .name + (if .name == "global" then " " + .args["1"] else "" end)] | join(", ")' <<<"$pair")" "global caelestia:$shortcut, exec_cmd"
  check "$is: on the lock screen" "$(jq -r '[.[].opts | (objects | .locked) // false] | map(tostring) | join(" ")' <<<"$pair")" "$locked $locked"
  command=$(jq -r '.[1].action.args["1"]' <<<"$pair")
  check "$is: nothing twice while the shell runs" "$(ran "$command" 0 0)" ""
  check "$is: playerctl without the shell" "$(ran "$command" 1 0)" "$word"
  [[ $word != next ]] || check "$is: a player that can't skip goes to the end" "$(ran "$command" 1 1)" "next,position 200"
  check "$is: named in Nexus" "$(jq -r --arg k "$keys" '.shortcuts[] | select((.keys | split(" + ") | sort) == ($k | split(" + ") | sort)) | "\(.category): \(.title) (\(.count))"' "$T/list.json")" "Media: $title (2)"
done <<'KEYS'
SUPER_+_SHIFT_+_N mediaNext next Next_track true
XF86AudioNext mediaNext next Next_track true
SUPER_+_SHIFT_+_ALT_+_mouse:276 mediaNext next Next_track false
SUPER_+_SHIFT_+_B mediaPrev previous Previous_track true
XF86AudioPrev mediaPrev previous Previous_track true
SUPER_+_SHIFT_+_ALT_+_mouse:275 mediaPrev previous Previous_track false
SUPER_+_SHIFT_+_P mediaToggle play-pause Play/pause_media true
XF86AudioPlay mediaToggle play-pause Play/pause_media true
XF86AudioPause mediaToggle play-pause Play/pause_media true
KEYS
for name in mediaNext mediaPrev mediaToggle; do
  check "Players.qml has $name" "$(grep -c "name: \"$name\"" "$II/modules/caelestia/adapters/Players.qml")" 1
done

[[ $fail -eq 0 ]] && echo "media-keys tests: OK" || echo "media-keys tests: FAILED"
exit $fail
