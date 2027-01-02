#!/usr/bin/env bash
# caelestia4: what is installed is said from what the installer wrote down, not from a guess. Made-up home folders,
# stand-ins for qs, hyprctl, journalctl, pacman, makepkg and sudo first on PATH; git and jq are the real ones.
#   1. Diagnostics (scripts/caelestia4/nexus-diagnostics.sh) name the product caelestia_4 and print the commit and date
#      of caelestia4-install.json in the shell's own folder (tools/install-main.sh writes it; tools/tests/install-safe
#      checks that). Not the clone's git: the clone can be ahead of what is installed (a pull without an install), or
#      behind it (the return to the last good version). Local changes are named; without the file, or with one that
#      isn't what the installer writes, it says "not recorded" and shows no commit. A line says what the shell is based
#      on, another where to report a problem, which is the address the README gives.
#   2. The return to the last good version (scripts/caelestia4/shell-guard.sh restore) brings that version's file back
#      with it. This holds as long as the file is inside the shell's folder, so it passes before the file exists too.
#      The file says nothing about whether a version starts: after an update that changed no file of the shell, one that
#      ran well is still known as good.
#   3. install.sh's build_install (taken out of the script and run alone) writes the name of a package it installs to
#      ~/.local/state/caelestia4/packages-installed only when the package was not there before: docs/install.md's undo
#      removes that list, and a package the person had before must never be on it. Once per name; nothing in a dry run
#      or when the install fails; nothing is missing when the installer is killed right after pacman. The undo is run as
#      docs/install.md gives it: it takes the list away too, or a later undo would remove what another setup installed
#      under these names since.
# Usage: tools/tests/install-stamp/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
src="$repo/dots/.config/quickshell/ii"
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
for c in jq git; do
  command -v "$c" >/dev/null || { echo "FAIL: $c is not installed"; echo "install-stamp tests: FAILED"; exit 1; }
done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CEILING_DIRECTORIES="$tmp" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

installed="0123456789abcdef0123456789abcdef01234567"
stamp() { printf '{"commit": "%s", "date": "2026-12-30T10:11:12+07:00", "changed": %s}\n' "$installed" "${1:-false}"; }

# ---------------------------------------------------------------- 1. diagnostics
bin="$tmp/bin"
mkdir -p "$bin"
printf '#!/bin/sh\ncase "$1" in --version) echo "quickshell 0.0.0-test" ;; log) echo "a log line" ;; esac\n' >"$bin/qs"
printf '#!/bin/sh\n[ "$1 $2" = "version -j" ] && echo %s\n' "'{\"tag\":\"v0.0.0\",\"commit\":\"fedcba9876543\",\"branch\":\"main\"}'" >"$bin/hyprctl"
printf '#!/bin/sh\nexit 1\n' >"$bin/journalctl"
chmod +x "$bin"/*
# The clone the installer named, one commit further than what is installed
clone="$tmp/clone"
git init -q -b main "$clone"
echo later >"$clone/file"
git -C "$clone" add -A
git -C "$clone" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false commit -q -m "pulled, not installed"
ahead=$(git -C "$clone" rev-parse HEAD)

n=0
# diagnostics STAMP-TEXT|-: the script's output, from a copy of the shell's scripts in a home of its own, in $out
diagnostics() {
  n=$((n + 1))
  local home="$tmp/home$n" ii
  ii="$home/.config/quickshell/ii"
  mkdir -p "$ii/scripts/caelestia4" "$ii/modules/caelestia/nexus/registry" "$home/.config/caelestia4" "$home/.config/caelestia" "$home/.config/illogical-impulse"
  cp "$src/scripts/caelestia4/nexus-export.sh" "$src/scripts/caelestia4/nexus-diagnostics.sh" "$ii/scripts/caelestia4/"
  cp "$src/modules/caelestia/nexus/registry/E4Defaults.js" "$ii/modules/caelestia/nexus/registry/"
  echo '{}' | tee "$home/.config/caelestia/shell.json" >"$home/.config/illogical-impulse/config.json"
  printf '%s\n' "$clone" >"$home/.config/caelestia4/repo"
  [[ $1 == - ]] || printf '%s\n' "$1" >"$ii/caelestia4-install.json"
  out="$tmp/diag$n.txt"
  env -i PATH="$bin:$PATH" HOME="$home" XDG_CONFIG_HOME="$home/.config" LC_ALL=C GIT_CEILING_DIRECTORIES="$tmp" \
    NEXUS_SHELL_PID=1 bash "$ii/scripts/caelestia4/nexus-diagnostics.sh" "$out" >/dev/null 2>"$tmp/diag.err" || true
  [[ -s $out ]] || { bad "diagnostics: nothing was written: $(head -c 300 "$tmp/diag.err")"; : >"$out"; }
}
# The line that names the product's version
version_line() { grep -m1 -E '^caelestia_4:' "$out" || true; }

diagnostics "$(stamp)"
line=$(version_line)
check "diagnostics: a line names the product caelestia_4" test -n "$line"
check "diagnostics: it gives the installed commit" grep -qF "${installed:0:12}" <<<"$line"
check "diagnostics: and its date" grep -qF "2026-12-30" <<<"$line"
check "diagnostics: no local changes are claimed" bash -c '! grep -qi "changes" <<<"$1"' _ "$line"
check "diagnostics: the clone's newer commit is nowhere in the version lines" \
  bash -c '! sed -n "/^== Versions/,/^$/p" "$1" | grep -qF "$2"' _ "$out" "${ahead:0:7}"
check "diagnostics: a line says what the shell is based on (Caelestia, end-4, end4-pC)" \
  bash -c 'l=$(grep -m1 -i "^based on" "$1") && grep -q "Caelestia" <<<"$l" && grep -q "end-4" <<<"$l" && grep -q "end4-pC" <<<"$l"' _ "$out"
# (the address of the repo as the README links it, with /issues)
address=$(grep -oE 'https://github\.com/[A-Za-z0-9_.-]+/caelestia_4' "$repo/README.md" | head -1)
check "the README links the repository" test -n "$address"
check "diagnostics: a line says where to report a problem, the README's repository" grep -qF "${address:-no address}/issues" "$out"

diagnostics "$(stamp true)"
line=$(version_line)
check "local changes: the commit is given" grep -qF "${installed:0:12}" <<<"$line"
check "local changes: and the line says so" grep -qi "local changes" <<<"$line"

diagnostics -
line=$(version_line)
check "no file: the line says not recorded" grep -qi "not recorded" <<<"$line"
check "no file: and the clone's commit is not given for the installed one" \
  bash -c '! sed -n "/^== Versions/,/^$/p" "$1" | grep -qF "$2"' _ "$out" "${ahead:0:7}"

for garbled in 'not json at all' '{"commit": "zzzz-not-a-commit", "date": "2026-12-30T10:11:12+07:00", "changed": false}' '["0123456789abcdef0123456789abcdef01234567"]'; do
  diagnostics "$garbled"
  line=$(version_line)
  check "a file that isn't the installer's (${garbled:0:18}...): not recorded" grep -qi "not recorded" <<<"$line"
  check "a file that isn't the installer's (${garbled:0:18}...): nothing of it is printed" \
    bash -c '! grep -qE "zzzz-not-a-commit|not json at all" "$1"' _ "$out"
done

# ---------------------------------------------------------------- 2. the return to the last good version
cat >"$bin/pacman" <<'SH'
#!/bin/sh
[ "$*" = "-Q qt6-base" ] && echo "qt6-base 6.10.1-2"
exit 0
SH
cat >"$bin/systemctl" <<'SH'
#!/bin/sh
case "$*" in
  "--user show -p MainPID --value caelestia4-shell.service") echo 4242 ;;
  *) exit 98 ;;
esac
SH
chmod +x "$bin"/*
home="$tmp/guard home"
ii="$home/.config/quickshell/ii" qml="$home/.local/lib/qt6/qml"
mkdir -p "$home/run"
guard() { env -i PATH="$bin:$PATH" LANG=C.UTF-8 HOME="$home" XDG_RUNTIME_DIR="$home/run" bash "$src/scripts/caelestia4/shell-guard.sh" "$@" >>"$home/out" 2>&1; }
put_version() { # put_version NAME COMMIT: as an install does it, all three folders
  rm -rf "$ii" "$qml/Caelestia" "$qml/Caelestia4"
  mkdir -p "$ii/scripts/caelestia4" "$qml/Caelestia" "$qml/Caelestia4"
  echo "ShellRoot {} // $1" >"$ii/shell.qml"
  cp "$src/scripts/caelestia4/tr.sh" "$ii/scripts/caelestia4/"
  printf '{"commit": "%s", "date": "2026-12-30T10:11:12+07:00", "changed": false}\n' "$2" >"$ii/caelestia4-install.json"
  echo '{"qt": "6.10.0"}' | tee "$qml/Caelestia/caelestia4-build.json" >"$qml/Caelestia4/caelestia4-build.json"
  echo "$1" | tee "$qml/Caelestia/lib" >"$qml/Caelestia4/qmldir"
}
put_version A "$installed"
guard begin
guard good 4242
check "the return: version A is kept as the good one" test -s "$home/.local/state/caelestia4/shell-guard/good/ii/caelestia4-install.json"
# An update that changed only docs or tools: the same shell, another commit and time in the file
printf '{"commit": "%s", "date": "2026-12-31T10:11:12+07:00", "changed": false}\n' "$ahead" >"$ii/caelestia4-install.json"
: >"$home/out"
guard begin
guard status
check "an update that changes no file of the shell: the version that ran well is still known as good" grep -q ' version=good ' "$home/out"
echo "// one more line" >>"$ii/shell.qml"
: >"$home/out"
guard status
check "an update that does change one: a new version" grep -q ' version=new ' "$home/out"
put_version B "${ahead}"
same "the return: version B is installed over it" "$(jq -r .commit "$ii/caelestia4-install.json")" "$ahead"
rc=0; guard restore || rc=$?
same "the return: restore ends well" "$rc" 0
same "the return: the shell is version A again" "$(cat "$ii/shell.qml" 2>/dev/null)" "ShellRoot {} // A"
same "the return: and the file names version A's commit" "$(jq -r .commit "$ii/caelestia4-install.json" 2>/dev/null)" "$installed"

# ---------------------------------------------------------------- 3. the packages the installer installed new
fn="$tmp/fn.sh"
{
  grep -m1 -E '^STATE=' "$repo/install.sh" || true
  grep -m1 -E '^PKG_RECORD=' "$repo/install.sh" || true
  sed -n '/^build_install() {/,/^}$/p' "$repo/install.sh"
} >"$fn"
check "install.sh has build_install" grep -q '^build_install() {' "$fn"
check "install.sh names the list it keeps (PKG_RECORD, under the state folder)" grep -qE '^PKG_RECORD="\$STATE/caelestia4/packages-installed"' "$fn"
# pacman: what is installed is a folder of files, NAME holding its version. makepkg makes the package file it names
cat >"$bin/pacman" <<'SH'
#!/bin/bash
case "$1" in
  -Q) [[ -f "$STUB_DB/$2" ]] && echo "$2 $(cat "$STUB_DB/$2")" ;;
  -U)
    [[ -z ${STUB_U_FAILS:-} ]] || exit 1
    for f in "$@"; do
      [[ $f == *.pkg.tar.zst ]] || continue
      b=$(basename "$f"); b=${b%-x86_64.pkg.tar.zst}
      name=${b%-*-*}; echo "${b#"$name"-}" >"$STUB_DB/$name"
    done
    [[ -z ${STUB_U_KILLS:-} ]] || kill -KILL "$PPID" ;;
  -Rs)
    shift
    for name in "$@"; do [[ -f "$STUB_DB/$name" ]] || { echo "error: target not found: $name" >&2; exit 1; }; done
    for name in "$@"; do rm "$STUB_DB/$name"; done ;;
  -D) exit 0 ;;
  *) exit 98 ;;
esac
SH
cat >"$bin/makepkg" <<'SH'
#!/bin/bash
name=$(basename "$PWD")
case "$1" in
  --packagelist) echo "$PWD/$name-2-1-x86_64.pkg.tar.zst" ;;
  *) : >"$PWD/$name-2-1-x86_64.pkg.tar.zst" ;;
esac
SH
printf '#!/bin/sh\nexec "$@"\n' >"$bin/sudo"
chmod +x "$bin"/*
pk_home="$tmp/pk home"
db="$tmp/db"
mkdir -p "$pk_home" "$db" "$tmp/pkgs"
record="$pk_home/.local/state/caelestia4/packages-installed"
# build NAME [VAR=value...]: build_install on the package folder NAME, as install.sh's step 6 calls it
build() {
  local name=$1; shift
  mkdir -p "$tmp/pkgs/$name"
  env -i PATH="$bin:$PATH" HOME="$pk_home" LANG=C STUB_DB="$db" FN="$fn" DIR="$tmp/pkgs/$name" "$@" bash -c '
    set -uo pipefail
    REBUILD=false QT_REBUILD=false QT_LINKED=() NOCONFIRM=() ASK=() LOG=/dev/null
    DRY=${DRY:-false}
    pkgname_of() { basename "$1"; }
    pkgver_of() { echo 2-1; }
    say() { :; }; warn() { :; }
    run() { $DRY && return 0; "$@"; }
    trap "" EXIT # (so that this shell stays, and is the one pacman was called by)
    source "$FN"
    build_install "$DIR"' >"$tmp/build.out" 2>&1
}
listed() { # how often the name is on the list; 0 without a list
  local count=0
  [[ ! -f $record ]] || count=$(grep -cxF -- "$1" "$record" || true)
  echo "${count:-0}"
}

echo 1-1 >"$db/illogical-impulse-before" # end-4's own install put it there
build caelestia4-new || true
same "a package that was not there is installed" "$(cat "$db/caelestia4-new" 2>/dev/null)" "2-1"
same "a package that was not there is on the list" "$(listed caelestia4-new)" 1
build illogical-impulse-before || true
same "a package the person had before is updated" "$(cat "$db/illogical-impulse-before" 2>/dev/null)" "2-1"
same "a package the person had before is not on the list" "$(listed illogical-impulse-before)" 0
build caelestia4-new || true
same "the same package again: on the list once" "$(listed caelestia4-new)" 1
build caelestia4-dry DRY=true || true
same "a dry run puts nothing on the list" "$(listed caelestia4-dry)" 0
build caelestia4-fails STUB_U_FAILS=1 || true
same "a package whose install fails is not on the list" "$(listed caelestia4-fails)" 0
same "a package whose install fails: the others stay on it" "$(listed caelestia4-new)" 1
rm "$db/caelestia4-new" # removed by hand, without the list
build caelestia4-new || true
same "a listed package, removed by hand and installed again: on the list once" "$(listed caelestia4-new)" 1
build caelestia4-killed STUB_U_KILLS=1 || true
check "the installer killed right after pacman: the package is there" test -s "$db/caelestia4-killed"
build caelestia4-killed || true
same "the installer killed right after pacman: and on the list" "$(listed caelestia4-killed)" 1

# The undo as the docs give it
undo=$(grep -oE '`sudo pacman -Rs \$\(cat ~/\.local/state/caelestia4/packages-installed\)[^`]*`' "$repo/docs/install.md" | tr -d '`' || true)
check "docs/install.md gives the undo as one command" test "$(wc -l <<<"$undo")" -eq 1 -a -n "$undo"
undo() { env -i PATH="$bin:$PATH" HOME="$pk_home" LANG=C STUB_DB="$db" bash -c "$undo" >"$tmp/undo.out" 2>&1; }
mv "$db/caelestia4-killed" "$tmp/aside"
rc=0; undo || rc=$?
check "the undo, with a listed name that is gone: it fails, and the list stays" test "$rc" -ne 0 -a -s "$record"
mv "$tmp/aside" "$db/caelestia4-killed"
rc=0; undo || rc=$?
same "the undo ends well" "$rc" 0
same "the undo: what was there before stays, and nothing else" "$(ls "$db")" "illogical-impulse-before"
echo 1-1 >"$db/caelestia4-new" # another setup's package of the same name
build caelestia4-new || true
same "after the undo, another setup's package of a name that was listed: updated, and not on the list" \
  "$(cat "$db/caelestia4-new") $(listed caelestia4-new)" "2-1 0"

[[ $fails -eq 0 ]] && echo "install-stamp tests: OK" || echo "install-stamp tests: FAILED ($fails)"
exit $((fails > 0))
