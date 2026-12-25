#!/usr/bin/env bash
# Cheap checks for the caelestia family (run by stage-for-test.sh).
#  1. `pragma Singleton` must come before the first `{` in the file. Quickshell's singleton pre-scan
#     stops at the first `{`, even inside a comment (Phase 2 bug: Colours loaded as a type, not a singleton).
#  2. No unported Caelestia imports under modules/caelestia (a qs.X.Y import whose X/Y directory doesn't exist).
#  3. Every text field has a background of its own (or null).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../dots/.config/quickshell/ii"
fail=0
# hyprlock's variables must all exist before the first colours are generated, and the template that generates them
# must keep them too: an undefined one leaves the lock screen with broken colours
hypr=../../hypr
defined() { sed -nE 's/^[[:space:]]*\$([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*=.*/\1/p' "$@" | sort -u; }
# Comments and cmd[...] lines (shell code with variables of its own) aside; the rest of the list is hyprlock's own
used=$(sed -E 's/(^|[[:space:]])#.*$//; /cmd\[/d' "$hypr/hyprlock.conf" "$hypr/hyprlock/layout-full.conf" "$hypr/hyprlock/layout-compact.conf" | grep -oE '\$[A-Za-z_][A-Za-z0-9_]*' | tr -d '$' | sort -u |
    grep -vxE 'ATTEMPTS|FAIL|LAYOUT|HOME|TIME|TIME12|USER|DESC|MONITOR|PAMPROMPT|PAMFAIL|FPRINTPROMPT|FPRINTFAIL|PROMPT[0-9]*' || true)
template=../../matugen/templates/hyprland/hyprlock-colors.conf
# hyprlock-layout.sh shares one password field between the two layouts when the screens differ
field() { sed -n '/^input-field {/,/^}/p' "$1"; }
[[ -n "$(field "$hypr/hyprlock/layout-full.conf")" && "$(field "$hypr/hyprlock/layout-full.conf")" == "$(field "$hypr/hyprlock/layout-compact.conf")" ]] ||
  { echo "LINT: the input-field of hyprlock/layout-full.conf and layout-compact.conf must be the same"; fail=1; }
for var in $(comm -23 <(printf '%s\n' "$used") <(defined "$hypr/hyprlock.conf" "$hypr/hyprlock/layout-full.conf" "$hypr/hyprlock/colors.conf" "$hypr/hyprlock/strings.conf")); do
  echo "LINT: hyprlock.conf uses \$$var, which nothing installed defines"; fail=1
done
for var in $(comm -3 <(defined "$hypr/hyprlock/colors.conf") <(defined "$template")); do
  echo "LINT: \$$var is in only one of hyprlock/colors.conf and its matugen template"; fail=1
done
while IFS= read -r -d '' f; do
  if grep -q '^pragma Singleton' "$f"; then
    p=$(grep -bo '^pragma Singleton' "$f" | head -1 | cut -d: -f1)
    b=$(grep -bo '{' "$f" | head -1 | cut -d: -f1)
    if [[ -n "$b" && "$b" -lt "$p" ]]; then echo "LINT: '{' before 'pragma Singleton' in $f"; fail=1; fi
  fi
done < <(find modules/caelestia panelFamilies -name '*.qml' -print0)
# An import is unported when its qs.* path has no directory here (end-4's qs.services / qs.modules.common exist and
# are used on purpose by the assistant, overlay and adapters)
bad=$(grep -rnE '^\s*import\s+qs\.' --include='*.qml' modules/caelestia | grep -v 'caelestia4: keep' \
      | while IFS= read -r line; do
          mod=$(sed -E 's/.*import[[:space:]]+qs\.([A-Za-z0-9_.]+).*/\1/' <<<"$line")
          [[ -d "${mod//.//}" ]] || echo "$line"
        done || true)
[[ -z "$bad" ]] || { echo "LINT: unported imports:"; echo "$bad"; fail=1; }
# A text field without a background of its own gets the control style's: a box in the Qt theme's colour, which is white
# under light text until the first wallpaper or colour scheme writes that theme (shell.qml, QT_STYLE_OVERRIDE)
python3 -I - <<'PY' || fail=1
import pathlib, re, sys
bad = 0
blank = lambda m: re.sub(r"[^\n]", " ", m[0])  # same length and lines, so what is found is where it was
for f in sorted(pathlib.Path(".").rglob("*.qml")):
    s = f.read_text()
    controls = re.search(r"^import QtQuick\.Controls\b[ \d.]*(?:as (\w+))?", s, re.M)
    if not controls:
        continue
    s = re.sub(r'"(?:[^"\\\n]|\\.)*"|\'(?:[^\'\\\n]|\\.)*\'|//[^\n]*|/\*.*?\*/', blank, s, flags=re.S)
    prefix = re.escape(controls[1] + ".") if controls[1] else r"(?<![\w.])"
    for m in re.finditer(prefix + r"(TextArea|TextField|ComboBox|SpinBox)\s*\{", s):
        depth, own, i = 1, "", m.end()
        while depth and i < len(s):  # the control's own lines, not those of what is inside it
            depth += {"{": 1, "}": -1}.get(s[i], 0)
            own += s[i] if depth == 1 else ""
            i += 1
        if not re.search(r"(?:^|[;}\n])\s*background\s*:", own):
            print(f"LINT: {f}:{s.count(chr(10), 0, m.start()) + 1}: a {m[1]} without a background of its own (background: null for none)")
            bad = 1
sys.exit(bad)
PY
[[ $fail -eq 0 ]] && echo "lint: OK"
exit $fail
