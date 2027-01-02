#!/usr/bin/env bash
# caelestia4: what the installer must never cost anyone. tools/install-main.sh and tools/uwsm-setup.sh run whole, from a
# copy of this clone in a temporary folder, on made-up home folders, with stand-ins for pacman, systemctl, cmake and the
# like first on PATH; rsync, jq, git and python3 are the real ones. There is no session bus, so no keyring or wallet is
# ever asked. Checked:
#   1. a config folder that is a link (hypr, quickshell/ii, matugen): none of the files behind it is lost, the installer
#      stops before it changes anything and names the link and where it leads; ~/.config or ~/.config/quickshell as a
#      link and plain folders install as before, with what they replace in the backup; links inside hypr (custom/ and
#      others) lose nothing behind them, and a folder linked to the clone's own is no reason to stop. A custom that is a
#      link to nowhere stops it too, one that is a file goes to the backup
#      Files the installer edits in place (custom/env.lua, xdph.conf, the portals' choice) or adds to (general.lua) that
#      are links themselves stay links, and the edit is in the file behind them
#   2. a native module that doesn't build: the installer stops before the shell is copied, on a first install and on an
#      update, where both modules and the shell files of before stay. The same for the Caelestia plugin
#   3. an account with a KWallet, whatever the wallet is called: no --password-store line is written; without one the
#      flags files name gnome-keyring as before, and one that is a link has its contents in the backup. A KWallet set
#      to keep its entries in another keyring has no wallet file, and counts as one
#   4. ~/.config/uwsm/env-hyprland: a file of the person's own is in a backup before ours replaces it; ours, of this
#      version or an earlier one, is replaced without one
#   5. which commit is installed: the installer writes it to caelestia4-install.json in the shell's own folder (Nexus >
#      About and the diagnostics read it there; the return to the last good version copies that folder, so the file
#      comes back with the version it describes). The clone's commit, that commit's date, and whether the shell's files
#      in the clone were changed, whatever the person's git config says. A second install of the same commit, or of one
#      that changed no file of the shell, leaves the version the guard knows; none from a clone without a commit, and
#      nothing written into a clone the folder is linked to
# Usage: tools/tests/install-safe/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }
check() { # check <what> <command...>
  local what=$1; shift
  if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi
}
same() { # same <what> <got> <wanted>
  if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got '$2', wanted '$3'"; fi
}
for c in rsync jq git python3; do
  command -v "$c" >/dev/null || { echo "FAIL: $c is not installed (the installer copies with it)"; echo "install-safe tests: FAILED"; exit 1; }
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CEILING_DIRECTORIES="$tmp" # the copies below are no git repositories, and none above them is asked

# ---- stand-ins, first on PATH
bin="$tmp/bin"
mkdir -p "$bin"
cat >"$bin/pacman" <<'SH'
#!/bin/sh
[ "$*" = "-Q qt6-base" ] && echo "qt6-base 6.10.1-2"
exit 0
SH
cat >"$bin/systemctl" <<'SH'
#!/bin/sh
echo "$*" >>"$STUB_LOG"
SH
# cmake as the two build scripts call it: configure (the prefix kept), build (the native module's fails when
# STUB_NATIVE_FAILS is set, the plugin's when STUB_PLUGIN_FAILS is), install (one file, holding STUB_BUILD)
cat >"$bin/cmake" <<'SH'
#!/bin/sh
case "$1" in
  -S)
    mkdir -p "$4"
    for a in "$@"; do case $a in -DCMAKE_INSTALL_PREFIX=*) printf '%s\n' "${a#*=}" >"$4/stub-prefix" ;; esac; done ;;
  --build)
    case "$2" in
      */caelestia4-native) [ -z "$STUB_NATIVE_FAILS" ] || { echo "stand-in cmake: the native module doesn't build" >&2; exit 1; } ;;
      *) [ -z "$STUB_PLUGIN_FAILS" ] || { echo "stand-in cmake: the plugin doesn't build" >&2; exit 1; } ;;
    esac ;;
  --install)
    case "$2" in */caelestia4-native) module=Caelestia4 ;; *) module=Caelestia ;; esac
    dir="$(cat "$2/stub-prefix")/lib/qt6/qml/$module"
    mkdir -p "$dir" && printf 'build %s\n' "$STUB_BUILD" >"$dir/qmldir" ;;
  *) exit 98 ;;
esac
SH
# A later backup folder each time it is asked for a name, so two in one run can't be taken for one
cat >"$bin/date" <<'SH'
#!/bin/sh
[ "$*" = "+%Y%m%d-%H%M%S" ] || exec /usr/bin/date "$@"
echo >>"$STUB_LOG.dates"
printf '20270101-%06d\n' "$(wc -l <"$STUB_LOG.dates")"
SH
# KDE's, only there when a case says what it answers
cat >"$bin/kreadconfig6" <<'SH'
#!/bin/sh
[ -n "$STUB_KSECRETD" ] || exit 127
[ "$*" = "--file kwalletrc --group KSecretD --key Enabled" ] && echo "$STUB_KSECRETD"
SH
# A keyboard only when a case names one
cat >"$bin/localectl" <<'SH'
#!/bin/sh
[ -z "$STUB_KEYBOARD" ] || echo "   X11 Layout: $STUB_KEYBOARD"
SH
for name in ninja pkg-config fc-list uwsm uwsm-app; do printf '#!/bin/sh\nexit 0\n' >"$bin/$name"; done
# Not there, whatever this computer has: the installer only warns without them
for name in uv caelestia hyprctl hyprlock xdg-user-dir update-desktop-database notify-send; do
  printf '#!/bin/sh\nexit 127\n' >"$bin/$name"
done
chmod +x "$bin"/*

# ---- a copy of this clone: the installer's own scripts and files, the checks of the whole repo left out
clone="$tmp/clone"
mkdir -p "$clone/tools" "$clone/sdata/uv" "$clone/native/caelestia4" "$clone/third_party/caelestia-shell"
cp -a "$repo/dots" "$repo/dots-extra" "$clone/"
for f in install-main.sh lib-require-dot-config.sh uwsm-setup.sh keyring-switch.py build-caelestia-plugin.sh build-caelestia4-native.sh; do
  cp "$repo/tools/$f" "$clone/tools/$f"
done
cp "$repo/sdata/uv/requirements.txt" "$clone/sdata/uv/"
for f in lint-caelestia.sh aur-update-service.sh passwordless-sudo-setup.sh fans-full-setup.sh update-at-shutdown-service.sh; do
  printf '#!/bin/sh\nexit 0\n' >"$clone/tools/$f"
done
chmod -R u+w "$clone"
chmod +x "$clone"/tools/*.sh
# The shapes library is a submodule, empty in a plain checkout: the installer only looks for this file
shapes="$clone/dots/.config/quickshell/ii/modules/common/widgets/shapes"
mkdir -p "$shapes"
[[ -f "$shapes/material-shapes.js" ]] || : >"$shapes/material-shapes.js"

n=0
new_home() { n=$((n + 1)); home="$tmp/home$n"; out="$tmp/out$n"; mkdir -p "$home"; }
# run_in HOME SCRIPT [NAME=VALUE...]: status in $rc, what it said in $out
run_in() {
  local h=$1 script=$2; shift 2
  rc=0
  env -i PATH="$bin:$PATH" HOME="$h" LANG=C.UTF-8 GIT_CEILING_DIRECTORIES="$tmp" STUB_LOG="$tmp/systemctl.log" \
    STUB_NATIVE_FAILS="" STUB_PLUGIN_FAILS="" STUB_KSECRETD="" STUB_KEYBOARD="" STUB_BUILD=one "$@" bash "$script" >"$out" 2>&1 || rc=$?
}
install_main() { local h=$1; shift; run_in "$h" "$clone/tools/install-main.sh" "$@"; }
# Every file, folder and link under a folder, with the files' contents
snapshot() { (cd "$1" && find . -mindepth 1 -printf '%y %p %l\n' | sort && find . -type f -exec sha256sum {} + | sort); }
# not_lost HOME PATH TEXT: the file still holds TEXT where it was, or a backup under the state folder holds it
not_lost() {
  [[ -f "$1/$2" && "$(cat "$1/$2")" == "$3" ]] && return 0
  grep -rqxF -- "$3" "$1/.local/state/caelestia4" 2>/dev/null
}
# unchanged WHAT HOME BEFORE: the home folder is as the snapshot BEFORE has it
unchanged() {
  local now changes
  now=$(snapshot "$2")
  if [[ $now == "$3" ]]; then ok "$1"; return; fi
  changes=$(diff <(printf '%s\n' "$3") <(printf '%s\n' "$now") | grep '^[<>]' || true)
  bad "$1: $(wc -l <<<"$changes") lines of the list of its files differ, the first:"
  head -n 4 <<<"$changes" | cut -c1-160 | sed 's/^/    | /'
}
said() { grep -qF -- "$1" "$out"; }
# names_link LINK TARGET...: one line of what it said holds the link and where it leads (one of the TARGETs)
names_link() {
  local link=$1 t; shift
  for t in "$@"; do
    awk -v a="$link" -v b="$t" 'index($0, a) && index(substr($0, index($0, a) + length(a)), b) { found = 1 } END { exit !found }' "$out" && return 0
  done
  return 1
}
show() { sed 's/^/    | /' "$out" | tail -n "${1:-8}"; }

# ---------------------------------------------------------------- 0. the harness itself: a first install works
new_home
install_main "$home"
same "a first install on an empty home ends well" "$rc" 0
[[ $rc -eq 0 ]] || { show 25; echo "install-safe tests: FAILED (the installer doesn't run here, nothing else was tried)"; exit 1; }
check "with the shell in place" test -f "$home/.config/quickshell/ii/shell.qml"
check "and Hyprland's config" test -f "$home/.config/hypr/hyprland.lua"
check "and matugen's" test -f "$home/.config/matugen/config.toml"
same "and the native module" "$(cat "$home/.local/lib/qt6/qml/Caelestia4/qmldir" 2>/dev/null)" "build one"

# ---------------------------------------------------------------- 1. config folders that are links
# linked NAME LINK TARGET-FOLDER: a home whose ~/.config/LINK leads to ~/dotfiles/TARGET-FOLDER, with files of the
# person's own in it. The installer must not lose one, must stop before it changes anything, and must name the link
linked() {
  local name=$1 link=$2 target=$3 how=${4:-absolute} before
  new_home
  mkdir -p "$home/dotfiles/$target/custom" "$home/dotfiles/$target/deep/er" "$home/.config/$(dirname "$link")"
  echo "own top $name" >"$home/dotfiles/$target/mine.conf"
  echo "own deep $name" >"$home/dotfiles/$target/deep/er/mine.lua"
  echo "own custom $name" >"$home/dotfiles/$target/custom/mine.lua"
  if [[ $how == relative ]]; then
    ln -s "$(realpath --relative-to="$home/.config/$(dirname "$link")" "$home/dotfiles/$target")" "$home/.config/$link"
  else
    ln -s "$home/dotfiles/$target" "$home/.config/$link"
  fi
  before=$(snapshot "$home")
  install_main "$home"
  check "$name: the file at the top of the linked folder isn't lost" not_lost "$home" "dotfiles/$target/mine.conf" "own top $name"
  check "$name: nor the one further down" not_lost "$home" "dotfiles/$target/deep/er/mine.lua" "own deep $name"
  check "$name: nor the one in custom/" not_lost "$home" "dotfiles/$target/custom/mine.lua" "own custom $name"
  if [[ $rc -ne 0 ]]; then ok "$name: the installer stops"; else bad "$name: the installer went on (exit 0)"; show 4; fi
  unchanged "$name: and nothing in the home folder was changed" "$home" "$before"
  check "$name: the message names the link and where it leads" names_link "$home/.config/$link" "$home/dotfiles/$target" "$(readlink "$home/.config/$link")"
}
linked "hypr as a link" hypr hypr
linked "hypr as a relative link" hypr stow/hypr/.config/hypr relative
linked "quickshell/ii as a link" quickshell/ii ii
linked "matugen as a link" matugen matugen

# A link to a folder that is gone: the installer stopped half way, with the shell already replaced
new_home
mkdir -p "$home/.config"
ln -s "$home/dotfiles/gone" "$home/.config/hypr"
before=$(snapshot "$home")
install_main "$home"
if [[ $rc -ne 0 ]]; then ok "a link to nowhere: the installer stops"; else bad "a link to nowhere: the installer went on"; fi
unchanged "a link to nowhere: and nothing in the home folder was changed" "$home" "$before"
check "a link to nowhere: the message names the link and where it leads" names_link "$home/.config/hypr" "$home/dotfiles/gone"

# quickshell itself as the link: ii is a real folder behind it, which the backup copies whole. Nothing is lost either way
new_home
mkdir -p "$home/dotfiles/quickshell/ii" "$home/dotfiles/quickshell/other" "$home/.config"
echo "own shell file" >"$home/dotfiles/quickshell/ii/mine.qml"
echo "another shell" >"$home/dotfiles/quickshell/other/shell.qml"
ln -s "$home/dotfiles/quickshell" "$home/.config/quickshell"
install_main "$home"
check "quickshell as a link: the file in ii isn't lost" not_lost "$home" dotfiles/quickshell/ii/mine.qml "own shell file"
same "quickshell as a link: the other config behind it is untouched" "$(cat "$home/dotfiles/quickshell/other/shell.qml" 2>/dev/null)" "another shell"

new_home
mkdir -p "$home/.config"
ln -s "$home/dotfiles/gone" "$home/.config/quickshell"
before=$(snapshot "$home")
install_main "$home"
if [[ $rc -ne 0 ]]; then ok "quickshell as a link to nowhere: the installer stops"; else bad "quickshell as a link to nowhere: the installer went on"; fi
unchanged "quickshell as a link to nowhere: and nothing in the home folder was changed" "$home" "$before"

# A real hypr with links in it: custom/ is the person's and stays the link it is; any other is replaced, its files stay
new_home
mkdir -p "$home/dotfiles/custom" "$home/dotfiles/hyprland" "$home/.config/hypr"
echo "own custom file" >"$home/dotfiles/custom/mine.lua"
echo "own hyprland file" >"$home/dotfiles/hyprland/mine.lua"
echo "own hyprland.lua" >"$home/dotfiles/hyprland.lua"
ln -s "$home/dotfiles/custom" "$home/.config/hypr/custom"
ln -s "$home/dotfiles/hyprland" "$home/.config/hypr/hyprland"
ln -s "$home/dotfiles/hyprland.lua" "$home/.config/hypr/hyprland.lua"
install_main "$home"
same "links inside hypr: the installer runs" "$rc" 0
same "links inside hypr: custom is still the link" "$(readlink "$home/.config/hypr/custom")" "$home/dotfiles/custom"
same "links inside hypr: with the person's file behind it" "$(cat "$home/dotfiles/custom/mine.lua" 2>/dev/null)" "own custom file"
same "links inside hypr: the files behind a linked subfolder are untouched" "$(ls "$home/dotfiles/hyprland"; cat "$home/dotfiles/hyprland/mine.lua")" $'mine.lua\nown hyprland file'
same "links inside hypr: and so is the one behind a linked file" "$(cat "$home/dotfiles/hyprland.lua")" "own hyprland.lua"
check "links inside hypr: ours is in place" cmp -s "$repo/dots/.config/hypr/hyprland.lua" "$home/.config/hypr/hyprland.lua"

# custom as a link to a folder that is gone (a repository that moved, a disk that isn't mounted): stopped half way too
new_home
mkdir -p "$home/.config/hypr"
ln -s "$home/dotfiles/gone" "$home/.config/hypr/custom"
before=$(snapshot "$home")
install_main "$home"
if [[ $rc -ne 0 ]]; then ok "custom as a link to nowhere: the installer stops"; else bad "custom as a link to nowhere: the installer went on"; fi
unchanged "custom as a link to nowhere: and nothing in the home folder was changed" "$home" "$before"
check "custom as a link to nowhere: the message names the link and where it leads" names_link "$home/.config/hypr/custom" "$home/dotfiles/gone"

# custom as a file: into the backup, the folder in its place
new_home
mkdir -p "$home/.config/hypr"
echo "own file called custom" >"$home/.config/hypr/custom"
install_main "$home"
same "custom as a file: the installer runs" "$rc" 0
check "custom as a file: the folder is in place" test -f "$home/.config/hypr/custom/env.lua"
check "custom as a file: the file is in the backup" grep -rqxF "own file called custom" "$home/.local/state/caelestia4"

# A folder of that name further down is the person's as well
new_home
mkdir -p "$home/.config/hypr/hyprland/custom"
echo "own nested file" >"$home/.config/hypr/hyprland/custom/mine.lua"
install_main "$home"
same "a custom folder further down: the installer runs" "$rc" 0
same "a custom folder further down: it stays" "$(cat "$home/.config/hypr/hyprland/custom/mine.lua" 2>/dev/null)" "own nested file"

# The installer adds lines to custom/env.lua: behind a link (the folder's, or the file's own), the backup has it as it was
for how in folder file; do
  new_home
  mkdir -p "$home/dotfiles/custom" "$home/.config/hypr"
  echo "-- own env" >"$home/dotfiles/custom/env.lua"
  if [[ $how == folder ]]; then
    ln -s "$home/dotfiles/custom" "$home/.config/hypr/custom"
  else
    mkdir "$home/.config/hypr/custom"
    ln -s "$home/dotfiles/custom/env.lua" "$home/.config/hypr/custom/env.lua"
  fi
  install_main "$home"
  same "custom/env.lua behind a link ($how): the installer runs" "$rc" 0
  check "custom/env.lua behind a link ($how): it has our lines" grep -q QML_IMPORT_PATH "$home/dotfiles/custom/env.lua"
  rm -r "$home/dotfiles" # (so that a backup that is only the link can't pass)
  same "custom/env.lua behind a link ($how): the backup holds it as it was" "$(cat "$home"/.local/state/caelestia4/backup-*/.config/hypr/custom/env.lua 2>/dev/null)" "-- own env"
done

# Files of the person's own that are links: the lines of earlier versions are taken out of the file behind the link, and the
# link stays one. sed -i alone puts a new file in the link's place, and the dotfiles behind it get no more changes
new_home
portal=org.freedesktop.impl.portal
mkdir -p "$home/dotfiles" "$home/.config/hypr/custom" "$home/.config/uwsm/env-hyprland.d" "$home/.config/xdg-desktop-portal"
cat >"$home/dotfiles/env.lua" <<'LUA'
-- own env, first line
-- caelestia4: render on the GPU that drives the monitor (RTX 5090)
hl.env("AQ_DRM_DEVICES", "/dev/dri/card1")
-- own env, in between
-- caelestia4: render on the GPU that drives the monitor
hl.env("AQ_DRM_DEVICES", "/dev/dri/nvidia-dgpu")
-- own env, last line
LUA
echo "-- own general" >"$home/dotfiles/general.lua"
printf '# caelestia4: the share picker\nscreencopy {\n    custom_picker_binary = /own/picker\n}\n' >"$home/dotfiles/xdph.conf"
printf '# own portals\n[preferred]\n%s.FileChooser = kde\n' "$portal" >"$home/dotfiles/portals.conf"
echo 'export AQ_DRM_DEVICES=/dev/dri/own' >"$home/.config/uwsm/env-hyprland.d/caelestia4-local.sh"
cp "$home/dotfiles/env.lua" "$tmp/env-before.lua"
declare -A linked_files=([env.lua]=hypr/custom/env.lua [general.lua]=hypr/custom/general.lua [xdph.conf]=hypr/xdph.conf
  [portals.conf]=xdg-desktop-portal/hyprland-portals.conf)
for f in "${!linked_files[@]}"; do ln -s "$home/dotfiles/$f" "$home/.config/${linked_files[$f]}"; done
install_main "$home" STUB_KEYBOARD=de
same "linked files: the installer runs" "$rc" 0
for f in env.lua general.lua xdph.conf portals.conf; do
  same "linked files: ${linked_files[$f]} is still the link" "$(readlink "$home/.config/${linked_files[$f]}")" "$home/dotfiles/$f"
done
same "linked files: env.lua behind the link lost the two old settings and nothing else" \
  "$(grep -E 'own env|AQ_DRM_DEVICES|render on' "$home/dotfiles/env.lua")" $'-- own env, first line\n-- own env, in between\n-- own env, last line'
check "linked files: and has the line every install adds" grep -q QML_IMPORT_PATH "$home/dotfiles/env.lua"
check "linked files: general.lua behind the link has the keyboard" grep -q 'kb_layout = "de"' "$home/dotfiles/general.lua"
check "linked files: and the person's line" grep -qxF -- "-- own general" "$home/dotfiles/general.lua"
check "linked files: xdph.conf behind the link has the new option" grep -q allow_token_by_default "$home/dotfiles/xdph.conf"
check "linked files: the portals' file behind the link has the new file chooser" grep -qxF "$portal.FileChooser = wormhole;gtk" "$home/dotfiles/portals.conf"
check "linked files: the backup holds env.lua as it was" cmp -s "$tmp/env-before.lua" "$home"/.local/state/caelestia4/backup-*/.config/hypr/custom/env.lua

# custom/env.lua as a link that can't be written through: reported, and the rest is installed
new_home
mkdir -p "$home/.config/hypr/custom"
ln -s "$home/dotfiles/gone/env.lua" "$home/.config/hypr/custom/env.lua"
install_main "$home"
same "custom/env.lua as a link to nowhere: the installer runs" "$rc" 0
check "custom/env.lua as a link to nowhere: it says so" said "couldn't update $home/.config/hypr/custom/env.lua"
same "custom/env.lua as a link to nowhere: the backup has the link" "$(readlink "$home"/.local/state/caelestia4/backup-*/.config/hypr/custom/env.lua)" "$home/dotfiles/gone/env.lua"

# The portals' file as a link to one that can't be written, and without the newer pins: reported, and the rest is installed
new_home
mkdir -p "$home/.config/xdg-desktop-portal" "$home/store"
printf '# own portals\n[preferred]\n%s.FileChooser = kde\n' "$portal" >"$home/store/portals.conf"
ln -s "$home/store/portals.conf" "$home/.config/xdg-desktop-portal/hyprland-portals.conf"
chmod 444 "$home/store/portals.conf"; chmod 555 "$home/store"
install_main "$home"
chmod 755 "$home/store"
same "the portals' file locked behind a link: the installer runs" "$rc" 0
check "the portals' file locked behind a link: it says so" said "hyprland-portals.conf can't be written"
same "the portals' file locked behind a link: the file is as it was" "$(cat "$home/store/portals.conf")" "# own portals"$'\n'"[preferred]"$'\n'"$portal.FileChooser = kde"
check "the portals' file locked behind a link: what comes after it is installed" test -f "$home/.config/hyprland-mimeapps.list"

# ii linked to the clone's own folder (docs/install.md names it): nothing to replace, nothing to lose
new_home
mkdir -p "$home/.config/quickshell"
ln -s "$clone/dots/.config/quickshell/ii" "$home/.config/quickshell/ii"
before=$(snapshot "$clone/dots")
install_main "$home"
same "ii linked to the clone: the installer runs" "$rc" 0
same "ii linked to the clone: it is still the link" "$(readlink "$home/.config/quickshell/ii")" "$clone/dots/.config/quickshell/ii"
unchanged "ii linked to the clone: the clone's files are as they were" "$clone/dots" "$before"

# ~/.config as a whole as a link, and plain folders: installed, with what was replaced in the backup
new_home
mkdir -p "$home/dotfiles/config/hypr/custom" "$home/dotfiles/config/matugen"
echo "own hypr file" >"$home/dotfiles/config/hypr/mine.conf"
echo "own custom file" >"$home/dotfiles/config/hypr/custom/mine.lua"
echo "own matugen file" >"$home/dotfiles/config/matugen/mine.toml"
ln -s "$home/dotfiles/config" "$home/.config"
install_main "$home"
same "the whole .config as a link: the installer runs" "$rc" 0
check "the whole .config as a link: the shell is installed through it" test -f "$home/dotfiles/config/quickshell/ii/shell.qml"
check "the whole .config as a link: the replaced hypr file is in the backup" grep -rqxF "own hypr file" "$home/.local/state/caelestia4"
check "the whole .config as a link: and matugen's" grep -rqxF "own matugen file" "$home/.local/state/caelestia4"
same "the whole .config as a link: custom/ stays" "$(cat "$home/dotfiles/config/hypr/custom/mine.lua" 2>/dev/null)" "own custom file"

new_home
mkdir -p "$home/.config/hypr/custom" "$home/.config/quickshell/ii" "$home/.config/matugen"
echo "own hypr file" >"$home/.config/hypr/mine.conf"
echo "own custom file" >"$home/.config/hypr/custom/mine.lua"
echo "own shell file" >"$home/.config/quickshell/ii/mine.qml"
echo "own matugen file" >"$home/.config/matugen/mine.toml"
install_main "$home"
same "plain folders: the installer runs" "$rc" 0
check "plain folders: the files of before are gone from the live folders" test ! -e "$home/.config/hypr/mine.conf" -a ! -e "$home/.config/quickshell/ii/mine.qml" -a ! -e "$home/.config/matugen/mine.toml"
for text in "own hypr file" "own shell file" "own matugen file"; do
  check "plain folders: '$text' is in the backup" grep -rqxF "$text" "$home/.local/state/caelestia4"
done
same "plain folders: custom/ stays" "$(cat "$home/.config/hypr/custom/mine.lua" 2>/dev/null)" "own custom file"

# ---------------------------------------------------------------- 2. a native module that doesn't build
new_home
install_main "$home" STUB_NATIVE_FAILS=1
if [[ $rc -ne 0 ]]; then ok "first install, the native module doesn't build: the installer stops"; else bad "first install, the native module doesn't build: the installer went on (exit 0)"; show 4; fi
check "first install: no shell was copied" test ! -e "$home/.config/quickshell/ii"
check "first install: nor Hyprland's config" test ! -e "$home/.config/hypr"
check "first install: the message says what to run" said "tools/build-caelestia4-native.sh"

new_home
install_main "$home"
same "update: the version of before installs" "$rc" 0
echo "a file of the version of before" >"$home/.config/quickshell/ii/of-before.qml"
echo "hypr of before" >"$home/.config/hypr/of-before.conf"
install_main "$home" STUB_NATIVE_FAILS=1 STUB_BUILD=two C4_REBUILD_PLUGIN=1
if [[ $rc -ne 0 ]]; then ok "update, the native module doesn't build: the installer stops"; else bad "update, the native module doesn't build: the installer went on (exit 0)"; show 4; fi
same "update: the module of before stays" "$(cat "$home/.local/lib/qt6/qml/Caelestia4/qmldir" 2>/dev/null)" "build one"
same "update: and the plugin of before with it, though the new one built" "$(cat "$home/.local/lib/qt6/qml/Caelestia/qmldir" 2>/dev/null)" "build one"
same "update: the shell files of before stay" "$(cat "$home/.config/quickshell/ii/of-before.qml" 2>/dev/null)" "a file of the version of before"
same "update: and Hyprland's" "$(cat "$home/.config/hypr/of-before.conf" 2>/dev/null)" "hypr of before"
# The plugin is the one that fails: the same
install_main "$home" STUB_PLUGIN_FAILS=1 STUB_BUILD=two C4_REBUILD_PLUGIN=1
if [[ $rc -ne 0 ]]; then ok "update, the plugin doesn't build: the installer stops"; else bad "update, the plugin doesn't build: the installer went on (exit 0)"; fi
same "update, the plugin doesn't build: both modules of before stay" "$(cat "$home"/.local/lib/qt6/qml/Caelestia{,4}/qmldir 2>/dev/null)" $'build one\nbuild one'
same "update, the plugin doesn't build: and the shell files" "$(cat "$home/.config/quickshell/ii/of-before.qml" 2>/dev/null)" "a file of the version of before"
# ... and one that builds replaces both
install_main "$home" STUB_BUILD=two C4_REBUILD_PLUGIN=1
same "update, the module builds: the installer runs" "$rc" 0
same "update, the module builds: the new module" "$(cat "$home/.local/lib/qt6/qml/Caelestia4/qmldir" 2>/dev/null)" "build two"
check "update, the module builds: the shell is replaced" test ! -e "$home/.config/quickshell/ii/of-before.qml"

# ---------------------------------------------------------------- 3. the key store of browsers and Electron apps
stores_named() { grep -lsE '^[[:space:]]*--?password-store' "$1"/.config/*-flags.conf 2>/dev/null | sed 's|.*/||' | sort | tr '\n' ' '; }
# A wallet under another name, and a flags file of the person's own for one browser
new_home
mkdir -p "$home/.local/share/kwalletd" "$home/.config"
: >"$home/.local/share/kwalletd/work.kwl"
printf '%s\n' '--enable-features=Mine' >"$home/.config/brave-flags.conf"
install_main "$home"
same "a wallet called work.kwl: the installer runs" "$rc" 0
same "a wallet called work.kwl: no flags file names a key store" "$(stores_named "$home")" ""
same "a wallet called work.kwl: the person's flags file is as it was" "$(cat "$home/.config/brave-flags.conf")" "--enable-features=Mine"
# The default wallet, and the same flags file
new_home
mkdir -p "$home/.local/share/kwalletd" "$home/.config"
: >"$home/.local/share/kwalletd/kdewallet.kwl"
printf '%s\n' '--enable-features=Mine' >"$home/.config/brave-flags.conf"
install_main "$home"
same "kdewallet.kwl and a flags file: no flags file names a key store" "$(stores_named "$home")" ""
same "kdewallet.kwl and a flags file: it is as it was" "$(cat "$home/.config/brave-flags.conf")" "--enable-features=Mine"
# The default wallet alone
new_home
mkdir -p "$home/.local/share/kwalletd"
: >"$home/.local/share/kwalletd/kdewallet.kwl"
install_main "$home"
same "kdewallet.kwl alone: no flags file names a key store" "$(stores_named "$home")" ""
# No wallet: as before, also with a flags file that names none
new_home
mkdir -p "$home/.config"
printf '%s\n' '--enable-features=Mine' >"$home/.config/brave-flags.conf"
install_main "$home"
same "no wallet: the flags files name gnome-keyring" "$(stores_named "$home")" "brave-flags.conf brave-origin-flags.conf chrome-flags.conf chromium-flags.conf code-flags.conf thorium-flags.conf "
check "no wallet: the person's own line stays" grep -qxF -- '--enable-features=Mine' "$home/.config/brave-flags.conf"
check "no wallet: and the file of before is in the backup" grep -rqxF -- '--enable-features=Mine' "$home/.local/state/caelestia4"

# KWallet set to keep its entries in whatever keyring there is ([KSecretD] Enabled=false): no wallet file, the same rule,
# whether KDE's tool is there to read the setting or went with Plasma
ksecretd_case() { # ksecretd_case NAME WANTED-FILES VALUE-IN-THE-FILE [NAME=VALUE...]
  local name=$1 want=$2 value=$3; shift 3
  new_home
  mkdir -p "$home/.config"
  printf '[Wallet]\nEnabled=true\n\n[KSecretD]\nEnabled=%s\n\n[Other]\nEnabled=true\n' "$value" >"$home/.config/kwalletrc"
  install_main "$home" "$@"
  same "$name: the installer runs" "$rc" 0
  same "$name: the flags files that name a key store" "$(stores_named "$home")" "$want"
}
all_flags="brave-flags.conf brave-origin-flags.conf chrome-flags.conf chromium-flags.conf code-flags.conf thorium-flags.conf "
ksecretd_case "KWallet's entries in another keyring, no kreadconfig6" "" false
ksecretd_case "KWallet's entries in another keyring, by kreadconfig6" "" true STUB_KSECRETD=false
ksecretd_case "KWallet's own keyring on and no wallet" "$all_flags" true

# A flags file that leads to /dev/null (a way to switch it off) has no contents to keep, and is no reason to stop half way
new_home
mkdir -p "$home/.config"
ln -s /dev/null "$home/.config/brave-flags.conf"
install_main "$home"
same "a flags file linked to /dev/null: the installer runs" "$rc" 0
same "a flags file linked to /dev/null: it stays that link" "$(readlink "$home/.config/brave-flags.conf")" /dev/null
check "a flags file linked to /dev/null: what comes after it is installed" test -f "$home/.config/uwsm/env-hyprland"

# A flags file that is a link is written through it: the backup holds what it said, not the link
new_home
mkdir -p "$home/.config" "$home/dotfiles"
printf '%s\n' '--enable-features=Mine' >"$home/dotfiles/brave"
ln -s "$home/dotfiles/brave" "$home/.config/brave-flags.conf"
install_main "$home"
same "a linked flags file: the installer runs" "$rc" 0
same "a linked flags file: the backup holds its contents" "$(cat "$home"/.local/state/caelestia4/backup-*/.config/brave-flags.conf 2>/dev/null)" "--enable-features=Mine"
rm "$home/dotfiles/brave" # (so that a backup that is only the link can't pass)
check "a linked flags file: also once the linked file is gone" grep -qxF -- '--enable-features=Mine' "$home"/.local/state/caelestia4/backup-*/.config/brave-flags.conf

# ---------------------------------------------------------------- 4. ~/.config/uwsm/env-hyprland
# A small clone with a history: an earlier version of the file, then today's
shipped="$repo/dots/.config/uwsm/env-hyprland"
hist="$tmp/hist"
mkdir -p "$hist/tools" "$hist/dots/.config/quickshell/ii/scripts/caelestia4"
cp "$repo/tools/uwsm-setup.sh" "$repo/tools/lib-require-dot-config.sh" "$hist/tools/"
cp -a "$repo/dots-extra" "$hist/"
cp -a "$repo/dots/.config/uwsm" "$repo/dots/.config/systemd" "$repo/dots/.config/xdg-terminals.list" "$hist/dots/.config/"
cp "$repo/dots/.config/quickshell/ii/scripts/caelestia4/shell-guard.sh" "$hist/dots/.config/quickshell/ii/scripts/caelestia4/"
chmod -R u+w "$hist"
earlier=$'# caelestia4: an earlier version of this file\nexport CAELESTIA4_UWSM=1'
git_hist() { GIT_CEILING_DIRECTORIES="" git -C "$hist" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false -c init.defaultBranch=main "$@"; }
git_hist init -q
printf '%s\n' "$earlier" >"$hist/dots/.config/uwsm/env-hyprland"
git_hist add -A
git_hist commit -q -m "an earlier version"
cp "$shipped" "$hist/dots/.config/uwsm/env-hyprland"
git_hist commit -q -a -m "today's version"

# env_case NAME CLONE CONTENT|-: uwsm-setup.sh from CLONE on a home whose env-hyprland holds CONTENT (-: none)
env_case() {
  local name=$1 from=$2 content=$3
  new_home
  mkdir -p "$home/.config/uwsm"
  [[ $content == - ]] || printf '%s\n' "$content" >"$home/.config/uwsm/env-hyprland"
  run_in "$home" "$from/tools/uwsm-setup.sh" GIT_CEILING_DIRECTORIES=""
  same "$name: uwsm-setup.sh runs" "$rc" 0
  check "$name: today's file is in place" cmp -s "$shipped" "$home/.config/uwsm/env-hyprland"
}
# copies HOME CONTENT: how many files under the home folder, other than the live one, hold exactly CONTENT
copies() {
  local f count=0
  while IFS= read -r -d '' f; do
    [[ "$(cat "$f")" == "$2" ]] && count=$((count + 1))
  done < <(find "$1" -type f ! -path "$1/.config/uwsm/env-hyprland" -size -64k -print0)
  echo "$count"
}
backups() { find "$1/.local/state/caelestia4" -type f 2>/dev/null | wc -l; }

own=$'# my own session environment\nexport EDITOR=nvim\nexport MY_TOKEN_DIR="$HOME/keys"'
env_case "a file of the person's own" "$hist" "$own"
same "a file of the person's own: a copy of it is kept" "$(copies "$home" "$own")" 1
env_case "a file of the person's own, a clone without history" "$clone" "$own"
same "a file of the person's own, a clone without history: a copy of it is kept" "$(copies "$home" "$own")" 1
edited="$(cat "$shipped")"$'\nexport MY_OWN_LINE=1'
env_case "today's file with a line added" "$hist" "$edited"
same "today's file with a line added: a copy of it is kept" "$(copies "$home" "$edited")" 1
env_case "an earlier version of ours with a line added" "$hist" "$earlier"$'\nexport MY_OWN_LINE=1'
same "an earlier version of ours with a line added: a copy of it is kept" "$(copies "$home" "$earlier"$'\nexport MY_OWN_LINE=1')" 1
env_case "today's file" "$hist" "$(cat "$shipped")"
same "today's file: nothing is backed up" "$(backups "$home")" 0
env_case "an earlier version of ours" "$hist" "$earlier"
same "an earlier version of ours: nothing is backed up" "$(backups "$home")" 0
env_case "no file yet" "$hist" -
same "no file yet: nothing is backed up" "$(backups "$home")" 0

# From install-main.sh: into the same backup folder as the rest
new_home
mkdir -p "$home/.config/uwsm" "$home/.config/hypr"
printf '%s\n' "$own" >"$home/.config/uwsm/env-hyprland"
echo "own hypr file" >"$home/.config/hypr/mine.conf"
install_main "$home"
same "a whole install: one backup folder" "$(find "$home/.local/state/caelestia4" -maxdepth 1 -name 'backup-*' | wc -l)" 1
same "a whole install: env-hyprland is in it" "$(cat "$home"/.local/state/caelestia4/backup-*/.config/uwsm/env-hyprland 2>/dev/null)" "$own"

# ---------------------------------------------------------------- 5. which commit is installed
stamp_of() { printf '%s\n' "$1/.config/quickshell/ii/caelestia4-install.json"; }
field() { jq -r "$2" "$(stamp_of "$1")" 2>/dev/null || echo "(no file)"; }
# What scripts/caelestia4/shell-guard.sh takes for the version of the shell's folder: its own function, on that folder
fingerprint_fn=$(sed -n '/^fingerprint() {/,/^}$/p' "$repo/dots/.config/quickshell/ii/scripts/caelestia4/shell-guard.sh")
check "shell-guard.sh has a fingerprint function" test -n "$fingerprint_fn"
shell_fingerprint() { bash -c "names=(ii); $fingerprint_fn"$'\n''fingerprint "$1"' _ "$1/.config/quickshell/ii"; }
gitclone="$tmp/gitclone"
cp -a "$clone" "$gitclone"
rm -rf "$gitclone/build" # what the stand-in cmake left in the cases above; a real clone ignores that folder
when="2026-12-30T10:11:12+07:00"
git_clone() {
  GIT_CEILING_DIRECTORIES="" GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" git -C "$gitclone" -c user.name=test \
    -c user.email=test@example.invalid -c commit.gpgsign=false -c init.defaultBranch=main "$@"
}
git_clone init -q
git_clone add -A
git_clone commit -q -m "a version"
head=$(git_clone rev-parse HEAD)
install_git() { run_in "$1" "$gitclone/tools/install-main.sh" GIT_CEILING_DIRECTORIES=""; }

new_home
install_git "$home"
same "an install from a git clone ends well" "$rc" 0
same "installed commit: the file in the shell's folder names the clone's commit" "$(field "$home" .commit)" "$head"
same "installed commit: with that commit's date" "$(field "$home" .date)" "$when"
same "installed commit: and no local changes" "$(field "$home" .changed)" false
same "installed commit: the clone's own files are as they were" "$(git_clone status --porcelain -- dots tools)" ""
# The same commit once more: the file must not make a version that ran well look like a new one
first_print=$(shell_fingerprint "$home")
sleep 1.1
install_git "$home"
same "the same commit again: the file names it" "$(field "$home" .commit)" "$head"
same "the same commit again: the shell's folder has the fingerprint of before" "$(shell_fingerprint "$home")" "$first_print"
# A commit that changes no file of the shell: named, and still the version the guard knows
echo "more" >>"$gitclone/NOTES.md"
git_clone add -A
when="2026-12-31T10:11:12+07:00"
git_clone commit -q -m "only a note"
head=$(git_clone rev-parse HEAD)
install_git "$home"
same "a commit without a change to the shell: the file names it" "$(field "$home" .commit)" "$head"
same "a commit without a change to the shell: the folder has the fingerprint of before" "$(shell_fingerprint "$home")" "$first_print"

# A file of the shell changed in the clone and not committed: the commit alone would say too little
echo "// changed by hand" >>"$gitclone/dots/.config/quickshell/ii/shell.qml"
new_home
install_git "$home"
same "local changes: the commit is still named" "$(field "$home" .commit)" "$head"
same "local changes: and the file says so" "$(field "$home" .changed)" true
git_clone checkout -q -- dots/.config/quickshell/ii/shell.qml

# The person's git config: one that hides files git doesn't know, which are installed all the same
echo "// a file of their own" >"$gitclone/dots/.config/quickshell/ii/Mine.qml"
new_home
printf '[status]\n\tshowUntrackedFiles = no\n' >"$home/.gitconfig"
install_git "$home"
check "a file added to the clone: it is installed" test -s "$home/.config/quickshell/ii/Mine.qml"
same "a file added to the clone, git told to hide such files: the file says changed" "$(field "$home" .changed)" true
rm "$gitclone/dots/.config/quickshell/ii/Mine.qml"
# and one that shows each commit's signature, on a signed commit (the stand-in signs and finds every signature good)
cat >"$bin/stub-gpg" <<'SH'
#!/bin/sh
case "$*" in
  *--verify*) echo "gpg: Good signature from a stand-in" >&2; echo "[GNUPG:] GOODSIG 0 stand-in" ;;
  *) cat >/dev/null; printf -- '-----BEGIN PGP SIGNATURE-----\n\nstand-in\n-----END PGP SIGNATURE-----\n'; echo "[GNUPG:] SIG_CREATED " >&2 ;;
esac
SH
chmod +x "$bin/stub-gpg"
git_clone -c gpg.program="$bin/stub-gpg" -c user.signingkey=stand-in commit -q -S --allow-empty -m "signed"
head=$(git_clone rev-parse HEAD)
new_home
printf '[log]\n\tshowSignature = true\n[gpg]\n\tprogram = %s\n' "$bin/stub-gpg" >"$home/.gitconfig"
check "signatures shown: git puts more than the date out" \
  test "$(HOME="$home" GIT_CEILING_DIRECTORIES="" git -C "$gitclone" show -s --format=%cI HEAD 2>&1 | wc -l)" -gt 1
install_git "$home"
same "signatures shown: the commit is named" "$(field "$home" .commit)" "$head"
same "signatures shown: with its date alone" "$(field "$home" .date)" "$when"
check "signatures shown: no half-written file stays" test ! -e "$(stamp_of "$home").new"

# The shell's folder linked to the clone's own: the clone is what runs, and nothing is written into it
new_home
mkdir -p "$home/.config/quickshell"
ln -s "$gitclone/dots/.config/quickshell/ii" "$home/.config/quickshell/ii"
install_git "$home"
same "ii linked to a git clone: the installer runs" "$rc" 0
same "ii linked to a git clone: nothing is written into the clone's own files" "$(git_clone status --porcelain -- dots tools)" ""

# A clone without a commit, over an install that had one: no file is better than the old commit's
new_home
install_git "$home"
install_main "$home"
same "a clone without a commit: the installer runs" "$rc" 0
check "a clone without a commit: the file of the install before is gone" test ! -e "$(stamp_of "$home")"

[[ $fails -eq 0 ]] && echo "install-safe tests: OK" || echo "install-safe tests: FAILED ($fails)"
exit $((fails > 0))
