#!/usr/bin/env bash
# caelestia4: Nexus > Apps > Terminal, with the real page (modules/caelestia/nexus/pages/AppsPage.qml), offscreen, in a
# made-up home. shell.qml picks the terminal "Alpha Term" in the page's own row, as a click in its list does. Each case
# starts with other terminal lists (xdg-terminal-exec's format, as uwsm 0.28 reads it: `entry.desktop[:action]`
# lines, `-entry.desktop` and `+entry.desktop` for the fallback search, `/execarg_default:entry.desktop:ARG`, comments;
# per config folder the `<Desktop>-xdg-terminals.list` of each name in XDG_CURRENT_DESKTOP is read before
# `xdg-terminals.list`, and the first entry found is the terminal). After the choice:
#   - the terminal the session would open, by that reading, is the chosen one;
#   - every line that was in a list is still there, in its order;
#   - a copy that holds the list as it was exists beside a list that was changed;
#   - the row shows the terminal that is in effect, before and after.
# After a second choice on the same page the line of the first is still there too, and so is a copy of the first list.
# When that copy can't be made, or the list can't be written or read, nothing is written, the row goes on showing the old
# one, Caelestia's own setting (general.apps.terminal) keeps its value, and the page says so, naming the list.
# Usage: tools/tests/terminal-choice/run.sh        Exit: 0 passed, 1 failed, 2 could not run
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
[[ $(id -u) -ne 0 ]] || { echo "terminal-choice: root can write everywhere, so this can't be tested as root"; exit 2; }
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here/../../.." || exit 2
II=dots/.config/quickshell/ii
for tool in qs dbus-run-session timeout python3; do
  command -v "$tool" >/dev/null || { echo "terminal-choice: $tool is not installed"; exit 2; }
done
plugin="${QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}"
[[ -e $plugin/Caelestia/qmldir ]] || { echo "terminal-choice: no Caelestia plugin in $plugin"; exit 2; }
T=$(mktemp -d /var/tmp/c4-term.XXXXXX) || exit 2
trap 'chmod -R u+rwX "$T"; rm -rf -- "$T"' EXIT
shell="$T/shell"
mkdir -p "$T/run" "$T/apps/applications"
chmod 700 "$T/run"
cp -R "$II" "$shell" || exit 2
# shellcheck source=tools/lib-fill-submodules.sh
source tools/lib-fill-submodules.sh
fill_submodules "$shell" || exit 2
# As in hold-to-confirm and end4pc-load, whose stand-ins this takes too: only the services these files use
keep=(AppLauncher AppSearch Audio Battery BluetoothStatus DateTime GlobalFocusGrab HyprlandData HyprlandXkb
  MprisController Network ResourceUsage SystemInfo TimerService Todo TrayService Translation)
args=()
for k in "${keep[@]}"; do args+=(! -name "$k.qml"); done
find "$shell/services" -maxdepth 1 -name '*.qml' "${args[@]}" -delete
cp -R "$here/../end4pc-load/stubs/." "$shell/"
cp "$here/shell.qml" "$shell/shell.qml"

# The only apps the page can list: four made-up terminals
for t in alpha beta gamma delta; do
  printf '[Desktop Entry]\nType=Application\nName=%s Term\nExec=c4-%s\nCategories=System;TerminalEmulator;\n' \
    "${t^}" "$t" >"$T/apps/applications/c4-$t.desktop"
done

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

# The terminal lists in a folder, each with its name
lists() { (cd "$1" && for f in *xdg-terminals.list; do [[ ! -e $f ]] || { echo "== $f"; cat "$f"; }; done); }

# case name, XDG_CURRENT_DESKTOP, the name the row shows first, a second choice; the lists are in $T/home-NAME/.config
# already. Prints the checks
run_case() {
  local name=$1 desktop=$2 second=${4:-} home="$T/home-$1" cfg out status before after option toasts
  cfg="$home/.config"
  mkdir -p "$cfg" "$home"/{.local/state,.cache,.local/share}
  mkdir -p "$T/was-$name"
  cp -a "$cfg"/*xdg-terminals.list "$T/was-$name/" 2>/dev/null
  [[ $name != unreadable ]] || chmod 000 "$cfg/xdg-terminals.list"
  out=$(env -i PATH="$PATH" LANG=C.UTF-8 HOME="$home" XDG_CONFIG_HOME="$cfg" XDG_CURRENT_DESKTOP="$desktop" \
    XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" \
    XDG_DATA_DIRS="$T/apps" XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$plugin" \
    QS_DISABLE_CRASH_HANDLER=1 TERM_PICK=c4-alpha TERM_PICK2="$second" \
    dbus-run-session -- timeout 90 qs -p "$shell" --no-color 2>&1); status=$?
  [[ -n ${TERM_DEBUG:-} ]] && printf "%s\n" "$out" | sed "s#$T#T#g"
  if ! grep -q 'TERM DONE' <<<"$out"; then
    bad "$name: the run did not finish (qs exit $status)"
    grep -E 'TERM FAIL|ERROR|caused by|is not a type|rror:' <<<"$out" | grep -v 'Failed to start IPC server' | sed "s#$T#T#g" | tail -15
    return
  fi
  before=$(sed -n 's/^.*TERM before=//p' <<<"$out") after=$(sed -n 's/^.*TERM after=//p' <<<"$out")
  # (none: no list yet, the row falls back on Caelestia's own setting, which is not this test's subject)
  if [[ -z ${3:-} ]]; then :; elif [[ $before == "${3:-}" ]]; then ok "$name: the row shows the terminal in effect: $before"; else bad "$name: the row shows \"$before\", the terminal in effect is \"${3:-}\""; fi
  option=$(sed -n 's/^.*TERM option=//p' <<<"$out") toasts=$(grep -c 'TERM toast=.*xdg-terminals\.list' <<<"$out")
  if [[ " $refused " == *" $name "* ]]; then
    chmod -R u+rwX "$cfg"
    [[ $after == "$before" ]] && ok "$name: the row still shows $before" || bad "$name: the row shows \"$after\", not $before"
    [[ $(lists "$cfg") == "$(lists "$T/was-$name")" ]] && ok "$name: the list is as it was" || bad "$name: the list was changed"
    [[ ${option%|*} == "${option#*|}" ]] && ok "$name: Caelestia's own setting keeps its value" || bad "$name: Caelestia's own setting was changed (before|after: $option)"
    [[ $toasts -ge 1 ]] && ok "$name: the page says so, with the list's name" || bad "$name: the page doesn't say that nothing was changed"
    return
  fi
  [[ ${option#*|} == "${second:-c4-alpha}" ]] && ok "$name: Caelestia's own setting follows" || bad "$name: Caelestia's own setting doesn't follow (before|after: $option)"
  [[ $toasts -eq 0 ]] && ok "$name: no failure is said" || bad "$name: a failure is said"
  [[ $after == "Alpha Term" ]] && ok "$name: after the choice the row shows Alpha Term" || bad "$name: after the choice the row shows \"$after\""
  if [[ -n $second ]]; then
    after=$(sed -n 's/^.*TERM again=//p' <<<"$out")
    [[ $after == "Delta Term" ]] && ok "$name: after the second choice the row shows Delta Term" || bad "$name: after the second choice the row shows \"$after\""
  fi
  python3 - "$cfg" "$T/was-$name" "$desktop" "$name" "$second" <<'PY' | while read -r verdict text; do if [[ $verdict == ok ]]; then ok "$text"; else bad "$text"; fi; done
import os, sys
cfg, was, desktop, name, second = sys.argv[1:6]
picks = ["c4-alpha.desktop"] + ([second + ".desktop"] if second else [])
chosen = picks[-1]
start = set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_")
order = [d + "-xdg-terminals.list" for d in desktop.split(":") if d] + ["xdg-terminals.list"]

def lines(path):
    try:
        with open(path, encoding="utf-8", newline="") as f:
            return f.read().split("\n")
    except FileNotFoundError:
        return None

def entry(line):
    line = line.strip()
    return bool(line) and line[0] in start and ".desktop" in line

# The terminal by uwsm's reading: the first entry, the desktop's lists before the plain one
first = None
for f in order:
    for line in lines(os.path.join(cfg, f)) or []:
        if entry(line) and first is None:
            first = line.strip()
print("ok" if first == chosen else "FAIL", f"{name}: the session's terminal is the chosen one (it is {first})")

if second:
    plain = [l.strip() for l in lines(os.path.join(cfg, "xdg-terminals.list")) or []]
    print("ok" if picks[0] in plain else "FAIL", f"{name}: the line of the first choice is still there after the second")

for f in sorted(os.listdir(was)):
    old, new = lines(os.path.join(was, f)), lines(os.path.join(cfg, f))
    if new is None:
        print("FAIL", f"{name}: {f} is gone")
        continue
    # Apart from the chosen entries' own lines and the empty end, nothing was added, dropped or moved
    strip = lambda ls: [l for l in ls if l.strip() not in picks and l != ""]
    kept = strip(new) == strip(old)
    print("ok" if kept else "FAIL", f"{name}: {f} keeps every line it had ({len(strip(old))} before, {len(strip(new))} of them after)")
    if new != old:
        raw = open(os.path.join(was, f), "rb").read()
        copies = [c for c in os.listdir(cfg) if c != f and c.startswith(f) and open(os.path.join(cfg, c), "rb").read() == raw]
        print("ok" if copies else "FAIL", f"{name}: a copy of {f} as it was is kept beside it")
PY
}
# The cases run in a pipe (a subshell), so the failures are counted from what was printed
count_and_show() { tee "$T/out-$1"; }

mk() { mkdir -p "$T/home-$1/.config"; cat >"$T/home-$1/.config/$2"; }

# 1. A list written by hand: a directive first, fallbacks, exclusions, comments
mk rich xdg-terminals.list <<'LIST'
# my terminals
/execarg_default:c4-beta.desktop:-e
c4-beta.desktop
-c4-gamma.desktop
+c4-delta.desktop

# the fallback
c4-delta.desktop:new-window
LIST
# 2. The chosen one is already in the list, further down; no newline at the end
mk listed xdg-terminals.list < <(printf 'c4-beta.desktop\nc4-alpha.desktop\n# the end')
# 3. No list at all: it is made
mkdir -p "$T/home-none/.config"
# 4. The desktop's own list is read first, so it decides
mk desktop Hyprland-xdg-terminals.list <<'LIST'
# for Hyprland
c4-gamma.desktop
LIST
mk desktop xdg-terminals.list <<'LIST'
# everywhere else
c4-beta.desktop
LIST
# 5. Windows line ends, which every line keeps; 6. no entry at all, and no newline at the end
mk crlf xdg-terminals.list < <(printf '# mine\r\nc4-beta.desktop\r\n-c4-gamma.desktop\r\n')
mk noentry xdg-terminals.list < <(printf '# mine\n/execarg_default:c4-alpha.desktop:-e')
# 7. A folder where the copy would go: it can't be made
mk nocopy xdg-terminals.list <<<"c4-beta.desktop"
mkdir "$T/home-nocopy/.config/xdg-terminals.list.caelestia4.bak"
# 8. Two choices one after the other, without a list and with one
mkdir -p "$T/home-twicenone/.config"
mk twice xdg-terminals.list < <(printf '# mine\nc4-beta.desktop\nc4-delta.desktop\n')
# 9. A list that can't be written, 10. none in a folder where none can be made, 11. a list that can't be read
mk readonly xdg-terminals.list <<<"c4-beta.desktop"
chmod 444 "$T/home-readonly/.config/xdg-terminals.list"
mkdir -p "$T"/home-nofolder/.config/{caelestia,illogical-impulse}
chmod 555 "$T/home-nofolder/.config"
mk unreadable xdg-terminals.list <<<"c4-beta.desktop"
refused="nocopy readonly nofolder unreadable"

{
  run_case rich "" "Beta Term"
  run_case listed "" "Beta Term"
  run_case none ""
  run_case desktop Hyprland "Gamma Term"
  run_case crlf "" "Beta Term"
  run_case noentry ""
  run_case nocopy "" "Beta Term"
  run_case readonly "" "Beta Term"
  run_case nofolder ""
  run_case unreadable ""
  run_case twicenone "" "" c4-delta
  run_case twice "" "Beta Term" c4-delta
} | count_and_show all
fails=$(grep -c '^FAIL' "$T/out-all")

if [[ $fails -eq 0 ]]; then echo "terminal-choice tests: OK"; echo "SMOKE OK"; exit 0; fi
echo "terminal-choice tests: $fails FAILED"
exit 1
