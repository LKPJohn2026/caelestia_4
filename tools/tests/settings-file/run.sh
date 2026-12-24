#!/usr/bin/env bash
# caelestia4: a settings file that can't be read is never lost. Both kinds: config.json through SettingsFile.qml (e4/)
# and shell.json through the Caelestia plugin (plugin/). Each case is a shell of its own on a made-up home, all at once.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
T=$(mktemp -d "${TMPDIR:-/tmp}/c4-settings-file.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
qml=${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}
mkdir -p "$T/e4/modules/common"
cp e4/shell.qml "$T/e4/"
cp ../../../dots/.config/quickshell/ii/modules/common/SettingsFile.qml "$T/e4/modules/common/"
cp -R plugin "$T/"
# FileView drops a reload that comes while a write is still being reported done. This copy never hears of the file's
# changes, so every one of them is missed, not one now and then
cp -R "$T/e4" "$T/unseen"
sed -i 's/^    watchChanges: true$/    watchChanges: false/' "$T/unseen/modules/common/SettingsFile.qml"
grep -q '^    watchChanges: false$' "$T/unseen/modules/common/SettingsFile.qml" ||
  { echo "settings-file: SettingsFile.qml no longer has the 'watchChanges: true' line this test changes"; exit 1; }
# For the two cases with a slow writer: a copy that looks again after 1000 ms in place of 100, four times as always. The
# writer is done just before the last of the four, so each of them counts, and on a busy machine it wouldn't be in 100 ms.
# The copy also says each time that it couldn't read the file
cp -R "$T/e4" "$T/patient"
sed -i '/readonly property Timer retryTimer: Timer {/,/}/s/^        interval: 100$/        interval: 1000/
  s/^        root.damaged = true;$/&\n        console.log("UNREADABLE");/' "$T/patient/modules/common/SettingsFile.qml"
[[ $(grep -c '^        interval: 1000$' "$T/patient/modules/common/SettingsFile.qml") -eq 1 &&
  $(grep -c '^        console.log("UNREADABLE");$' "$T/patient/modules/common/SettingsFile.qml") -eq 1 ]] ||
  { echo "settings-file: SettingsFile.qml no longer has the two lines this test changes (the retryTimer's 'interval: 100', 'root.damaged = true;')"; exit 1; }

E4='{"name": "mine", "size": 5, "sub": {"on": true}}'
SHELL_JSON='{"bar": {"persistent": false}, "notifs": {"defaultExpireTimeout": 4321, "expire": false}}'

# Text that isn't UTF-8, which JSON.parse in QML takes and the adapter doesn't; and a raw tab, the other way round
LATIN1=$'{"name": "caf\xe9", "size": 6}'
LATE='{"notifs": {"defaultExpireTimeout": 1111} "bar": {}}'
TAB=$'{"name": "a\tb", "size": 6, "sub": {"on": true}}'

home() { # home <case>: its folders; sets f (the file), good (the last good copy)
  local h=$T/cases/$1
  mkdir -p "$h/.config/caelestia" "$h/state/caelestia4/settings-copies" "$h/run"; chmod 700 "$h/run"
  if [[ $1 == plugin-* ]]; then f=$h/.config/caelestia/shell.json; else f=$h/.config/config.json; fi
  good=$h/state/caelestia4/settings-copies/${f//\//%}
}
start() { # start <case> [VAR=value ...]: its shell, in the background. (All of them start at once: each has seconds to spare)
  local name=$1 root=e4; shift
  [[ $name == plugin-* ]] && root=plugin
  [[ $name == unseen ]] && root=unseen
  [[ $name == slow* ]] && root=patient
  local h=$T/cases/$name
  env -i PATH="$PATH" LANG=C.UTF-8 HOME="$h" XDG_CONFIG_HOME="$h/.config" XDG_STATE_HOME="$h/state" XDG_RUNTIME_DIR="$h/run" \
    QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$qml" QS_DISABLE_CRASH_HANDLER=1 FILE="$h/.config/config.json" RUN_FOR=4000 "$@" \
    timeout 60 qs -p "$T/$root" --no-color > "$h/log" 2>&1 &
}
# unread <case>: until its shell has read the file four times in vain
unread() { for _ in {1..400}; do [[ $(grep -c UNREADABLE "$T/cases/$1/log" 2>/dev/null) -ge 4 ]] && return; sleep .05; done; }
ready() { for _ in {1..400}; do grep -q READY "$T/cases/$1/log" 2>/dev/null && return; sleep .05; done; }

home good; echo "$E4" > "$f"; start good CHANGE_AFTER=200
home unseen; echo "$E4" > "$f"; start unseen CHANGE_AFTER=200
home during; echo "$E4" > "$f"; start during CHANGE_AFTER=200 CHANGE_AGAIN=1
home url; echo "$E4" > "$good"; echo "${E4:0:30}" > "$f"; start url FILE="file://$f" CHANGE_AFTER=400
home missing; start missing CHANGE_AFTER=400
home cut; echo "$E4" > "$good"; echo "${E4:0:30}" > "$f"; start cut CHANGE_AFTER=400
home empty; echo "$E4" > "$good"; : > "$f"; start empty CHANGE_AFTER=400
home cut-nocopy; echo "${E4:0:30}" > "$f"; start cut-nocopy CHANGE_AFTER=400
home cut-badcopy; echo "${E4:0:30}" > "$f"; echo '[1' > "$good"; start cut-badcopy
home latin1; echo "$E4" > "$good"; printf '%s' "$LATIN1" > "$f"; start latin1 CHANGE_AFTER=400
home tab; echo "$E4" > "$good"; printf '%s' "$TAB" > "$f"; start tab CHANGE_AFTER=400
home private; printf '%s' "${E4:0:30}" > "$f"; chmod 600 "$f"; start private CHANGE_AFTER=400
home edited; echo "$E4" > "$f"; start edited RUN_FOR=6000
home edited-change; echo "$E4" > "$f"; start edited-change CHANGE_AFTER=3500 RUN_FOR=6000
home slow; echo "${E4:0:30}" > "$f"; start slow RUN_FOR=9000
home slow-later; echo "$E4" > "$f"; start slow-later RUN_FOR=9000
home plugin-good; echo "$SHELL_JSON" > "$f"; start plugin-good CHANGE_AFTER=200
home plugin-cut; echo "$SHELL_JSON" > "$good"; echo "${SHELL_JSON:0:40}" > "$f"; start plugin-cut CHANGE_AFTER=200
home plugin-empty; echo "$SHELL_JSON" > "$good"; : > "$f"; start plugin-empty CHANGE_AFTER=200
home plugin-cut-nocopy; echo "${SHELL_JSON:0:40}" > "$f"; start plugin-cut-nocopy CHANGE_AFTER=200
home plugin-late; echo "$SHELL_JSON" > "$good"; start plugin-late
home plugin-edited; echo "$SHELL_JSON" > "$f"; start plugin-edited CHANGE_AFTER=3500 RUN_FOR=6000

# Another program finishes writing it, when the shell is about to look for the last time
(unread slow; home slow; echo "$E4" > "$f") &
(ready edited; home edited; echo '{"name": "typo" "size": 6}' > "$f") &
(ready edited-change; home edited-change; echo '{"name": "typo" "size": 6}' > "$f") &
(ready slow-later; home slow-later; echo '{"name": "new"' > "$f"; unread slow-later; echo '{"name": "new", "size": 6}' > "$f") &
(ready plugin-late; home plugin-late; echo "$LATE" > "$f") &
(ready plugin-edited; home plugin-edited; echo '{"bar": {"persistent": true} "notifs"' > "$f") &
wait

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; sed 's/^/    /' "$T/cases/$case/log"; fails=$((fails + 1)); }
says() { if grep -q -- "$1" "$T/cases/$case/log"; then ok "$case: $2"; else bad "$case: $2 ($1)"; fi; }
silent() { if grep -q DAMAGED "$T/cases/$case/log"; then bad "$case: nothing reported"; else ok "$case: nothing reported"; fi; }
# json <python expression on d, the file's content> (not jq: CI's QML container has none)
json() { if python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(not eval(sys.argv[2]))' "$f" "$1" 2>/dev/null; then ok "$case: $2"; else bad "$case: $2: $(tr -d '\n' < "$f")"; fi; }
broken() { compgen -G "$f.broken-*" | head -1; }
kept() { local k; k=$(broken); if [[ -n $k && $(<"$k") == "$1" ]]; then ok "$case: the damaged file is kept"; else bad "$case: the damaged file is kept"; fi; }
nokept() { if [[ -z $(broken) ]]; then ok "$case: no copy beside it"; else bad "$case: no copy beside it"; fi; }
use() { case=$1; home "$1"; }
ALL='d == {"name": "mine", "size": 99, "sub": {"on": True}}'
TYPO='{"name": "typo" "size": 6}'

use good; says "READY name=mine size=5 on=true" "read"; json "$ALL" "one change keeps the rest"; silent; nokept
if cmp -s "$f" "$good"; then ok "good: the last good copy follows the file"; else bad "good: the last good copy follows the file"; fi
use unseen; json "$ALL" "one change keeps the rest"
if cmp -s "$f" "$good"; then ok "unseen: a write reaches the last good copy by itself"; else bad "unseen: a write reaches the last good copy by itself"; fi
use during; says "END name=later size=99" "a change during a write stays"; json 'd == {"name": "later", "size": 99, "sub": {"on": True}}' "and is saved"
use url; says "READY name=mine size=5 on=true" "a file:// address works too"; json "$ALL" "one change keeps the rest"; kept "${E4:0:30}"
use missing; says "READY name=default" "starts from the defaults"; json 'd["name"] == "default" and d["size"] == 99' "made, and changed"; silent; nokept
use cut; says "DAMAGED start=true restored=true kept=true" "reported"; says "READY name=mine size=5 on=true" "the last good settings are back"; json "$ALL" "one change keeps the rest"; kept "${E4:0:30}"
use empty; says "DAMAGED start=true restored=true kept=false" "reported"; says "READY name=mine size=5 on=true" "the last good settings are back"; json "$ALL" "one change keeps the rest"; nokept
use cut-nocopy; says "DAMAGED start=true restored=false kept=true" "reported"; says "READY name=default" "starts from the defaults"; json 'd["name"] == "default" and d["size"] == 99' "a change is saved"; kept "${E4:0:30}"
use cut-badcopy; says "DAMAGED start=true restored=false kept=true" "a damaged copy is not put back"; kept "${E4:0:30}"
use latin1; says "DAMAGED start=true restored=true kept=true" "reported"; json "$ALL" "one change keeps the rest"
if cmp -s "$(broken)" <(printf '%s' "$LATIN1"); then ok "latin1: kept byte for byte"; else bad "latin1: kept byte for byte"; fi
use tab; says "READY name=a.b size=6 on=true" "what the adapter reads is not damaged"; silent; nokept
use private; if [[ $(stat -c %a "$(broken)" "$good" | sort -u) == 600 ]]; then ok "private: so are its copies"; else bad "private: so are its copies"; fi
use edited; says "DAMAGED start=false" "reported"; says "END name=mine size=5 on=true" "the settings in use stay"; nokept
if [[ $(<"$f") == "$TYPO" ]]; then ok "edited: the file is left for its editor"; else bad "edited: the file is left for its editor"; fi
use edited-change; json "$ALL" "a change writes every setting again"; kept "$TYPO"
use slow; says "READY name=mine size=5 on=true" "waits for the writer"; silent; nokept
use slow-later; says "END name=new size=6" "waits for the writer"; silent; nokept
PALL='not d["bar"]["persistent"] and d["notifs"] == {"defaultExpireTimeout": 4321, "expire": False, "groupPreviewNum": 7}'
use plugin-good; says "READY timeout=4321 expire=false" "read"; json "$PALL" "one change keeps the rest"; nokept
if cmp -s "$f" "$good"; then ok "plugin-good: the last good copy follows the file"; else bad "plugin-good: the last good copy follows the file"; fi
use plugin-cut; says "READY timeout=4321 expire=false" "the last good settings are back"; json "$PALL" "one change keeps the rest"; kept "${SHELL_JSON:0:40}"
use plugin-empty; says "READY timeout=4321 expire=false" "the last good settings are back"; json "$PALL" "one change keeps the rest"; nokept
use plugin-cut-nocopy; json 'd["notifs"]["groupPreviewNum"] == 7' "a change is saved"; kept "${SHELL_JSON:0:40}"
use plugin-late; says "END timeout=5000 expire=true" "a file made after the start doesn't bring the old settings back"; nokept
if [[ $(<"$f") == "$LATE" ]]; then ok "plugin-late: and is left alone"; else bad "plugin-late: and is left alone"; fi
use plugin-edited; says "END timeout=4321 expire=false" "the settings in use stay"; json "$PALL" "a change writes every setting again"; kept '{"bar": {"persistent": true} "notifs"'

[[ $fails -eq 0 ]] && echo "SMOKE OK" || { echo "$fails failed"; exit 1; }
