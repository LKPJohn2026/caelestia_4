#!/usr/bin/env bash
# caelestia4: static checks for log warnings the shell used to repeat. Offline, reads the QML only.
#  1. "Config.<x> accessed without a screen": the attached Config only gets a screen on an Item, so a file whose root
#     is a QtObject or Singleton reads GlobalConfig, and ActiveWindow's TextMetrics handler reads root.Config.
#  2. "Cannot read property ... of null" in the file dialog: a FileEntry's modelData goes null while it's torn down.
#  3. "Tokens.padding accessed without a screen" from a TextMetrics, and the TypeError / "Unable to assign [undefined]"
#     trio an assistant message logs while it is removed (no messageData for a moment).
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

# 1c. no TextMetrics (not an Item, so never given a screen) reads a screen-scaled token group without an item in front
# (root.Tokens / item.CC.Tokens): Tokens.rounding, .spacing, .padding and .sizes warn there, Tokens.font does not
hits=$(python3 -I - "$M" <<'EOF'
import pathlib, re, sys
for f in sorted(pathlib.Path(sys.argv[1]).rglob("*.qml")):
    s = f.read_text(errors="replace")
    for m in re.finditer(r"\bTextMetrics\s*\{", s):
        i, depth = m.end(), 1
        while depth and i < len(s):
            depth += {"{": 1, "}": -1}.get(s[i], 0)
            i += 1
        body = "\n".join(l for l in s[m.start():i].splitlines() if not l.strip().startswith("//"))
        if re.search(r"(?<![\w.])(CC\.)?Tokens\.(rounding|spacing|padding|sizes)\b", body):
            print(f"{f}:{s.count(chr(10), 0, m.start()) + 1}")
EOF
)
if [[ -z "$hits" ]]; then ok "no TextMetrics reads a screen-scaled Tokens group of its own"; else bad "screen-less Tokens reads in TextMetrics:"$'\n'"$hits"; fi

# 2. FolderContents guards modelData where it can be null
F=$M/components/filedialog/FolderContents.qml
grep -q 'showsFrame: !!item.modelData && (' "$F" && ok "FolderContents: showsFrame checks modelData" || bad "FolderContents: showsFrame reads a null modelData"
grep -q 'if (!file || showsFrame)' "$F" && ok "FolderContents: iconSource checks modelData" || bad "FolderContents: iconSource reads a null modelData"
grep -q 'source: item.modelData ? Qt.resolvedUrl(item.modelData.path) : ""' "$F" && ok "FolderContents: Visual source checks modelData" || bad "FolderContents: Visual source reads a null modelData"

# 3. An assistant message being removed has no messageData for a moment: nothing it binds may throw or assign undefined
S=dots/.config/quickshell/ii/modules/common/functions/StringUtils.qml
grep -q 'typeof markdown !== "string"' <<<"$(grep -A4 'function splitMarkdownBlocks' "$S")" \
  && ok "splitMarkdownBlocks returns no blocks for a missing text" || bad "splitMarkdownBlocks reads .length of a missing text"
AM=$M/assistant/aiChat/AiMessage.qml
grep -q 'active: (root.messageData?.localFilePath?.length ?? 0) > 0' "$AM" \
  && ok "AiMessage: the attachment Loader's active is always a bool" || bad "AiMessage: the attachment Loader's active can be undefined"
TB=$M/assistant/aiChat/MessageTextBlock.qml
grep -q 'target: root.messageData ?? null' "$TB" && ! grep -q 'root.messageData.done ? 1 : 0' "$TB" \
  && ok "MessageTextBlock: Connections target and fade-in read a missing message safely" \
  || bad "MessageTextBlock: a missing message reaches the Connections target or .done"
# The removal-time guard is tested for real too: the function itself, run on what a removed message gives it
node -e '
const src = require("fs").readFileSync(process.argv[1], "utf8");
const body = src.slice(src.indexOf("function splitMarkdownBlocks"));
const fn = new Function("return (" + body.slice(0, body.indexOf("\n    }\n") + 6).replace(/^function /, "function ") + ")")();
for (const v of [undefined, null, 5]) if (JSON.stringify(fn(v)) !== "[]") process.exit(1);
if (fn("a ```js\nx```").length !== 2) process.exit(1);
' "$S" 2>/dev/null && ok "splitMarkdownBlocks(undefined/null/number) is [], real text still splits" || bad "splitMarkdownBlocks on a missing text"

[[ $fail == 0 ]] && echo "screenless-config tests: OK"
exit $fail
