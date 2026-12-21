#!/usr/bin/env bash
# caelestia4: AUR updates with no password, without giving this account root. tools/aur-update-service.sh installs a
# root-owned copy of this script as /usr/local/lib/caelestia4/aur-update, run as root only by
# caelestia4-aur-update.service, which a polkit rule lets one account start or stop (no arguments, no other unit).
# scripts/caelestia4/system-update.sh starts it for the AUR step and shows its log (/var/log/caelestia4/aur-update.log).
#
# Nothing here comes from that account: the list of what to update is pacman's own (foreign packages, less ours and
# IgnorePkg), and the packages come from the AUR. They are built by the caelestia4-aur system account in
# /var/lib/caelestia4-aur, with no password and no sudo, and only then installed by root, from root's own copy of the
# built files. The account starting the unit can't choose a package, a file or a build script: with it, nothing running
# under that account can become root, which a sudo rule for pacman -U (what yay runs) can't promise.
#
# Reviewing build scripts is what gets skipped, as in yay --noconfirm. Missing build dependencies come from the repos
# (and the build-only ones are removed again); bases needing each other are built in an order that works; a package
# needing an AUR package that isn't installed, or a newer repo package than the one installed, is left for yay, by hand.
# C4_AUR_STOP_AT (an epoch) stops starting builds after that time, and C4_AUR_BUILD_TIMEOUT shortens the limit of
# one build: the shutdown service (tools/update-at-shutdown/update-at-shutdown.sh) runs this too, with both.
# Exit 0: everything that needed it was updated; 2: nothing failed, but something was left for next time (the AUR
# unreachable, or left for yay); 1: something failed; 75: another run holds the lock; 78: it can't run here (a tool or
# the build account missing).
set -uo pipefail
umask 022

builder=${C4_AUR_BUILDER:-caelestia4-aur}
home=${C4_AUR_HOME:-/var/lib/caelestia4-aur}
aur=${C4_AUR_URL:-https://aur.archlinux.org}
keyserver=${C4_AUR_KEYSERVER:-hkps://keyserver.ubuntu.com}
lock=${C4_AUR_LOCK:-/run/caelestia4-aur-update.lock}
log=${C4_AUR_LOG:-/var/log/caelestia4/aur-update.log}
path=${C4_AUR_PATH:-/usr/local/bin:/usr/bin:/bin} # (tests: their stubs first)
build_timeout=${C4_AUR_BUILD_TIMEOUT:-2h}
# An epoch after which no new build starts (the shutdown service's time budget, tools/update-at-shutdown/): what is left
# waits for next time (exit 2). A build or an install already started is never cut by it
stop_at=${C4_AUR_STOP_AT:-}
[[ -z $stop_at || $stop_at =~ ^[0-9]+$ ]] || stop_at=""
# git has no time limit of its own: a transfer that stalls for a minute fails instead of holding the update (and a
# shutdown waiting for it)
git_stall=(GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=60)
# This fork's own packages are built from its repo (system-update.sh rebuilds them): an AUR package of the same name
# would otherwise be installed by nobody's choice
own='^(caelestia4-|illogical-impulse-)'
# Names as the AUR allows them (they come back from its RPC and become paths and URLs here)
name_re='^[a-z0-9@_+][a-z0-9@._+-]*$'

say() { printf ':: %s\n' "$*"; }
warn() { printf ':: WARNING: %s\n' "$*"; }

# A command as the build account: setpriv, not runuser or su, which open a PAM (logind) session that would take the
# build out of the unit's cgroup, so that what a build leaves running wasn't stopped with the unit. An environment of
# its own (nothing of root's), no capabilities, no new privileges, and none of root's open files (the lock, fd 9)
as_builder() {
  setpriv --reuid="$builder" --regid="$builder" --init-groups --inh-caps=-all --bounding-set=-all --no-new-privs -- \
    env -i HOME="$home" PATH="$path" LANG=C.UTF-8 GIT_TERMINAL_PROMPT=0 "${git_stall[@]}" "$@" 9>&-
}

exec 9>"$lock"
flock -n 9 || { say "An AUR update is already running."; exit 75; }

# This run's log, made once the lock is held (a second run would empty it): root's, in root's folder, so the build
# account can't put a link there. Before it, the unit's output is the journal
install -d -m 0755 "$(dirname "$log")"
rm -f "$log"
exec >"$log" 2>&1

[[ $(id -u) -eq 0 || -n ${C4_AUR_TEST:-} ]] || { say "Run by caelestia4-aur-update.service (as root)."; exit 1; }
# 78: this service can't run here at all (the update then uses the AUR helper, as without it)
for t in vercmp pacman pacman-conf setpriv flock python3 timeout git makepkg; do
  command -v "$t" >/dev/null || { say "$t is missing."; exit 78; }
done
id -u "$builder" >/dev/null 2>&1 || { say "The build account $builder is missing: run tools/aur-update-service.sh enable."; exit 78; }

# The build account starts every run with nothing of the last one but the clones: no makepkg.conf, git or gpg settings
# a build script could have left for the next run to read (the keys are fetched again as needed)
as_builder find "$home" -mindepth 1 -maxdepth 1 ! -name build -exec rm -rf {} +
as_builder mkdir -p "$home/build" || { say "$home/build can't be made."; exit 1; }
work=$(mktemp -d) || exit 1 # root's: the built packages are copied here before they are checked and installed
trap 'rm -rf "$work"; as_builder gpgconf --kill all >/dev/null 2>&1' EXIT
arch=$(uname -m)

# ---- what is installed from outside the repos, less ours and IgnorePkg
declare -A local_ver=()
mapfile -t ignored < <(pacman-conf IgnorePkg 2>/dev/null)
while read -r n v; do
  [[ -n $n && ! $n =~ $own ]] || continue
  for i in "${ignored[@]}"; do
    # (IgnorePkg takes globs)
    # shellcheck disable=SC2053
    [[ $n == $i ]] && continue 2
  done
  local_ver[$n]=$v
done < <(pacman -Qm 2>/dev/null)
((${#local_ver[@]})) || { say "No AUR packages installed."; exit 0; }

# ---- what the AUR has for them: "name pkgbase version" per line, asked as the build account
aur_info=$(printf '%s\n' "${!local_ver[@]}" | as_builder python3 -I -c '
import json, sys, urllib.parse, urllib.request
names = [n for n in sys.stdin.read().split() if n]
base = sys.argv[1]
for i in range(0, len(names), 100):
    q = urllib.parse.urlencode([("arg[]", n) for n in names[i:i + 100]])
    req = urllib.request.Request(f"{base}/rpc/v5/info?{q}", headers={"User-Agent": "caelestia4-aur-update"})
    with urllib.request.urlopen(req, timeout=30) as r:
        data = json.load(r)
    if data.get("type") == "error":
        sys.exit("AUR: " + str(data.get("error")))
    for p in data.get("results", []):
        print(p["Name"], p["PackageBase"], p["Version"])
' "$aur") || { say "The AUR can't be reached: its packages are left for next time."; exit 2; }

# ---- the outdated ones, by package base (a base builds several packages; only the installed ones are installed)
declare -A base_pkgs=()
while read -r n b v; do
  [[ $n =~ $name_re && $b =~ $name_re && -n ${local_ver[$n]:-} ]] || continue
  cmp=$(vercmp "$v" "${local_ver[$n]}") && [[ $cmp =~ ^-?[0-9]+$ ]] || { warn "Can't compare the versions of $n."; continue; }
  ((cmp > 0)) || continue
  base_pkgs[$b]="${base_pkgs[$b]:+${base_pkgs[$b]} }$n"
  say "$n ${local_ver[$n]} -> $v"
done <<<"$aur_info"
((${#base_pkgs[@]})) || { say "AUR packages are up to date."; exit 0; }

# What makepkg itself checks before building: the base's depends, makedepends and checkdepends (the lines before the
# first pkgname; a split package's own depends are for pacman -U, which takes them from the repos), for this
# architecture alone. One per line
srcinfo_deps() {
  sed -nE "/^pkgname = /q; s/^[[:space:]]*(depends|makedepends|checkdepends)(_$arch)? = (.+)\$/\\3/p" <<<"$1" | sort -u
}

# Fetches and builds a base, then installs its installed packages. 0 done; 2 left for next time (wait_dep: the
# dependency it waits for); 1 failed
wait_dep=""
build_base() {
  local base=$1 pkgs=$2 dir="$home/build/$1" srcinfo deps=() missing=() m n before after added=() files=() f name rc=0
  wait_dep=""
  say "Building $base ($pkgs)"
  if [[ -d $dir/.git ]]; then
    as_builder git -C "$dir" fetch --quiet origin &&
      as_builder git -C "$dir" reset --quiet --hard FETCH_HEAD &&
      as_builder git -C "$dir" clean -qfdx || return 1
  else
    as_builder rm -rf "$dir"
    as_builder git clone --quiet "$aur/$base.git" "$dir" || return 1
  fi
  srcinfo=$(cd "$dir" && as_builder PKGDEST="$dir" makepkg --printsrcinfo) || return 1

  # Missing dependencies: new packages from the repos, as dependencies. Not one only the AUR has, and not a newer
  # version of an installed one (that would upgrade it past IgnorePkg or a partial upgrade, and mark it a dependency)
  mapfile -t deps < <(srcinfo_deps "$srcinfo")
  ((${#deps[@]})) && mapfile -t missing < <(pacman -T -- "${deps[@]}" 2>/dev/null)
  if ((${#missing[@]})); then
    for m in "${missing[@]}"; do
      if ! n=$(pacman -Sp --print-format '%n' -- "$m" 2>/dev/null); then
        warn "$base needs $m, which isn't in the repos (an AUR package?)."
        wait_dep=$m
        return 2
      fi
      if pacman -Qq -- "$n" >/dev/null 2>&1; then
        warn "$base needs $m, newer than the installed $n: update the system first, or by hand with yay."
        return 2
      fi
    done
    before=$(pacman -Qq | sort)
    pacman -S --asdeps --needed --noconfirm -- "${missing[@]}" || return 1
    after=$(pacman -Qq | sort)
    mapfile -t added < <(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after"))
  fi

  # The signing keys its sources name (makepkg checks them, and fails on an unknown one)
  while read -r key; do
    [[ $key =~ ^[0-9A-Fa-f]{16,40}$ ]] || continue
    as_builder gpg --batch --list-keys "$key" >/dev/null 2>&1 ||
      as_builder gpg --batch --keyserver "$keyserver" --recv-keys "$key" || warn "Key $key could not be fetched."
  done < <(sed -nE 's/^[[:space:]]*validpgpkeys = (.+)$/\1/p' <<<"$srcinfo")

  # (PKGDEST: the packages next to the build, whatever makepkg.conf says; a build that hangs fails alone)
  (cd "$dir" && timeout --kill-after=1m "$build_timeout" \
    setpriv --reuid="$builder" --regid="$builder" --init-groups --inh-caps=-all --bounding-set=-all --no-new-privs -- \
    env -i HOME="$home" PATH="$path" LANG=C.UTF-8 GIT_TERMINAL_PROMPT=0 "${git_stall[@]}" PKGDEST="$dir" \
    makepkg -f -c --noconfirm --noprogressbar 9>&-) || rc=1
  if ((rc == 0)); then
    # The built files of the installed packages only (a split base builds more), never a -debug one: copied into
    # root's folder first, plain files only, so what is checked is what is installed
    rm -rf "${work:?}"/*
    while read -r f; do
      [[ $f == "$dir"/* && $f != *..* && $f != *-debug-* && -f $f && ! -L $f ]] || continue
      cp -P -- "$f" "$work/" || continue
      f=$work/${f##*/}
      name=$(pacman -Qpq -- "$f" 2>/dev/null) || continue
      [[ " $pkgs " == *" $name "* ]] && files+=("$f")
    done < <(cd "$dir" && as_builder PKGDEST="$dir" makepkg --packagelist)
    if ((${#files[@]})); then
      pacman -U --noconfirm -- "${files[@]}" || rc=1
    else
      warn "$base built nothing that is installed."
      rc=1
    fi
  fi
  as_builder find "$dir" -maxdepth 1 -name '*.pkg.tar*' -delete

  # What was installed only to build it goes again (unless something needs it now)
  if ((${#added[@]})); then
    mapfile -t orphans < <(comm -12 <(printf '%s\n' "${added[@]}" | sort) <(pacman -Qqdt 2>/dev/null | sort))
    ((${#orphans[@]})) && pacman -Rns --noconfirm -- "${orphans[@]}" >/dev/null
  fi
  return $rc
}

# Bases needing another one updated in this run come after it: each pass builds what it can; one left waiting for a
# dependency another base of this run just updated is tried again, until a pass updates nothing
updated=()
skipped=()
failed=()
todo=("${!base_pkgs[@]}")
while ((${#todo[@]})); do
  again=()
  progress=0
  for base in "${todo[@]}"; do
    if [[ -n $stop_at ]] && (($(date +%s) >= stop_at)); then
      say "Out of time: $base is left for next time."
      skipped+=("$base")
      continue
    fi
    build_base "$base" "${base_pkgs[$base]}"
    case $? in
      0) updated+=("$base"); progress=1 ;;
      2)
        # (Waiting for a package of a base still to come in this run: again next pass)
        w=${wait_dep%%[<>=]*}
        if [[ -n $w && " ${base_pkgs[*]} " == *" $w "* ]]; then
          again+=("$base")
        else
          skipped+=("$base")
        fi
        ;;
      *) failed+=("$base"); warn "$base: the update failed (see above)." ;;
    esac
  done
  ((progress)) || { skipped+=("${again[@]}"); break; }
  todo=("${again[@]}")
done

echo
((${#updated[@]})) && say "Updated: ${updated[*]}"
((${#skipped[@]})) && say "Left for next time, or yay by hand: ${skipped[*]}"
((${#failed[@]})) && say "Failed: ${failed[*]}"
((${#failed[@]})) && exit 1
((${#skipped[@]})) && exit 2
exit 0
