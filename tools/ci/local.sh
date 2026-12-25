#!/usr/bin/env bash
# The checks of GitHub's two CI jobs, run on this computer in the same Arch container, set up by the same scripts
# (tools/ci/arch-deps.sh, build-pinned-deps.sh, the PKGBUILD and the two build scripts of tools/), so that a result here
# means what it means there, and a failure there can be looked at here. It needs podman, and never root.
#
#   tools/ci/local.sh [lint|qml|all] [--cores N] [--fresh] [-- ARG...]
#     lint, qml   tools/ci-lint.sh (.github/workflows/lint.yml) or tools/ci-qml.sh (qml.yml); all, the default: both
#                 side by side, each line with its name in front
#     --cores N   how many cores each check gets: 4 by default, as on GitHub (less when there aren't enough for both)
#     --fresh     prepare everything again, as the weekly run on GitHub does
#     -- ARG...   for the check's own script, e.g.  tools/ci/local.sh lint -- --check i18n
#   tools/ci/local.sh --clean     removes what this script keeps (below)
# Exit: the check's own (0 passed); with all: 1 when one failed, else the first that isn't 0. 2: it couldn't run.
#
# What is checked: the files as they are now, uncommitted and new ones too (not the git-ignored ones), as one commit in a
# copy. The clone is only read. The tests run without a network and see nothing of this computer.
# What is kept, in podman's own storage: the images localhost/caelestia4-ci:lint and :qml (Arch with the packages) and
# the volume caelestia4-ci-builds (Quickshell, libcava, M3Shapes, the plugin, the native module, ccache). As in qml.yml
# each is made again when what it is made from changes, and all of it every week, since Arch rolls: that takes a few
# minutes and the network. (And two empty lock files in $XDG_RUNTIME_DIR.) Everything else is gone when this ends,
# also with Ctrl+C or when its terminal is closed. (After a kill -9 the tests run to their end by themselves, and a
# folder c4-ci.* stays in /tmp.)
# Not the same as on GitHub: the network (the tests have one there), the processor, GitHub's own variables (GITHUB_*), and
# Arch, which may be up to a week older here (--fresh).
set -euo pipefail
shopt -s inherit_errexit # a failure in $(...) is one too

base=docker.io/library/archlinux:base-devel
image=localhost/caelestia4-ci
volume=caelestia4-ci-builds

die() { echo "local: $*" >&2; exit 2; }
usage() { sed -n '/^#   tools/,/^# Exit/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

job="" cores=4 fresh=0 clean=0 args=()
while [[ $# -gt 0 ]]; do
  case $1 in
    lint | qml | all) [[ -z $job ]] || die "one of lint, qml and all"; job=$1 ;;
    --cores) [[ ${2:-} =~ ^[1-9][0-9]{0,3}$ ]] || die "--cores needs a number from 1"; cores=$2; shift ;;
    --fresh) fresh=1 ;;
    --clean) clean=1 ;;
    -h | --help) usage; exit 0 ;;
    --) shift; args=("$@"); break ;;
    *) usage >&2; die "unknown argument '$1'" ;;
  esac
  shift
done
[[ ${job:=all} != all || ${#args[@]} -eq 0 ]] || die "arguments after -- are for one check: say lint or qml"

[[ $(id -u) -ne 0 ]] || die "run it as your normal user, not as root"
for t in podman git flock; do
  command -v "$t" >/dev/null || die "$t is not installed. This needs podman (package: podman; no service to start, no root), git and flock (util-linux)"
done

# An image another one has taken the place of (only this script's, and none that is in use)
prune() { podman image prune -f --filter label=caelestia4-ci.key >/dev/null 2>&1 || true; }

if ((clean)); then
  for i in "$image:lint" "$image:qml"; do ! podman image exists "$i" || podman rmi "$i" >/dev/null; done
  prune
  ! podman volume exists "$volume" || podman volume rm "$volume" >/dev/null
  echo "local: removed the images and the builds ($base stays: podman rmi $base)"
  exit 0
fi

top=$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel) || die "not in a git clone"
cd "$top"

# ---- the end, however it comes: no process, container or folder stays
tmp=$(mktemp -d "${TMPDIR:-/tmp}/c4-ci.XXXXXX")
run=c4-ci-${tmp##*.} # the containers' names start with it
pid=""
cleanup() {
  trap '' INT TERM HUP PIPE
  local i
  # First what could still start a container, then the containers
  if [[ -n $pid ]]; then
    kill -TERM -- "-$pid" 2>/dev/null || true
    for ((i = 0; i < 100; i++)); do kill -0 -- "-$pid" 2>/dev/null || break; sleep 0.1; done
    kill -KILL -- "-$pid" 2>/dev/null || true
  fi
  podman ps -aq --filter "name=^$run-" 2>/dev/null | xargs -r podman rm -f -t 0 >/dev/null 2>&1 || true
  prune
  rm -rf -- "${tmp:?}"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 141' PIPE
trap 'exit 143' TERM

# ---- the source: the files of a folder as they are now, as one commit in a pack. git writes nothing in the clone: the
# index and the new objects are temporary ones
snapshot() { # snapshot FOLDER NAME: $tmp/in/NAME.pack and NAME.commit
  local index objects tree commit
  index=$(git -C "$1" rev-parse --path-format=absolute --git-path index)
  objects=$(git -C "$1" rev-parse --path-format=absolute --git-path objects)
  cp -- "$index" "$tmp/$2.index"
  (
    cd "$1"
    export GIT_INDEX_FILE=$tmp/$2.index GIT_OBJECT_DIRECTORY=$tmp/objects GIT_ALTERNATE_OBJECT_DIRECTORIES=$objects
    export GIT_AUTHOR_NAME=local GIT_AUTHOR_EMAIL=local GIT_COMMITTER_NAME=local GIT_COMMITTER_EMAIL=local
    export GIT_AUTHOR_DATE="1700000000 +0000" GIT_COMMITTER_DATE="1700000000 +0000"
    git add -A
    if [[ -e $tmp/in/shapes.commit ]]; then git update-index --cacheinfo "160000,$(<"$tmp/in/shapes.commit"),$submodule"; fi
    tree=$(git write-tree)
    commit=$(git commit-tree -m "The files as they are" "$tree")
    git rev-list --objects "$commit" | git pack-objects -q --stdout >"$tmp/in/$2.pack"
    echo "$commit" >"$tmp/in/$2.commit"
  )
}
submodule=dots/.config/quickshell/ii/modules/common/widgets/shapes
in_copy() { GIT_ALTERNATE_OBJECT_DIRECTORIES=$tmp/objects git "$@"; }
id_of() { in_copy rev-parse --verify "$commit:$1"; } # what is in a file or folder, as one number
hash() { sha256sum | cut -c1-16; }

# ---- in the container: these functions are sent there as text (declare -f) and run by its bash as root
work=/__w/caelestia_4/caelestia_4 # GitHub's folder
user=(runuser -u builder -- env HOME=/home/builder)
qml=/home/builder/.local/lib/qt6/qml
builds="" # this image's folder in the volume (in_box)

box_deps() { # box_deps lint|qml: the packages, from the two files that say which
  mkdir -p "$work" && cd "$work"
  tar -x
  pacman-key --init
  pacman-key --populate archlinux
  C4_CI_LOCAL=1 tools/ci/arch-deps.sh "$1"
  cd /
  rm -rf "$work" /var/cache/pacman/pkg/*
}
box_source() { # the checkout, as builder's
  local n to
  mkdir -p /tmp/in "$work"
  tar -x -C /tmp/in
  chown -R builder: /tmp/in "$work"
  for n in source shapes; do
    [[ -e /tmp/in/$n.pack ]] || continue
    to=$work; [[ $n == source ]] || to=$work/$submodule
    "${user[@]}" git init -q "$to"
    "${user[@]}" git -C "$to" index-pack --stdin <"/tmp/in/$n.pack" >/dev/null
    "${user[@]}" git -C "$to" checkout -q --detach "$(<"/tmp/in/$n.commit")"
  done
  rm -rf /tmp/in
  cd "$work"
}
# The steps of qml.yml, in its order: each build_X leaves its result in $1, each install_X puts it in place from there
build_pinned() { "${user[@]}" tools/ci/build-pinned-deps.sh /home/builder/pinned-root && cp -a /home/builder/pinned-root/. "$1"; }
install_pinned() { cp -dR --preserve=mode,timestamps "$1/." / && ldconfig; }
build_quickshell() {
  "${user[@]}" bash -c 'set -euo pipefail
    mkdir -p ~/qs-build ~/qs-pkg
    git ls-files -z packaging/caelestia4-quickshell | xargs -0 cp -t ~/qs-build
    cd ~/qs-build && PKGDEST=~/qs-pkg makepkg --nodeps --noconfirm'
  cp /home/builder/qs-pkg/caelestia4-quickshell-[0-9]*.pkg.tar.zst "$1"
}
install_quickshell() { pacman -U --noconfirm "$1"/*.pkg.tar.zst >/tmp/pacman.log 2>&1 || { cat /tmp/pacman.log; return 1; }; }
build_plugin() {
  # ccache as in qml.yml, which says why each of these. Its folder is this image's own, so of the list there (what the
  # objects are made from) only the pinned libraries and the names of the plugin's own files can change
  local ccache=$builds/ccache
  mkdir -p "$ccache"
  chown -R builder: "$ccache"
  {
    find "$builds" -maxdepth 1 -name 'pinned-*' | LC_ALL=C sort
    git ls-tree -r --name-only HEAD third_party/caelestia-shell/plugin | grep -vE '\.(cpp|qml)$'
  } >/home/builder/ccache.inputs
  "${user[@]}" CMAKE_CXX_COMPILER_LAUNCHER=ccache CCACHE_DIR="$ccache" CCACHE_EXTRAFILES=/home/builder/ccache.inputs \
    CCACHE_MAXSIZE=1G CCACHE_DEPEND=1 CCACHE_SLOPPINESS=pch_defines,time_macros CCACHE_NOINODECACHE=1 \
    tools/build-caelestia-plugin.sh
  cp -a "$qml/Caelestia" "$1"
}
install_plugin() { "${user[@]}" mkdir -p "$qml" && rm -rf "$qml/Caelestia" && cp -a "$1/Caelestia" "$qml"; }
build_native() { "${user[@]}" tools/build-caelestia4-native.sh && cp -a "$qml/Caelestia4" "$1"; }
install_native() { "${user[@]}" mkdir -p "$qml" && rm -rf "$qml/Caelestia4" && cp -a "$1/Caelestia4" "$qml"; }

box_build() { # box_build NAME-KEY...: the ones that aren't in the volume yet, each there whole or not at all
  local b n
  # Another image's builds, what a stopped run left, and all but the last few plugins (one for every changed translation)
  find /builds -mindepth 1 -maxdepth 1 ! -path "$builds" -exec rm -rf {} +
  mkdir -p "$builds"
  rm -rf "$builds"/new
  find "$builds" -maxdepth 1 -name 'plugin-*' -printf '%T@ %p\n' | sort -rn | tail -n +5 | cut -d' ' -f2 | xargs -r rm -rf
  box_source
  for b in "$@"; do
    n=${b%-*}
    if [[ ! -e $builds/$b ]]; then
      echo "== building: $n"
      mkdir "$builds/new"
      "build_$n" "$builds/new"
      touch "$builds/new"
      mv "$builds/new" "$builds/$b"
    fi
    "install_$n" "$builds/$b"
  done
}
box_test() { # box_test lint|qml BUILDS ARG...
  local job=$1 b
  box_source
  for b in $2; do "install_${b%-*}" "$builds/$b"; done
  shift 2
  chown -R builder: /home/builder
  exec "${user[@]}" "tools/ci-$job.sh" "$@"
}

# in_box NAME CORES IMAGE [PODMAN OPTION...] -- FUNCTION ARG...: runs one of the box_ functions in a new container.
# taskset: the tests count the cores they may use. The runner's limit by time (--cpus) doesn't show in that count, and
# not every system lets a user set it
in_box() {
  local name=$run-$1 on=$2 from=$3 options=()
  shift 3
  while [[ $1 != -- ]]; do options+=("$1"); shift; done
  shift
  podman run -i --name "$name" --sig-proxy=false --log-driver=none "${options[@]}" \
    -e CI=true -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=safe.directory -e 'GIT_CONFIG_VALUE_0=*' \
    ${C4_TEST_JOBS:+-e "C4_TEST_JOBS=$C4_TEST_JOBS"} "$from" taskset -c "$on" bash -c "set -euo pipefail
      $(declare -p work user qml submodule)
      builds=/builds/$build_of
      $(declare -f box_deps box_source box_build box_test build_{pinned,quickshell,plugin,native} install_{pinned,quickshell,plugin,native})
      \"\$@\"" box "$@"
}

# ---- one check: the image, the builds (qml), the tests
prepare_image() { # prepare_image lint|qml CORES: sets $id
  local key old="" was="" base_was base_is
  key=$({ date -u +%G-W%V; echo "$base"; declare -f box_deps; id_of tools/ci/arch-deps.sh
    [[ $1 == lint ]] || id_of packaging/caelestia4-quickshell/PKGBUILD; } | hash)
  if podman image exists "$image:$1"; then
    read -r old was < <(podman image inspect --format '{{.Id}} {{index .Labels "caelestia4-ci.key"}}' "$image:$1")
  fi
  id=$old
  [[ $was != "$key" || $fresh == 1 ]] || return 0
  echo "== preparing the image: Arch's packages for $1 (once a week, or when they change)"
  base_was=$(podman image inspect --format '{{.Id}}' "$base" 2>/dev/null) || base_was=""
  in_copy archive "$commit" tools/ci/arch-deps.sh packaging/caelestia4-quickshell/PKGBUILD >"$tmp/deps-$1.tar"
  in_box "$1-image" "$2" "$base" --pull=newer -- box_deps "$1" <"$tmp/deps-$1.tar"
  id=$(podman commit -q --change "LABEL caelestia4-ci.key=$key" --change "CMD bash" "$run-$1-image" "$image:$1")
  podman rm "$run-$1-image" >/dev/null
  # The base image this one takes the place of, unless something uses it (the script's own old one: prune, at the end)
  base_is=$(podman image inspect --format '{{.Id}}' "$base")
  [[ -z $base_was || $base_was == "$base_is" ]] || podman rmi "$base_was" >/dev/null 2>&1 || true
}
prepare_builds() { # prepare_builds CORES: sets $builds_wanted and $build_of (their folder in the volume: the image's)
  local pinned quickshell plugin native at b missing=0
  pinned=$({ id_of tools/ci/build-pinned-deps.sh; declare -f build_pinned; } | hash)
  quickshell=$({ id_of packaging/caelestia4-quickshell; declare -f build_quickshell; } | hash)
  plugin=$({ echo "$pinned"; id_of third_party/caelestia-shell/plugin; id_of third_party/caelestia-shell/CMakeLists.txt
    id_of tools/i18n; id_of tools/build-caelestia-plugin.sh; declare -f build_plugin; } | hash)
  native=$({ id_of native/caelestia4; id_of tools/build-caelestia4-native.sh; declare -f build_native; } | hash)
  build_of=${id:0:16}
  builds_wanted=("pinned-$pinned" "quickshell-$quickshell" "plugin-$plugin" "native-$native")
  podman volume exists "$volume" || podman volume create "$volume" >/dev/null
  at=$(podman volume inspect --format '{{.Mountpoint}}' "$volume")
  for b in "${builds_wanted[@]}"; do [[ -e $at/$build_of/$b ]] || missing=1; done
  ((missing)) || return 0
  in_box qml-builds "$1" "$id" --rm --pull=never -v "$volume:/builds" -- box_build "${builds_wanted[@]}" <"$tmp/in.tar"
}
check() { # check lint|qml CORES
  local began=$SECONDS lock=${XDG_RUNTIME_DIR:-/tmp}/caelestia4-ci-$UID-$1.lock id="" build_of="" builds_wanted=() network
  exec 9>"$lock"
  flock -n 9 || { echo "== waiting for another local.sh, which is preparing the same"; flock 9; }
  # (podman must not inherit the lock: a process it leaves for the next one to use would keep it)
  { prepare_image "$1" "$2"; [[ $1 == lint ]] || prepare_builds "$2"; } 9>&-
  exec 9>&-
  : >"$tmp/prepared-$1"
  ((SECONDS - began < 3)) || echo "== prepared in $((SECONDS - began)) s"
  network=(--network none)
  [[ $1 == lint ]] || network+=(-v "$volume:/builds:ro")
  in_box "$1" "$2" "$id" --rm --pull=never "${network[@]}" -- box_test "$1" "${builds_wanted[*]}" "${args[@]}" <"$tmp/in.tar"
}

# ---- all of it
main() {
  local why commit free=() ranges r c names i n on pids=() rc=0 how said=() all
  why=$(podman info 2>&1 >/dev/null) || die "podman doesn't work for this user (rootless podman needs a range for you in /etc/subuid and /etc/subgid: man podman, Rootless mode):
$why"
  mkdir "$tmp/in" "$tmp/objects"
  if [[ $job != lint ]]; then # GitHub's lint job doesn't have it either
    [[ -e $submodule/.git ]] || die "the submodule isn't there: git submodule update --init"
    snapshot "$submodule" shapes
  fi
  snapshot . source
  tar -C "$tmp/in" -cf "$tmp/in.tar" .
  commit=$(<"$tmp/in/source.commit")

  # The cores: the first N this may use for one check, the next N for the other
  IFS=, read -ra ranges < <(sed -n 's/^Cpus_allowed_list:\t//p' /proc/self/status)
  for r in "${ranges[@]}"; do for ((c = ${r%-*}; c <= ${r#*-}; c++)); do free+=("$c"); done; done
  names=("$job"); [[ $job != all ]] || names=(lint qml)
  ((cores * ${#names[@]} <= ${#free[@]})) || cores=$((${#free[@]} / ${#names[@]}))
  ((cores)) || cores=1

  for i in "${!names[@]}"; do
    n=${names[i]}
    on=$(IFS=,; echo "${free[*]:i * cores % ${#free[@]}:cores}")
    if [[ $job == all ]]; then (check "$n" "$on" 2>&1 | sed -u "s/^/$n | /") &
    else check "$n" "$on" & fi
    pids+=($!)
  done
  for i in "${!names[@]}"; do
    r=0 how=OK; wait "${pids[i]}" || r=$?
    if [[ $r != 0 && -e $tmp/prepared-${names[i]} ]]; then how="FAILED (exit $r)"
    elif [[ $r != 0 ]]; then how="NOT RUN (it couldn't be prepared: see above; this part needs the network)" r=2; fi
    said+=("${names[i]} $how")
    if [[ $r != 0 && ($rc == 0 || $r == 1) ]]; then rc=$r; fi
  done
  printf -v all '%s, ' "${said[@]}"
  echo "local: ${all%, } in $SECONDS s"
  exit "$rc"
}
# set -m: in a process group of its own, so Ctrl+C comes to this script alone, which ends all of it. This script itself
# only waits: bash forgets a Ctrl+C that comes while it runs a command which then ends as if nothing was
{ # (read as a whole before it starts, so a change to this file meanwhile, as by a git checkout, does nothing)
  set -m
  (trap - INT TERM HUP PIPE EXIT; set +m; main) </dev/null &
  pid=$!
  set +m
  rc=0
  wait "$pid" || rc=$?
  exit "$rc"
}
