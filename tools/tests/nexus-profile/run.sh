#!/usr/bin/env bash
# Tests that Nexus > About > Profiles and Export (scripts/caelestia4/nexus-profile.sh, nexus-export.sh) leave out the
# keys presets write (e4:panelFamily, e4:end4pc.*: every ignored.json entry whose reason says "Written by presets
# only"): an export and a saved profile never carry them, and applying a profile neither resets nor writes them, not
# even from a profile saved before this rule. Otherwise a profile could swap the bar and the dock behind the applied
# preset's back. Copies of both scripts run on a fake HOME under a temporary directory, with the real E4Defaults.js
# and ignored.json; nothing outside that directory is read but the scripts.
# Usage: tools/tests/nexus-profile/run.sh
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

src="$repo/dots/.config/quickshell/ii"
ii="$tmp/ii"
mkdir -p "$ii/scripts/caelestia4" "$ii/modules/caelestia/nexus/registry"
cp "$src/scripts/caelestia4/nexus-export.sh" "$src/scripts/caelestia4/nexus-profile.sh" "$ii/scripts/caelestia4/"
cp "$src/modules/caelestia/nexus/registry/E4Defaults.js" "$src/modules/caelestia/nexus/registry/ignored.json" \
  "$ii/modules/caelestia/nexus/registry/"
export_sh="$ii/scripts/caelestia4/nexus-export.sh"
profile_sh="$ii/scripts/caelestia4/nexus-profile.sh"

export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" XDG_DATA_HOME="$tmp/home/.local/share" LC_ALL=C
cfg="$XDG_CONFIG_HOME/illogical-impulse/config.json"
mkdir -p "$XDG_CONFIG_HOME/caelestia" "$XDG_CONFIG_HOME/illogical-impulse"
echo '{}' > "$XDG_CONFIG_HOME/caelestia/shell.json"

# Preset A is applied (its end-4 bar on the left, its dock pins), and the owner changed one setting of their own
jq -n '{panelFamily: "ii", end4pc: {bar: {vertical: true}, dock: {enable: true, pinnedApps: ["firefox"]}},
  time: {shortDateFormat: "MM/dd"}}' > "$cfg"

# 1. the export: the owner's change, nothing a preset wrote
out=$("$export_sh" --stdout)
if jq -e '.config.time.shortDateFormat == "MM/dd"' <<< "$out" > /dev/null; then ok "export: the owner's own change is there"
else bad "export: time.shortDateFormat missing: $(jq -c .config <<< "$out")"; fi
if jq -e '.config | has("panelFamily") or has("end4pc") | not' <<< "$out" > /dev/null; then
  ok "export: no panelFamily or end4pc (written by presets)"
else bad "export: preset keys exported: $(jq -c .config <<< "$out")"; fi

# 2. a saved profile carries none of them either
id=$("$profile_sh" save "Work")
pf="$XDG_DATA_HOME/caelestia4/profiles/$id.json"
if jq -e '(.config | has("panelFamily") or has("end4pc") | not) and .config.time.shortDateFormat == "MM/dd"' "$pf" > /dev/null; then
  ok "save: the profile keeps the owner's change, not the preset's bar or dock"
else bad "save: unexpected profile config: $(jq -c .config "$pf")"; fi

# 3. another preset (B) is applied, with the Caelestia bar; the owner changes their date format again. Applying the
#    profile brings the owner's format back and leaves B's bar keys exactly as B set them
jq -n '{panelFamily: "caelestia", end4pc: {bar: {vertical: false, bottom: true}, dock: {enable: false, pinnedApps: ["kitty"]}},
  time: {shortDateFormat: "dd.MM"}}' > "$cfg"
diff_out=$("$profile_sh" diff "$id")
if jq -e '[.changes[].path | select(.[0] == "config" and (.[1] == "panelFamily" or .[1] == "end4pc"))] | length == 0' \
  <<< "$diff_out" > /dev/null; then ok "diff: no preset key among the changes"
else bad "diff: preset keys in the changes: $(jq -c .changes <<< "$diff_out")"; fi
"$profile_sh" apply "$id" "Before Work" > /dev/null
if jq -e '.time.shortDateFormat == "MM/dd"' "$cfg" > /dev/null; then ok "apply: the owner's setting comes back"
else bad "apply: time.shortDateFormat not applied: $(jq -c .time "$cfg")"; fi
if jq -e '.panelFamily == "caelestia" and .end4pc.bar.bottom == true and .end4pc.bar.vertical == false
    and .end4pc.dock.pinnedApps == ["kitty"] and .end4pc.dock.enable == false' "$cfg" > /dev/null; then
  ok "apply: the applied preset's bar and dock left as it set them (not reset to the defaults)"
else bad "apply: the preset keys changed: $(jq -c '{panelFamily, end4pc}' "$cfg")"; fi

# 4. a profile saved before this rule (it still holds panelFamily and an end4pc tree): applying it writes neither
jq '.config.panelFamily = "ii" | .config.end4pc = {bar: {vertical: true}, dock: {pinnedApps: ["firefox"]}}
  | .config.time.shortDateFormat = "d MMM"' "$pf" > "$tmp/old.json"
install -m 600 "$tmp/old.json" "$XDG_DATA_HOME/caelestia4/profiles/Old.json"
"$profile_sh" apply "Old" "Before Old" > /dev/null
if jq -e '.time.shortDateFormat == "d MMM" and .panelFamily == "caelestia" and .end4pc.bar.vertical == false
    and .end4pc.dock.pinnedApps == ["kitty"]' "$cfg" > /dev/null; then
  ok "apply of an older profile: its own settings, never its panelFamily or end4pc"
else bad "apply of an older profile: $(jq -c '{panelFamily, end4pc, time}' "$cfg")"; fi

# 5. the backups made by apply carry no preset keys either (they are exports too)
leaked=0
for f in "$XDG_DATA_HOME"/caelestia4/profiles/*.json; do
  jq -e '.config | has("panelFamily") or has("end4pc")' "$f" > /dev/null && [[ $(basename "$f") != Old.json ]] && leaked=1
done
if ((leaked == 0)); then ok "backups: no preset keys"; else bad "backups: a preset key was saved"; fi

# 6. "Use its layout too" is the person's setting, so a profile saved from now on carries it, on or off. A profile
#    from before the setting says nothing of it, and applying one leaves it as it is: it must not take a preset's bar
#    off the screen. That it was decided once (presets write that) is never exported, and applying a profile never
#    puts it back to false: the next start would decide again, over the person's choice
jq '.background = {usePresetLayout: true, usePresetLayoutDecided: true}' "$cfg" > "$tmp/c.json" && cp "$tmp/c.json" "$cfg"
id2=$("$profile_sh" save "Layout")
pf2="$XDG_DATA_HOME/caelestia4/profiles/$id2.json"
if jq -e '.config.background.usePresetLayout == true and (.config.background | has("usePresetLayoutDecided") | not)' "$pf2" > /dev/null; then
  ok "save: the profile keeps \"Use its layout too\", not that it was decided"
else bad "save: unexpected profile background: $(jq -c .config.background "$pf2")"; fi
jq '.background.usePresetLayout = false' "$cfg" > "$tmp/c.json" && cp "$tmp/c.json" "$cfg"
id3=$("$profile_sh" save "Look only")
if jq -e '.config.background.usePresetLayout == false' "$XDG_DATA_HOME/caelestia4/profiles/$id3.json" > /dev/null; then
  ok "save: a profile saved with it off says so"
else bad "save with it off: $(jq -c .config.background "$XDG_DATA_HOME/caelestia4/profiles/$id3.json")"; fi
"$profile_sh" apply "$id2" "Before Layout" > /dev/null
if jq -e '.background.usePresetLayout == true and .background.usePresetLayoutDecided == true' "$cfg" > /dev/null; then
  ok "apply: the profile's \"Use its layout too\" comes back, and it stays decided"
else bad "apply: $(jq -c .background "$cfg")"; fi
# $id (Work) was saved before the setting was there, and differs in the date format, so there is something to apply
diff_out=$("$profile_sh" diff "$id")
if jq -e '[.changes[].path | select(.[-1] == "usePresetLayout")] | length == 0' <<< "$diff_out" > /dev/null; then
  ok "diff of a profile from before the setting: it is not among the changes"
else bad "diff of a profile from before the setting: $(jq -c .changes <<< "$diff_out")"; fi
"$profile_sh" apply "$id" "Before Work again" > /dev/null
if jq -e '.time.shortDateFormat == "MM/dd" and .background.usePresetLayout == true and .background.usePresetLayoutDecided == true' "$cfg" > /dev/null; then
  ok "apply of a profile from before the setting: its own settings, and the setting stays on"
else bad "apply of a profile from before the setting: $(jq -c '{time, background}' "$cfg")"; fi
"$profile_sh" apply "$id3" "Before Look only" > /dev/null
if jq -e '.background.usePresetLayout == false and .background.usePresetLayoutDecided == true' "$cfg" > /dev/null; then
  ok "apply of a profile saved with it off: off, and still decided"
else bad "apply of a profile saved with it off: $(jq -c .background "$cfg")"; fi
# the export (for reading, or another computer) stays what differs from the defaults: off is not in it
if "$export_sh" --stdout | jq -e '.config.background | has("usePresetLayout") | not' > /dev/null; then
  ok "export: the setting at its default is left out, as every other"
else bad "export: the setting at its default was exported"; fi

if ((fails)); then
  echo "nexus-profile tests: $fails failed"
  exit 1
fi
echo "nexus-profile tests: OK"
