#!/usr/bin/env bash
# Tests for tools/aur-update/aur-update.sh (run as root by caelestia4-aur-update.service) and tools/aur-update-service.sh
# (which installs it), in a temporary directory: stub pacman, pacman-conf, vercmp, makepkg, git, gpg and setpriv on PATH log
# what would run, a local HTTP server answers as the AUR's RPC, and the service tool writes under C4_AUR_ROOT. Nothing
# is installed, built, fetched or run as root. Checked:
#   - what is updated comes from pacman and the AUR alone: ours (caelestia4-*, illogical-impulse-*), IgnorePkg and
#     up-to-date packages are left; a name from the RPC that isn't a package name is never used;
#   - each build runs as the build account (setpriv: no PAM session); missing build dependencies come from the repos as
#     dependencies and go again, only this architecture's and only the base's (not a split package's own); one only the
#     AUR has, or a newer version of an installed repo package, leaves that base for next time (exit 2); a base needing
#     another one of the same run comes after it; only the installed packages of a split base are installed, from
#     root's copy, never a -debug one or a file outside the build folder (exit 1);
#   - the service tool (run as it is, so it must be executable): the polkit rule names the account, the unit, "start"
#     and "stop" only; a name that isn't a plain account is refused; status says on, outdated (the script or the tool
#     changed), other (another account's) and off; disable removes everything.
# Usage: tools/tests/aur-update/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
srv=""
trap '[[ -n $srv ]] && kill "$srv" 2>/dev/null; rm -rf "$tmp"' EXIT

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

bin=$tmp/bin
mkdir -p "$bin" "$tmp/www/rpc/v5" "$tmp/home"
log=$tmp/calls.log

# ---- stubs. pacman: STUB_FOREIGN (name ver lines), STUB_INSTALLED (names), STUB_REPO (names the repos have),
# STUB_DEPS_MISSING (what -T says is missing)
cat >"$bin/pacman" <<'SH'
#!/usr/bin/env bash
echo "pacman $*" >>"$STUB_LOG"
case $1 in
  -Qm) printf '%s\n' "$STUB_FOREIGN" ;;
  -Qq) [[ $# -gt 1 ]] && { shift; [[ $1 == -- ]] && shift; grep -qxF "$1" "$STUB_STATE"; exit; }; cat "$STUB_STATE" ;;
  -Qqdt) grep -xF -f "$STUB_DIR/asdeps" "$STUB_STATE" 2>/dev/null || true ;;
  -T) shift; [[ $1 == -- ]] && shift
      # (a versioned dependency on a name in STUB_OLD is missing until that name was installed with -U)
      for d in "$@"; do n=${d%%[<>=]*}
        if ! grep -qxF "$n" "$STUB_STATE"; then echo "$d"
        elif [[ $d != "$n" && " ${STUB_OLD:-} " == *" $n "* ]] && ! grep -qxF "$n" "$STUB_DIR/upgraded" 2>/dev/null; then echo "$d"; fi
      done ;;
  -Sp) d=${!#}; n=${d%%[<>=]*}; grep -qxF "$n" <(tr ' ' '\n' <<<"$STUB_REPO") && echo "$n" ;;
  -S) for a in "$@"; do [[ $a == -* || $a == -S ]] || { echo "$a" >>"$STUB_STATE"; echo "$a" >>"$STUB_DIR/asdeps"; }; done ;;
  -Qpq) f=${!#}; f=${f##*/}; echo "${f%%-[0-9]*}" ;;
  -U) for a in "$@"; do [[ $a == -* || $a == -U ]] || { f=${a##*/}; echo "${f%%-[0-9]*}" >>"$STUB_DIR/upgraded"; }; done ;;
  -Rns) for a in "$@"; do [[ $a == -* ]] || sed -i "/^$a\$/d" "$STUB_STATE"; done ;;
esac
SH
cat >"$bin/pacman-conf" <<'SH'
#!/usr/bin/env bash
[[ $1 == IgnorePkg ]] && tr ' ' '\n' <<<"$STUB_IGNORE" | sed '/^$/d'
SH
# setpriv --reuid=USER ... -- CMD...: logs the user, runs CMD as this test's account
cat >"$bin/setpriv" <<'SH'
#!/usr/bin/env bash
echo "setpriv ${1#--reuid=}" >>"$STUB_LOG"
while [[ $1 != -- ]]; do shift; done
shift
exec "$@"
SH
# vercmp (pacman's; not on CI's Ubuntu): enough of it for these versions
cat >"$bin/vercmp" <<'SH'
#!/usr/bin/env bash
[[ $1 == "$2" ]] && { echo 0; exit; }
[[ $(printf '%s\n' "$1" "$2" | sort -V | head -1) == "$1" ]] && echo -1 || echo 1
SH
cat >"$bin/gpgconf" <<'SH'
#!/usr/bin/env bash
exit 0
SH
# git clone URL DIR / git -C DIR ...: a folder with the base's name in it
cat >"$bin/git" <<'SH'
#!/usr/bin/env bash
echo "git $*" >>"$STUB_LOG"
[[ $1 == clone ]] && { d=${!#}; mkdir -p "$d/.git"; basename "${@: -2:1}" .git >"$d/BASE"; }
exit 0
SH
# makepkg: .SRCINFO from STUB_SRCINFO_<base>; builds <name>-1-1-x86_64.pkg.tar.zst for each of STUB_SPLIT_<base> and
# a -debug one; --packagelist lists them (and STUB_OUTSIDE, a file elsewhere)
cat >"$bin/makepkg" <<'SH'
#!/usr/bin/env bash
base=$(cat BASE)
echo "makepkg $* ($base, PKGDEST=$PKGDEST)" >>"$STUB_LOG"
v=STUB_SRCINFO_${base//-/_}; s=STUB_SPLIT_${base//-/_}
case $1 in
  --printsrcinfo) printf '%b\n' "${!v}" ;;
  --packagelist) for n in ${!s} "$base-debug"; do echo "$PKGDEST/$n-1-1-x86_64.pkg.tar.zst"; done
                 [[ -n ${STUB_OUTSIDE:-} ]] && echo "$STUB_OUTSIDE" ; true ;;
  -f) for n in ${!s} "$base-debug"; do : >"$PKGDEST/$n-1-1-x86_64.pkg.tar.zst"; done ;;
esac
SH
cat >"$bin/gpg" <<'SH'
#!/usr/bin/env bash
echo "gpg $*" >>"$STUB_LOG"
[[ $* == *--list-keys* ]] && exit 2
exit 0
SH
# (The build steps run under env -i, as in the service: the stubs read their settings from this file, not the environment)
stubenv=$tmp/stubenv
sed -i "2i . '$stubenv'" "$bin"/*
chmod +x "$bin"/*

# The AUR's RPC: a static answer (the query string is ignored by the server)
# (port 0: the server takes a free one itself and says which, so no other test can get it in between)
(cd "$tmp/www" && exec python3 -u -m http.server 0 --bind 127.0.0.1 >"$tmp/server.log" 2>&1) &
srv=$!
port=""
for _ in $(seq 200); do
  port=$(sed -n 's/^Serving HTTP on .* port \([0-9]*\) .*/\1/p' "$tmp/server.log")
  [[ -z $port ]] || break
  sleep 0.1
done
[[ -n $port ]] || { echo "FAIL: the stand-in AUR server did not start"; cat "$tmp/server.log"; exit 1; }

rpc() { printf '{"type":"multiinfo","results":[%s]}' "$1" >"$tmp/www/rpc/v5/info"; }
pkg() { printf '{"Name":"%s","PackageBase":"%s","Version":"%s"}' "$1" "$2" "$3"; }

run() {
  : >"$log"
  rm -rf "${tmp:?}/home" "${tmp:?}/stubdir"
  mkdir -p "$tmp/home" "$tmp/stubdir"
  : >"$tmp/stubdir/asdeps"
  tr ' ' '\n' <<<"$STATE" >"$tmp/stubdir/state"
  { printf 'export STUB_LOG=%q STUB_DIR=%q STUB_STATE=%q\n' "$log" "$tmp/stubdir" "$tmp/stubdir/state"
    for a in "$@"; do printf 'export %q\n' "$a"; done; } >"$stubenv"
  set +e
  env PATH="$bin:/usr/bin:/bin" C4_AUR_LOG="$tmp/aur.log" \
    C4_AUR_TEST=1 C4_AUR_BUILDER="$(id -un)" C4_AUR_HOME="$tmp/home" C4_AUR_URL="http://127.0.0.1:$port" \
    C4_AUR_LOCK="$tmp/lock" C4_AUR_PATH="$bin:/usr/bin:/bin" bash "$repo/tools/aur-update/aur-update.sh" >/dev/null 2>&1
  rc=$?
  out=$(cat "$tmp/aur.log")
  set -e
}

# ---- 1. one to update (a split base, a missing build dependency from the repos), one needing an AUR package, ours,
# an ignored one, an up-to-date one, and a name from the RPC that isn't a package name
rpc "$(pkg foo foo-base 2.0-1),$(pkg needy needy 3.0-1),$(pkg same same 1.0-1),$(pkg ign ign 9.0-1),$(pkg '../evil' '../evil' 9.0-1)"
STATE="foo needy same ign caelestia4-quickshell glibc"
run STUB_FOREIGN=$'foo 1.0-1\nneedy 1.0-1\nsame 1.0-1\nign 1.0-1\ncaelestia4-quickshell 0.3.2-4\n../evil 1.0-1' \
  STUB_IGNORE="ign" STUB_REPO="cmake" \
  STUB_SRCINFO_foo_base='pkgbase = foo-base\n\tmakedepends = cmake>=3\n\tdepends = glibc\n\tdepends_aarch64 = armonly\n\tvalidpgpkeys = ABCDEF0123456789ABCDEF0123456789ABCDEF01\npkgname = foo\npkgname = foo-extra\n\tdepends = foo=2.0-1' \
  STUB_SPLIT_foo_base="foo foo-extra" \
  STUB_SRCINFO_needy='pkgbase = needy\n\tdepends = libaur-only\npkgname = needy' STUB_SPLIT_needy="needy"

[[ $rc -eq 2 ]] && ok "exit 2 when something is left for next time" || bad "exit $rc, not 2 (output: $out)"
grep -qE 'pacman -U --noconfirm -- [^ ]+/foo-1-1-x86_64.pkg.tar.zst$' "$log" &&
  ok "the installed package of the split base is installed, alone" || bad "foo wasn't installed alone: $(grep 'pacman -U' "$log")"
grep 'pacman -U' "$log" | grep -E 'foo-extra|debug' >/dev/null && bad "foo-extra or a -debug package was installed" || ok "not the uninstalled half of the split, nor -debug"
grep -q 'pacman -S --asdeps --needed --noconfirm -- cmake>=3' "$log" && ok "the missing build dependency comes from the repos, as a dependency" \
  || bad "cmake wasn't installed as a dependency"
grep -q 'pacman -Rns --noconfirm -- cmake' "$log" && ok "and is removed after the build" || bad "cmake wasn't removed again"
grep -q 'makepkg -f -c --noconfirm --noprogressbar (foo-base' "$log" && ok "built with makepkg, no -s (no sudo)" || bad "makepkg -f -c didn't run"
grep -E '^setpriv ' "$log" | grep -v "^setpriv $(id -un)$" >/dev/null && bad "something ran as another account" || ok "every build step runs as the build account"
grep -q '^setpriv ' "$log" && ok "through setpriv (no PAM session)" || bad "setpriv not used"
grep -qE 'armonly|foo=2.0' "$log" && bad "another architecture's or a split package's own dependency was asked for" || ok "only this architecture's and the base's dependencies"
grep 'pacman -U' "$log" | grep '/home/build/' >/dev/null && bad "installed from the build account's folder" || ok "installed from root's copy"
grep -q 'PKGDEST=.*/home/build/foo-base)' "$log" && ok "packages land in the build folder" || bad "PKGDEST isn't the build folder"
grep -q 'gpg --batch --keyserver .* --recv-keys ABCDEF0123456789ABCDEF0123456789ABCDEF01' "$log" && ok "its signing key is fetched" || bad "validpgpkeys not fetched"
grep -q 'pacman -U' <(grep -n needy "$log") && bad "needy (an AUR dependency) was installed" || ok "a package needing an AUR package isn't built"
grep -q 'Left for next time, or yay by hand: needy' <<<"$out" && ok "and the log says so" || bad "the summary doesn't name needy"
grep -qE 'git clone .*(same|ign|caelestia4|evil)' "$log" && bad "up-to-date, ignored, ours or a bad name was fetched" || ok "up to date, IgnorePkg, ours and a bad name are left"
grep -q 'git clone --quiet http://127.0.0.1:[0-9]*/foo-base.git' "$log" && ok "cloned from the AUR by package base" || bad "not cloned by base"

# ---- 2. a package list naming a file outside the build folder: not installed
rpc "$(pkg foo foo 2.0-1)"
STATE="foo"
run STUB_FOREIGN="foo 1.0-1" STUB_IGNORE="" STUB_REPO="" STUB_SRCINFO_foo='pkgbase = foo\npkgname = foo' STUB_SPLIT_foo="" \
  STUB_OUTSIDE="/tmp/elsewhere/foo-1-1-x86_64.pkg.tar.zst"
grep -q 'pacman -U' "$log" && bad "a file outside the build folder was installed" || ok "a file outside the build folder isn't installed"
[[ $rc -eq 1 ]] && ok "that counts as a failure" || bad "exit $rc"

# ---- 2b. a base needing a newer version of another base of this run: built after it, in a second pass
rpc "$(pkg app app 2.0-1),$(pkg libx libx 2.0-1)"
STATE="app libx"
run STUB_FOREIGN=$'app 1.0-1\nlibx 1.0-1' STUB_IGNORE="" STUB_REPO="" STUB_OLD="libx" \
  STUB_SRCINFO_app='pkgbase = app\n\tdepends = libx>=2\npkgname = app' STUB_SPLIT_app="app" \
  STUB_SRCINFO_libx='pkgbase = libx\npkgname = libx' STUB_SPLIT_libx="libx"
[[ $rc -eq 0 ]] && ok "dependency order: both updated, exit 0" || bad "dependency order: exit $rc ($out)"
a=$(grep -n 'pacman -U .*/app-1' "$log" | cut -d: -f1 | sed -n 1p); l=$(grep -n 'pacman -U .*/libx-1' "$log" | cut -d: -f1 | sed -n 1p)
[[ -n $a && -n $l && $l -lt $a ]] && ok "libx installed before app" || bad "order: libx at ${l:-none}, app at ${a:-none}"

# ---- 2c. a dependency newer than the installed repo package: not upgraded behind the system's back, left
rpc "$(pkg tool tool 2.0-1)"
STATE="tool cmake"
run STUB_FOREIGN="tool 1.0-1" STUB_IGNORE="" STUB_REPO="cmake" STUB_OLD="cmake" \
  STUB_SRCINFO_tool='pkgbase = tool\n\tmakedepends = cmake>=99\npkgname = tool' STUB_SPLIT_tool="tool"
[[ $rc -eq 2 ]] && ! grep -q 'pacman -S ' "$log" && ok "a too old installed repo package isn't upgraded: left, exit 2" || bad "too old dep: exit $rc, $(grep 'pacman -S' "$log")"

# ---- 3. nothing to do
rpc "$(pkg foo foo 1.0-1)"
run STUB_FOREIGN="foo 1.0-1" STUB_IGNORE="" STUB_REPO=""
[[ $rc -eq 0 ]] && ! grep -q 'git ' "$log" && ok "up to date: nothing fetched, exit 0" || bad "up to date: exit $rc, $(cat "$log")"

# ---- 3b. the shutdown service's deadline (C4_AUR_STOP_AT) already past: no build starts, left for next time (exit 2)
rpc "$(pkg foo foo 2.0-1)"
STATE="foo"
run STUB_FOREIGN="foo 1.0-1" STUB_IGNORE="" STUB_REPO="" STUB_SRCINFO_foo='pkgbase = foo\npkgname = foo' STUB_SPLIT_foo="foo"
[[ $rc -eq 0 ]] || bad "before the deadline test: a plain run exits $rc"
C4_AUR_STOP_AT=$(($(date +%s) - 60)) run STUB_FOREIGN="foo 1.0-1" STUB_IGNORE="" STUB_REPO="" STUB_SRCINFO_foo='pkgbase = foo\npkgname = foo' STUB_SPLIT_foo="foo"
[[ $rc -eq 2 ]] && ! grep -qE 'git clone|makepkg -f|pacman -U' "$log" && ok "past C4_AUR_STOP_AT: nothing built, exit 2" || bad "deadline: exit $rc, $(grep -E 'git|makepkg|pacman -U' "$log")"
grep -q 'Out of time: foo' <<<"$out" && ok "and the log says so" || bad "deadline not in the log: $out"

# ---- 4. the service tool, under C4_AUR_ROOT
r=$tmp/root
tool=$repo/tools/aur-update-service.sh
[[ -x $tool ]] && ok "the tool is executable (sudo runs it as it is)" || bad "tools/aur-update-service.sh isn't executable"
[[ $(C4_AUR_ROOT=$r "$tool" status) == off ]] && ok "status: off" || bad "status isn't off before enable"
if SUDO_USER='x"); evil("' C4_AUR_ROOT=$r "$tool" enable >/dev/null 2>&1; then bad "an odd account name was taken"
else ok "an account name that isn't plain is refused"; fi
[[ ! -e $r/etc/polkit-1/rules.d/50-caelestia4-aur-update.rules ]] && ok "and nothing was written" || bad "files written for a refused name"
SUDO_USER=alice C4_AUR_ROOT=$r "$tool" enable >/dev/null
rule=$r/etc/polkit-1/rules.d/50-caelestia4-aur-update.rules
grep -q 'subject.user == "alice" && subject.local && subject.active' "$rule" &&
  grep -q 'action.lookup("unit") == "caelestia4-aur-update.service"' "$rule" &&
  grep -q '(action.lookup("verb") == "start" || action.lookup("verb") == "stop")' "$rule" && ok "polkit: alice may start and stop that unit, locally" || bad "polkit rule: $(cat "$rule")"
grep -cE 'polkit.Result.YES' "$rule" | grep -x 1 >/dev/null && ok "one YES, nothing else allowed" || bad "more than one YES"
cmp -s "$r/usr/local/lib/caelestia4/aur-update" "$repo/tools/aur-update/aur-update.sh" &&
  [[ $(stat -c %a "$r/usr/local/lib/caelestia4/aur-update") == 755 ]] && ok "the script is a copy, 0755" || bad "script copy"
grep -q '^ExecStart=/usr/local/lib/caelestia4/aur-update$' "$r/etc/systemd/system/caelestia4-aur-update.service" &&
  grep -q '^ProtectHome=yes$' "$r/etc/systemd/system/caelestia4-aur-update.service" &&
  grep -q '^SuccessExitStatus=2$' "$r/etc/systemd/system/caelestia4-aur-update.service" && ok "the unit runs the copy, homes hidden, 2 a success" || bad "unit"
[[ $(C4_AUR_ROOT=$r "$tool" status) == other ]] && ok "status: other (alice's, not this account's)" || bad "status isn't other"
SUDO_USER=$(id -un) C4_AUR_ROOT=$r "$tool" enable >/dev/null
[[ $(C4_AUR_ROOT=$r "$tool" status) == on ]] && ok "status: on" || bad "status isn't on"
echo "# changed" >>"$r/usr/local/lib/caelestia4/aur-update"
[[ $(C4_AUR_ROOT=$r "$tool" status) == outdated ]] && ok "status: outdated when the copy differs" || bad "status isn't outdated"
SUDO_USER=$(id -un) C4_AUR_ROOT=$r "$tool" enable >/dev/null
sed -i '1s/^[0-9a-f]*/0000/' "$r/usr/local/lib/caelestia4/aur-update.stamp"
[[ $(C4_AUR_ROOT=$r "$tool" status) == outdated ]] && ok "status: outdated when the tool (unit, rule) changed" || bad "stamp not compared"
C4_AUR_ROOT=$r "$tool" disable >/dev/null
left=$(find "$r" -type f | sed "s|^$r||")
[[ -z $left ]] && ok "disable removes every file" || bad "left after disable: $left"
[[ $(C4_AUR_ROOT=$r "$tool" status) == off ]] && ok "status: off again" || bad "status after disable"

((fails == 0)) || { echo "aur-update tests: $fails FAILED"; exit 1; }
echo "aur-update tests: OK"
