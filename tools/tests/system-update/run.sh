#!/usr/bin/env bash
# Tests for scripts/caelestia4/system-update.sh (Nexus > Updates > Update everything): a copy of it runs in a temporary
# directory with stub sudo, pacman, yay, curl, makepkg, flock, script, df, notify-send and the rest on PATH, so nothing
# is installed, built or asked. The stub sudo (tools/tests/update-sudo/stubs/sudo.sh) logs what would run as root and
# answers with the rule tools/update-sudo-rule.sh writes (made here with C4_SUDOERS_DIR). Checked, per sudo state: the
# order of the steps (keyrings, repo upgrade, AUR, rebuild), and when the password is asked: with the split rule only
# right before an AUR step or a rebuild that has something to do, once; without a rule once at the start; refused,
# never again. With --passwordless (the update before a power-off): never asked, nothing reads the terminal, only what
# the rule (sudo -n) and the AUR service let run, no rebuild, no shell restart; exit 3 when nothing could run (no rule,
# or a new Qt minor pending). With passwordless sudo on for a while nothing is asked; when it ends half way, the steps
# left ask as they would without it, with a reason, or are left when nobody can answer.
# Usage: tools/tests/system-update/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

# The script and what it sources, at the same relative places; system.py is a stub giving the rebuild check
ii="$tmp/ii"
mkdir -p "$ii/scripts/caelestia4" "$ii/modules/caelestia/utils/scripts"
for f in system-update.sh tr.sh update-sudo-state.sh; do
  cp "$repo/dots/.config/quickshell/ii/scripts/caelestia4/$f" "$ii/scripts/caelestia4/"
done
script="$ii/scripts/caelestia4/system-update.sh"
cat >"$ii/modules/caelestia/utils/scripts/system.py" <<'PY'
import json, os, sys
if sys.argv[1:] == ["components"]:
    print(json.dumps({"repo": os.environ["STUB_REPO"],
                      "components": [{"name": "Quickshell", "needsRebuild": os.environ.get("STUB_REBUILD") == "1"},
                                     {"name": "Caelestia plugin", "needsRebuild": False},
                                     {"name": "Caelestia4 native",
                                      "needsRebuild": os.environ.get("STUB_NATIVE_REBUILD") == "1"}]}))
PY

# A clone with a package of ours to rebuild (a second one is installed with STUB_SECOND=1) and the plugin's build script
fake_repo="$tmp/repo"
mkdir -p "$fake_repo/packaging/caelestia4-quickshell" "$fake_repo/packaging/caelestia4-qtengine" "$fake_repo/tools"
cat >"$fake_repo/tools/build-caelestia-plugin.sh" <<'SH'
#!/usr/bin/env bash
echo "PLUGIN" >>"$STUB_LOG"
SH
# and our native module's (STUB_NATIVE_FAIL=1: it fails)
cat >"$fake_repo/tools/build-caelestia4-native.sh" <<'SH'
#!/usr/bin/env bash
echo "NATIVE" >>"$STUB_LOG"
[[ -z ${STUB_NATIVE_FAIL:-} ]]
SH
chmod +x "$fake_repo/tools/build-caelestia-plugin.sh" "$fake_repo/tools/build-caelestia4-native.sh"

bin="$tmp/bin"
mkdir -p "$bin"
cp "$repo/tools/tests/update-sudo/stubs/sudo.sh" "$bin/sudo"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$bin/$1"; chmod +x "$bin/$1"; }
# pacman as the account: queries only (root's go through the stub sudo)
stub pacman '
case "$1" in
  -Q)
    if [[ $# -eq 1 ]]; then exit 0; fi
    case "$2" in
      qt6-base) echo "qt6-base $(cat "$STUB_STATE/qt")-1" ;;
      archlinux-keyring|caelestia4-quickshell) echo "$2 1-1" ;;
      caelestia4-qtengine) [[ -n ${STUB_SECOND:-} ]] && echo "$2 1-1" ;;
      *) exit 1 ;;
    esac ;;
  -Si) [[ $2 == archlinux-keyring ]] ;;
  -Qqm) printf "%s\n" some-aur-app caelestia4-quickshell ;;
  *) echo "pacman stub: unexpected $*" >&2; exit 1 ;;
esac'
# yay: -Qua lists what has an update; -Sua installs it through sudo pacman, as yay does
stub yay '
case "$1" in
  -Qua) [[ -z ${STUB_AUR_PENDING:-} ]] || echo "some-aur-app 1-1 -> 2-1"; echo "caelestia4-quickshell 1-1 -> 2-1" ;;
  -Sua) echo "YAY: $*" >>"$STUB_LOG"
        [[ -z ${STUB_AUR_PENDING:-} ]] || sudo /usr/bin/pacman -U --noconfirm /var/cache/yay/some-aur-app-2-1.pkg.tar.zst ;;
  *) echo "yay stub: unexpected $*" >&2; exit 1 ;;
esac'
stub makepkg '
p=$PWD/${PWD##*/}
case "$1" in
  -Cfs) echo "MAKEPKG: $PWD" >>"$STUB_LOG"; [[ -z ${STUB_GRANT_ENDS_BUILD:-} ]] || : >"$STUB_STATE/grant-over"
         : >"$p-1-1-x86_64.pkg.tar.zst" ;;
  --packagelist) echo "$p-1-1-x86_64.pkg.tar.zst"; echo "$p-debug-1-1-x86_64.pkg.tar.zst" ;;
esac'
stub curl 'exit 0'
stub flock '[[ $# -ge 3 ]] && exec "${@:3}"; exit 0'
# script -qefc CMD LOG: runs CMD (no log)
stub script 'while [[ $# -gt 0 && $1 != -*c* ]]; do shift; done; exec bash -c "$2"'
stub df 'printf "Avail\n%s\n" "${STUB_DF:-999999999999}"'
stub notify-send 'echo "NOTIFY: $*" >>"$STUB_LOG"'
stub systemd-inhibit 'exit 1'
stub pacdiff 'exit 0'
# checkupdates: what STUB_CHECKUPDATES says is pending (exit 2: nothing)
stub checkupdates '[[ -z ${STUB_CHECK_FAIL:-} ]] || exit 1; [[ -n ${STUB_CHECKUPDATES:-} ]] || exit 2; printf "%s\n" "$STUB_CHECKUPDATES"'
stub hyprctl 'echo "[]"'
# pgrep: a build (makepkg) runs with STUB_BUILDING; never a pacman
stub pgrep '[[ -n ${STUB_BUILDING:-} && $* == *makepkg ]]'
# systemctl: STUB_AUR_SERVICE=ok|fail|denied makes caelestia4-aur-update.service loaded, and its start that
stub systemctl '
case "$*" in
  "show -p LoadState --value caelestia4-aur-update.service") [[ -n ${STUB_AUR_SERVICE:-} ]] && echo loaded ;;
  "show -p ExecMainStatus --value caelestia4-aur-update.service")
    case ${STUB_AUR_SERVICE:-} in partial) echo 2 ;; unusable) echo 78 ;; fail) echo 1 ;; *) echo 0 ;; esac ;;
  "start --wait --no-ask-password caelestia4-aur-update.service")
    echo "AURSERVICE" >>"$STUB_LOG"
    case $STUB_AUR_SERVICE in
      ok|partial) exit 0 ;;
      slow) for _ in $(seq 200); do [[ -e $STUB_STATE/aur-stopped ]] && exit 1; sleep 0.1; done; echo "NEVER-STOPPED" >>"$STUB_LOG"; exit 0 ;;
      denied) echo "Failed to start caelestia4-aur-update.service: Access denied" >&2; exit 4 ;;
      *) echo "Job for caelestia4-aur-update.service failed" >&2; exit 1 ;;
    esac ;;
  "stop --no-ask-password caelestia4-aur-update.service") echo "AURSTOP" >>"$STUB_LOG"; : >"$STUB_STATE/aur-stopped" ;;
  *) echo "SYSTEMCTL: $*" >>"$STUB_LOG" ;;
esac'

export PATH="$bin:/usr/bin:/bin" STUB_LOG="$tmp/log" STUB_STATE="$tmp/state" STUB_REPO="$fake_repo"
export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" XDG_STATE_HOME="$tmp/home/.local/state" XDG_RUNTIME_DIR="$tmp/run"
export LC_ALL=C LANG=C
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$STUB_STATE"
unset C4_UPDATE_LOGGED C4_UPDATE_AWAKE SUDO_USER

# The rule, as tools/update-sudo-rule.sh writes it (its own test checks it in detail)
export C4_SUDOERS_DIR="$tmp/sudoers.d"
mkdir -p "$C4_SUDOERS_DIR" "$tmp/idbin"
printf '#!/usr/bin/env bash\n[[ $1 == -u ]] && { echo 0; exit 0; }\nexec /usr/bin/id "$@"\n' >"$tmp/idbin/id"
printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp/idbin/chown"
printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp/idbin/visudo"
chmod +x "$tmp/idbin"/*
PATH="$tmp/idbin:$PATH" STUB_SUDO_MODE=split SUDO_USER=tester bash "$repo/tools/update-sudo-rule.sh" enable >/dev/null 2>&1 \
  || { echo "FAIL: couldn't make the rule"; echo "system-update tests: FAILED"; exit 1; }
[[ -f $C4_SUDOERS_DIR/zz-caelestia4-update ]] || { echo "FAIL: no rule"; echo "system-update tests: FAILED"; exit 1; }

# update NAME MODE [VAR=value...]: run the update; its log in $tmp/log, its exit code in $rc
update() {
  local name=$1 mode=$2
  shift 2
  : >"$STUB_LOG"
  rm -f "$STUB_STATE/password-given" "$STUB_STATE/grant-over"
  echo "6.9" >"$STUB_STATE/qt"
  rc=0
  env STUB_SUDO_MODE="$mode" C4_AUR_SCRIPT="$tmp/aur-update" "$@" bash "$script" </dev/null >"$tmp/out.$name" 2>&1 || rc=$?
}
count() { grep -c -- "$1" "$STUB_LOG" || true; }
# line of the first log entry matching, 0 if none
at() { grep -n -m 1 -- "$1" "$STUB_LOG" | cut -d: -f1 || true; }
expect() { # NAME CONDITION...: the condition holds, else a failure with the log
  local name=$1
  shift
  if "$@"; then ok "$name"; else bad "$name"; sed 's/^/    /' "$STUB_LOG"; fi
}
before() { local a b; a=$(at "$1"); b=$(at "$2"); [[ -n $a && -n $b && $a -lt $b ]]; }
none() { [[ $(count "$1") -eq 0 ]]; }
once() { [[ $(count "$1") -eq 1 ]]; }
code() { [[ $rc -eq $1 ]]; }

# 1. split, nothing from the AUR, no rebuild: no password at all; keyrings, then the repo upgrade
update quiet split
expect "split, nothing to ask for: exit 0" code 0
expect "split, nothing to ask for: no password" none "ASK"
expect "split: keyrings before the repo upgrade" before "ROOT: .*-Sy --needed --noconfirm archlinux-keyring" "ROOT: .*-Syu --noconfirm"
expect "split: the repo upgrade before the AUR step" before "ROOT: .*-Syu --noconfirm" "YAY: -Sua"
expect "split: our own packages left to the rebuild" bash -c "grep -q 'YAY: -Sua .*--ignore caelestia4-quickshell' '$STUB_LOG'"
expect "split, nothing to ask for: no rebuild" none "MAKEPKG"

# 2. split, an AUR update: asked once, after the repo upgrade, right before the AUR step
update aur split STUB_AUR_PENDING=1
expect "split, AUR update: exit 0" code 0
expect "split, AUR update: asked once" once "^ASK"
expect "split, AUR update: asked after the repo upgrade" before "ROOT: .*-Syu --noconfirm" "^ASK"
expect "split, AUR update: asked before the AUR step" before "^ASK" "YAY: -Sua"
expect "split, AUR update: no prompt in the middle" none "IMPLICIT-ASK"

# 3. split, a rebuild only: asked once, after the AUR step, right before the build
update rebuild split STUB_REBUILD=1
expect "split, rebuild: exit 0" code 0
expect "split, rebuild: asked once" once "^ASK"
expect "split, rebuild: asked after the AUR step" before "YAY: -Sua" "^ASK"
expect "split, rebuild: asked before the build" before "^ASK" "MAKEPKG"
expect "split, rebuild: built, installed, then the plugin" before "MAKEPKG" "ROOT: .*pacman -U --noconfirm .*caelestia4-quickshell-1-1"
expect "split, rebuild: no debug package installed" none "debug"
expect "split, rebuild: the plugin built" once "PLUGIN"
expect "split, rebuild: the native module built, after the plugin" before "PLUGIN" "NATIVE"
expect "split, rebuild: the native module built once" once "NATIVE"
expect "split, rebuild: no prompt in the middle" none "IMPLICIT-ASK"

# 3b. only the native module needs a rebuild (system.py says so): the rebuild runs, the native module built
update native split STUB_NATIVE_REBUILD=1
expect "native only: exit 0" code 0
expect "native only: rebuild ran" once "MAKEPKG"
expect "native only: the native module built" once "NATIVE"

# 3c. the native module fails to build: a failure that names it, the rest still built
update native-fail split STUB_REBUILD=1 STUB_NATIVE_FAIL=1
expect "native failed: exit 1" code 1
expect "native failed: the plugin still built" once "PLUGIN"
expect "native failed: said so" bash -c "grep -q 'Caelestia4 native' '$tmp/out.native-fail' '$STUB_LOG'"

# 3d. a clone from before the native module (no build script): the rest of the rebuild as before, no failure
chmod -x "$fake_repo/tools/build-caelestia4-native.sh"
update native-none split STUB_REBUILD=1
chmod +x "$fake_repo/tools/build-caelestia4-native.sh"
expect "no native script: exit 0" code 0
expect "no native script: the plugin built" once "PLUGIN"
expect "no native script: nothing tried" none "NATIVE"

# 4. split, a new Qt minor from the repo upgrade: rebuilds too
update qt split STUB_QT_AFTER=6.10
expect "split, new Qt: rebuilt" once "MAKEPKG"
expect "split, new Qt: asked once" once "^ASK"

# 5. split, AUR update and rebuild: asked once only, before the AUR step
update both split STUB_AUR_PENDING=1 STUB_REBUILD=1
expect "split, AUR and rebuild: exit 0" code 0
expect "split, AUR and rebuild: asked once" once "^ASK"
expect "split, AUR and rebuild: asked before the AUR step" before "^ASK" "YAY: -Sua"
expect "split, AUR and rebuild: rebuilt" once "MAKEPKG"
expect "split, AUR and rebuild: no prompt in the middle" none "IMPLICIT-ASK"

# 6. split, refused: asked once, the AUR and the rebuild of packages skipped, the plugin and native module still built,
# a failure
update refused split STUB_AUR_PENDING=1 STUB_REBUILD=1 STUB_SUDO_REFUSE=1
expect "split, refused: exit 1" code 1
expect "split, refused: asked once" once "^ASK"
expect "split, refused: the repo upgrade still ran" once "ROOT: .*-Syu --noconfirm"
expect "split, refused: no AUR step" none "YAY: -Sua"
expect "split, refused: no package rebuilt" none "MAKEPKG"
expect "split, refused: the plugin still built" once "PLUGIN"
expect "split, refused: the native module still built" once "NATIVE"
expect "split, refused: no prompt in the middle" none "IMPLICIT-ASK"
expect "split, refused: a critical notification" bash -c "grep -q 'NOTIFY: .*-u critical' '$STUB_LOG'"

# 7. no rule: asked once, before anything runs as root
update off off STUB_AUR_PENDING=1 STUB_REBUILD=1
expect "no rule: exit 0" code 0
expect "no rule: asked once" once "^ASK"
expect "no rule: asked first" bash -c "[[ \$(head -n 1 '$STUB_LOG') == ASK ]]"
expect "no rule: everything ran" bash -c "grep -q 'YAY: -Sua' '$STUB_LOG' && grep -q MAKEPKG '$STUB_LOG'"

# 8. no rule, refused: asked once, nothing run as root, a failure
update off-refused off STUB_AUR_PENDING=1 STUB_SUDO_REFUSE=1
expect "no rule, refused: exit 1" code 1
expect "no rule, refused: asked once" once "^ASK"
expect "no rule, refused: nothing run as root" none "ROOT:"
expect "no rule, refused: no AUR step" none "YAY:"

# 9. sudo lists nothing without a password (listpw), or can't be read: as no rule
update unlisted unlisted STUB_AUR_PENDING=1
expect "unlisted: asked once, first" bash -c "[[ \$(grep -c '^ASK' '$STUB_LOG') -eq 1 && \$(head -n 1 '$STUB_LOG') == ASK ]]"
update unknown odd
expect "unknown: asked once, first" bash -c "[[ \$(grep -c '^ASK' '$STUB_LOG') -eq 1 && \$(head -n 1 '$STUB_LOG') == ASK ]]"

# 10. the older pacman-wide rule: never asked
update wide wide-own STUB_AUR_PENDING=1 STUB_REBUILD=1
expect "wide: exit 0" code 0
expect "wide: never asked" none "ASK"
expect "wide: everything ran" bash -c "grep -q 'YAY: -Sua' '$STUB_LOG' && grep -q MAKEPKG '$STUB_LOG'"

# 10b. passwordless sudo is on for a while, the rule there or not: never asked, everything runs
for mode in temporary temporary-split; do
  update "$mode" "$mode" STUB_AUR_PENDING=1 STUB_REBUILD=1
  expect "$mode: exit 0" code 0
  expect "$mode: never asked" none "ASK"
  expect "$mode: everything ran" bash -c "grep -q 'YAY: -Sua' '$STUB_LOG' && grep -q 'ROOT: .*pacman -U .*caelestia4-quickshell' '$STUB_LOG'"
done

# 10c. it ends half way: asked once from then on, right before the first step that needs it, never in the middle of one
update grant-keys temporary STUB_GRANT_ENDS="archlinux-keyring" STUB_AUR_PENDING=1
expect "grant over after the keyrings, no rule: exit 0" code 0
expect "grant over after the keyrings, no rule: asked once" once "^ASK"
expect "grant over after the keyrings, no rule: before the repo upgrade" before "^ASK" "ROOT: .*-Syu --noconfirm"
expect "grant over after the keyrings, no rule: no prompt in the middle" none "IMPLICIT-ASK"
update grant-keys-refused temporary STUB_GRANT_ENDS="archlinux-keyring" STUB_SUDO_REFUSE=1
expect "grant over after the keyrings, refused: exit 1" code 1
expect "grant over after the keyrings, refused: no repo upgrade" none "ROOT: .*-Syu"
update grant-keys-split temporary-split STUB_GRANT_ENDS="archlinux-keyring"
expect "grant over after the keyrings, with the rule: exit 0" code 0
expect "grant over after the keyrings, with the rule: nothing asked" none "ASK"
expect "grant over after the keyrings, with the rule: the repo upgrade ran" once "ROOT: .*-Syu --noconfirm"
for mode in temporary temporary-split; do
  update "$mode-aur" "$mode" STUB_GRANT_ENDS="-Syu" STUB_AUR_PENDING=1
  expect "$mode, over after the repo upgrade: exit 0" code 0
  expect "$mode, over after the repo upgrade: asked once" once "^ASK"
  expect "$mode, over after the repo upgrade: before the AUR step" before "^ASK" "YAY: -Sua"
  expect "$mode, over after the repo upgrade: no prompt in the middle" none "IMPLICIT-ASK"
  update "$mode-build" "$mode" STUB_GRANT_ENDS_BUILD=1 STUB_REBUILD=1
  expect "$mode, over during a build: exit 0" code 0
  expect "$mode, over during a build: asked once, after it" before "MAKEPKG" "^ASK"
  expect "$mode, over during a build: before the install" before "^ASK" "ROOT: .*pacman -U"
  expect "$mode, over during a build: no prompt in the middle" none "IMPLICIT-ASK"
done
update grant-build-refused temporary STUB_GRANT_ENDS_BUILD=1 STUB_REBUILD=1 STUB_SUDO_REFUSE=1
expect "grant over during a build, refused: exit 1" code 1
expect "grant over during a build, refused: asked once" once "^ASK"
expect "grant over during a build, refused: not installed" none "ROOT: .*pacman -U"
# (with more packages to rebuild: a no stands for all of them, and so does the password)
update grant-build2-refused temporary STUB_GRANT_ENDS_BUILD=1 STUB_REBUILD=1 STUB_SECOND=1 STUB_SUDO_REFUSE=1
expect "two packages, refused in the first: exit 1" code 1
expect "two packages, refused in the first: asked once" once "^ASK"
expect "two packages, refused in the first: no bare prompt later" none "IMPLICIT-ASK"
expect "two packages, refused in the first: nothing installed" none "ROOT: .*pacman -U"
expect "two packages, refused in the first: the second isn't built" once "MAKEPKG"
expect "two packages, refused in the first: the plugin still built" once "PLUGIN"
update grant-build2 temporary STUB_GRANT_ENDS_BUILD=1 STUB_REBUILD=1 STUB_SECOND=1
expect "two packages, over in the first: exit 0" code 0
expect "two packages, over in the first: asked once" once "^ASK"
expect "two packages, over in the first: both installed" bash -c "[[ \$(grep -c 'ROOT: .*pacman -U' '$STUB_LOG') -eq 2 ]]"
expect "two packages, over in the first: no bare prompt" none "IMPLICIT-ASK"
update grant-between2 temporary STUB_GRANT_ENDS="pacman -U --noconfirm" STUB_REBUILD=1 STUB_SECOND=1
expect "two packages, over between them: asked once" once "^ASK"
expect "two packages, over between them: before the second is built" before "^ASK" "MAKEPKG: .*qtengine"
expect "two packages, over between them: no bare prompt" none "IMPLICIT-ASK"

# 11. the repo upgrade fails: stops there, nothing from the AUR
update failed split STUB_AUR_PENDING=1 STUB_ROOT_FAIL="-Syu --noconfirm"
expect "repo upgrade failed: exit 1" code 1
expect "repo upgrade failed: no AUR step" none "YAY:"
expect "repo upgrade failed: no password asked" none "ASK"

# 12. too little free space: stops before sudo
update full split STUB_DF=1024
expect "no free space: exit 1" code 1
expect "no free space: nothing run" none "ROOT:"

# (The service's script, as tools/aur-update-service.sh installs it: there from here on)
: >"$tmp/aur-update"

# 13. split, the AUR service on (tools/aur-update-service.sh): AUR updates with no password, no helper
update aursvc split STUB_AUR_PENDING=1 STUB_AUR_SERVICE=ok
expect "AUR service: exit 0" code 0
expect "AUR service: never asked" none "ASK"
expect "AUR service: started once, after the repo upgrade" before "ROOT: .*-Syu --noconfirm" "AURSERVICE"
expect "AUR service: no helper" none "YAY:"

# 14. polkit says no (the rule is gone): the helper, as without the service, with the password
update aursvc-denied split STUB_AUR_PENDING=1 STUB_AUR_SERVICE=denied
expect "AUR service denied: exit 0" code 0
expect "AUR service denied: the helper runs" once "YAY: -Sua"
expect "AUR service denied: asked once, before it" before "^ASK" "YAY: -Sua"

# 14b. the service left something for next time (exit 2, a success for the unit): said, not a failure
update aursvc-partial split STUB_AUR_PENDING=1 STUB_AUR_SERVICE=partial
expect "AUR service, some left: exit 0" code 0
expect "AUR service, some left: the notification says so" bash -c "grep -q 'NOTIFY: .*AUR packages left for next time' '$STUB_LOG'"
expect "AUR service, some left: no helper" none "YAY:"

# 14c. the service can't run here (78: a tool or its account missing): the helper, as without it
update aursvc-unusable split STUB_AUR_PENDING=1 STUB_AUR_SERVICE=unusable
expect "AUR service unusable: exit 0" code 0
expect "AUR service unusable: the helper runs" once "YAY: -Sua"

# 15. the service fails: a failure, no helper behind its back
update aursvc-fail split STUB_AUR_PENDING=1 STUB_AUR_SERVICE=fail
expect "AUR service failed: exit 1" code 1
expect "AUR service failed: no helper" none "YAY:"

# ---- --passwordless (scripts/caelestia4/update-before-power-off.sh). Each run has 60 s: one that waits for an answer
# fails (124) instead of hanging
pupdate() {
  local name=$1 mode=$2
  shift 2
  : >"$STUB_LOG"
  rm -f "$STUB_STATE/password-given" "$STUB_STATE/grant-over"
  echo "6.9" >"$STUB_STATE/qt"
  rc=0
  timeout 60 env STUB_SUDO_MODE="$mode" C4_AUR_SCRIPT="$tmp/aur-update" "$@" bash "$script" --passwordless </dev/null >"$tmp/out.$name" 2>&1 || rc=$?
}
all_nonint() { [[ $(count "^ROOT:") -eq $(count "^SUDO-N:") ]]; }

# 16. split, the AUR service, a rebuild wanted: the repo through sudo -n, the AUR through the service, no rebuild
pupdate pw-split split STUB_AUR_PENDING=1 STUB_AUR_SERVICE=ok STUB_REBUILD=1
expect "passwordless split: exit 0" code 0
expect "passwordless split: never asked" none "ASK"
expect "passwordless split: nothing refused" none "REFUSED"
expect "passwordless split: keyrings, then the repo upgrade" before "SUDO-N: .*-Sy --needed --noconfirm archlinux-keyring" "SUDO-N: .*-Syu --noconfirm"
expect "passwordless split: every root command through sudo -n" all_nonint
expect "passwordless split: the AUR service runs" once "AURSERVICE"
expect "passwordless split: no rebuild" bash -c "! grep -qE 'MAKEPKG|PLUGIN|NATIVE' '$STUB_LOG'"
expect "passwordless split: the rebuild left for Update everything, said" bash -c "grep -q 'NOTIFY: .*needs a rebuild' '$STUB_LOG'"
expect "passwordless split: the shell isn't restarted" bash -c "! grep -q 'restart caelestia4-shell' '$STUB_LOG'"

# 16b. passwordless sudo is on for a while: as the pacman-wide rule. It ends half way: nothing more without a rule (exit
# 3, so the shutdown service may still update), only the repo upgrade with one; never a prompt
mv "$tmp/aur-update" "$tmp/aur-update.away"
pupdate pw-temporary temporary STUB_AUR_PENDING=1
expect "passwordless, temporary: exit 0" code 0
expect "passwordless, temporary: never asked" none "ASK"
expect "passwordless, temporary: the helper runs, its sudo never asks" bash -c "grep -q 'YAY: -Sua .*--sudoflags -n' '$STUB_LOG'"
pupdate pw-over temporary STUB_AUR_PENDING=1 STUB_GRANT_ENDS="archlinux-keyring"
expect "passwordless, over after the keyrings, no rule: exit 3" code 3
expect "passwordless, over after the keyrings, no rule: never asked" none "ASK"
expect "passwordless, over after the keyrings, no rule: no repo upgrade tried" none "-Syu"
pupdate pw-over-split temporary-split STUB_AUR_PENDING=1 STUB_GRANT_ENDS="-Syu"
expect "passwordless, over after the repo upgrade: exit 0" code 0
expect "passwordless, over after the repo upgrade: never asked" none "ASK"
expect "passwordless, over after the repo upgrade: the AUR left" none "YAY: -Sua"
mv "$tmp/aur-update.away" "$tmp/aur-update"

# 17. no rule: nothing runs as root, exit 3
pupdate pw-off off STUB_AUR_PENDING=1
expect "passwordless, no rule: exit 3" code 3
expect "passwordless, no rule: nothing as root" none "ROOT:"
expect "passwordless, no rule: never asked" none "ASK"

# 18. the older pacman-wide rule, no service: the helper, its sudo never asking
pupdate pw-wide wide-own STUB_AUR_PENDING=1
expect "passwordless wide: exit 0" code 0
expect "passwordless wide: the helper runs with sudo -n" bash -c "grep -q 'YAY: -Sua .*--sudoflags -n' '$STUB_LOG'"
expect "passwordless wide: never asked" none "ASK"

# 19. split, no service, an AUR update pending: left for next time, not asked
pupdate pw-noaur split STUB_AUR_PENDING=1
expect "passwordless split, no service: exit 0" code 0
expect "passwordless split, no service: no helper" none "YAY:"
expect "passwordless split, no service: never asked" none "ASK"
expect "passwordless split, no service: said in the notification" bash -c "grep -q 'NOTIFY: .*AUR packages left for next time' '$STUB_LOG'"

# 20. a new Qt minor pending: nothing at all, exit 3
pupdate pw-qt split STUB_CHECKUPDATES="qt6-base 6.9.1-1 -> 6.10.0-1"
expect "passwordless, new Qt: exit 3" code 3
expect "passwordless, new Qt: nothing as root" none "ROOT:"
# (a Qt patch release is fine)
pupdate pw-qt-patch split STUB_CHECKUPDATES="qt6-base 6.9.1-1 -> 6.9.2-1"
expect "passwordless, Qt patch: exit 0, upgraded" bash -c "[[ $rc == 0 ]] && grep -q 'SUDO-N: .*-Syu --noconfirm' '$STUB_LOG'"

# 20b. the check itself fails (offline): the new Qt can't be ruled out, so nothing
pupdate pw-nocheck split STUB_CHECK_FAIL=1
expect "passwordless, check failed: exit 3" code 3
expect "passwordless, check failed: nothing as root" none "ROOT:"

# 21. pacman fails: a failure, no prompt to close
pupdate pw-fail split STUB_ROOT_FAIL="-Syu --noconfirm"
expect "passwordless, pacman failed: exit 1 (not hung)" code 1
expect "passwordless, pacman failed: no Press Enter" bash -c "! grep -q 'Press Enter' '$tmp/out.pw-fail'"

# 22. AUR builds past their hour before a power-off: stopped while one builds, so the shutdown goes on
rm -f "$STUB_STATE/aur-stopped"
pupdate pw-slow split STUB_AUR_PENDING=1 STUB_AUR_SERVICE=slow STUB_BUILDING=1 C4_AUR_WAIT_LIMIT=1
expect "passwordless, endless AUR build: stopped" once "AURSTOP"
expect "passwordless, endless AUR build: not waited out" none "NEVER-STOPPED"
expect "passwordless, endless AUR build: exit 1" code 1
rm -f "$STUB_STATE/aur-stopped"

if ((fails)); then
  echo "system-update tests: $fails FAILED"
  exit 1
fi
echo "system-update tests: OK"
