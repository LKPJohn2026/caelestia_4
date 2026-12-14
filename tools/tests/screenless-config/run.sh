#!/usr/bin/env bash
# caelestia4: static checks for the shell's two noisiest log warnings. Offline, reads the QML only.
#  1. "Config.<x> accessed without a screen": the attached Config only gets a screen on an Item, so a file whose root
#     is a QtObject or Singleton reads GlobalConfig, and ActiveWindow's TextMetrics handler reads root.Config.
#  2. "Cannot read property ... of null" in the file dialog: a FileEntry's modelData goes null while it's torn down.
# Usage: tools/tests/screenless-config/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
M=dots/.config/quickshell/ii/modules/caelestia
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

# 1a. no bare Config.<section> outside comments in a QtObject / Singleton root
sections='appearance|general|background|bar|border|dashboard|launcher|lock|nexus|notifs|osd|services|session|sidebar|utilities|paths'
hits=""
while IFS= read -r f; do
  h=$(grep -nP "(?<![\w.])Config\.($sections)\b" "$f" | grep -vP '^\d+:\s*//' || true)
  [[ -n "$h" ]] && hits+="$f: $h"$'\n'
done < <(grep -rlE '^(QtObject|Singleton) \{' --include='*.qml' "$M")
if [[ -z "$hits" ]]; then ok "no screen-less Config reads in QtObject/Singleton roots"; else bad "screen-less Config reads:"$'\n'"$hits"; fi

# 1b. ActiveWindow's TextMetrics onTextChanged reads root.Config
A=$M/bar/components/ActiveWindow.qml
# a here-string, not a pipe into grep -q: under pipefail grep -q can exit before the writer does (ShellCheck SC2337)
if grep -qP '(?<![\w.])Config\.' <<<"$(awk '/TextMetrics \{/,/onElideWidthChanged/' "$A" | grep -vP '^\s*//')"; then
  bad "ActiveWindow.qml: a bare Config inside TextMetrics"
else ok "ActiveWindow.qml: TextMetrics reads root.Config"; fi

# 2. FolderContents guards modelData where it can be null
F=$M/components/filedialog/FolderContents.qml
grep -q 'showsFrame: !!item.modelData && (' "$F" && ok "FolderContents: showsFrame checks modelData" || bad "FolderContents: showsFrame reads a null modelData"
grep -q 'if (!file || showsFrame)' "$F" && ok "FolderContents: iconSource checks modelData" || bad "FolderContents: iconSource reads a null modelData"
grep -q 'source: item.modelData ? Qt.resolvedUrl(item.modelData.path) : ""' "$F" && ok "FolderContents: Visual source checks modelData" || bad "FolderContents: Visual source reads a null modelData"

[[ $fail == 0 ]] && echo "screenless-config tests: OK"
exit $fail
