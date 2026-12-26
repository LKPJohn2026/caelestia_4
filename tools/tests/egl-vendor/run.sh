#!/usr/bin/env bash
# caelestia4: the shell's start script (dots/.config/quickshell/ii/scripts/caelestia4/shell-start.sh) lists only NVIDIA's
# EGL vendor when the compositor renders on NVIDIA (every card NVIDIA's, or the first device of AQ_DRM_DEVICES) and
# the loaded module matches the installed libEGL_nvidia and egl-wayland's platform file is there; otherwise glvnd's
# default list stays. Also the variables it sets for NVIDIA alone (FFmpeg's decoders, __GL_CPMM). Runs it on made-up
# /sys, vendor, lib and platform dirs (its test hooks) with env -i and CAELESTIA4_SHELL_START_DRYRUN=1: nothing is started.
# Usage: tools/tests/egl-vendor/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
script="$repo/dots/.config/quickshell/ii/scripts/caelestia4/shell-start.sh"
fails=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fails=$((fails + 1)); }

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

# sys trees: nv (one NVIDIA card), hy (AMD card1 + NVIDIA card2), each with connector dirs to be skipped
mksys() { # name card:vendor...
  local s="$t/$1"; shift
  mkdir -p "$s/module/nvidia" "$s/module/nvidia_drm"
  echo 1.2.3 >"$s/module/nvidia/version"
  local cv
  for cv in "$@"; do
    mkdir -p "$s/class/drm/${cv%%:*}/device" "$s/class/drm/${cv%%:*}-conn"
    echo "${cv#*:}" >"$s/class/drm/${cv%%:*}/device/vendor"
  done
}
mksys nv card0:0x10de
mksys hy card1:0x1002 card2:0x10de
mkdir -p "$t/lib" "$t/vendor" "$t/mesaonly" "$t/dev" "$t/platform" "$t/empty"
: >"$t/lib/libEGL_nvidia.so.1.2.3"
printf '{"ICD": {"library_path": "libEGL_nvidia.so.0"}}\n' >"$t/vendor/10_nvidia.json"
printf '{"ICD": {"library_path": "libEGL_mesa.so.0"}}\n' >"$t/vendor/50_mesa.json"
cp "$t/vendor/50_mesa.json" "$t/mesaonly/"
printf '{"ICD": {"library_path": "libnvidia-egl-wayland.so.1"}}\n' >"$t/platform/10_nvidia_wayland.json"
: >"$t/dev/card1"; : >"$t/dev/card2"
ln -s card2 "$t/dev/nv"  # like the dgpu udev rule's /dev/dri/nvidia-dgpu

run() { # sys [VAR=value...]: the start script's dry-run output
  local sys=$1; shift
  env -i PATH="$PATH" CAELESTIA4_TEST_SYS="$t/$sys" CAELESTIA4_TEST_VENDORD="${VENDORD:-$t/vendor}" \
    CAELESTIA4_TEST_LIBDIRS="$t/lib" CAELESTIA4_TEST_PLATFORMD="${PLATFORMD:-$t/platform}" CAELESTIA4_SHELL_START_DRYRUN=1 "$@" sh "$script"
}
nvjson="__EGL_VENDOR_LIBRARY_FILENAMES=$t/vendor/10_nvidia.json"
check() { # name expected-egl-line-or-empty sys [VAR=value...]
  local name=$1 want=$2; shift 2
  local got; got=$(run "$@" | grep '^__EGL_VENDOR_LIBRARY_FILENAMES=' || true)
  if [[ "$got" == "$want" ]]; then ok "$name"; else bad "$name: got '$got', want '$want'"; fi
}

if sh -n "$script"; then ok "sh -n"; else bad "sh -n"; fi
check "(a) every card NVIDIA, no AQ_DRM_DEVICES: NVIDIA only" "$nvjson" nv
check "(b) AMD + NVIDIA, no AQ_DRM_DEVICES: default list" "" hy
check "(c) AMD + NVIDIA, AQ_DRM_DEVICES -> NVIDIA (symlink): NVIDIA only" "$nvjson" hy AQ_DRM_DEVICES="$t/dev/nv"
check "(c2) NVIDIA first of two devices: NVIDIA only" "$nvjson" hy AQ_DRM_DEVICES="$t/dev/card2:$t/dev/card1"
check "(d) AMD first, then NVIDIA: default list" "" hy AQ_DRM_DEVICES="$t/dev/card1:$t/dev/card2"
check "(d2) AQ_DRM_DEVICES that doesn't resolve to a card: default list" "" hy AQ_DRM_DEVICES="$t/dev/missing"
rm -r "$t/nv/module/nvidia_drm"
check "(e) no nvidia_drm: default list" "" nv
mkdir "$t/nv/module/nvidia_drm"
VENDORD="$t/mesaonly" check "(f) no NVIDIA vendor json: default list" "" nv
PLATFORMD="$t/empty" check "(p) no egl-wayland platform file: default list" "" nv
check "(g) a value the user set is kept" "__EGL_VENDOR_LIBRARY_FILENAMES=/x.json" nv __EGL_VENDOR_LIBRARY_FILENAMES=/x.json
check "(g2) a user's __EGL_VENDOR_LIBRARY_DIRS: nothing set" "" nv __EGL_VENDOR_LIBRARY_DIRS=/x
check "(o) CAELESTIA4_EGL_VENDOR=off: default list" "" nv CAELESTIA4_EGL_VENDOR=off
check "(o2) CAELESTIA4_EGL_VENDOR=auto: NVIDIA only" "$nvjson" nv CAELESTIA4_EGL_VENDOR=auto
echo 1.2.4 >"$t/nv/module/nvidia/version"
check "(h) module 1.2.4, libEGL_nvidia 1.2.3 (update before reboot): default list" "" nv
: >"$t/nv/module/nvidia/version"
check "(h2) no module version: default list" "" nv
echo 1.2.3 >"$t/nv/module/nvidia/version"

out=$(run nv)
if grep -qx 'QT_FFMPEG_DECODING_HW_DEVICE_TYPES=cuda' <<<"$out" && grep -qx 'QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=cuda' <<<"$out"
then ok "(i) FFmpeg: cuda with the nvidia module"; else bad "(i) FFmpeg: cuda with the nvidia module"; fi

cpmm() { # name expected-line-or-empty sys [VAR=value...]
  local name=$1 want=$2 got; shift 2
  got=$(run "$@" | grep '^__GL_CPMM=' || true)
  if [[ "$got" == "$want" ]]; then ok "$name"; else bad "$name: got '$got', want '$want'"; fi
}
cpmm "(j) NVIDIA: the driver's trim thread is off" "__GL_CPMM=0" nv
cpmm "(j2) AMD + NVIDIA: off too" "__GL_CPMM=0" hy
cpmm "(j3) a value the user set is kept" "__GL_CPMM=1" nv __GL_CPMM=1

rm -r "$t/nv/module"
out=$(run nv)
if grep -qx 'QT_FFMPEG_DECODING_HW_DEVICE_TYPES=vaapi' <<<"$out" && grep -qx 'QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=vaapi' <<<"$out"
then ok "(i2) FFmpeg: vaapi without it"; else bad "(i2) FFmpeg: vaapi without it"; fi
cpmm "(j4) without the nvidia module: not set" "" nv

# the unit's ExecStart (systemd's $$ is a $) runs the script it is given when that is readable
unit="$repo/dots/.config/systemd/user/caelestia4-shell.service"
cmd=$(sed -n "s/^ExecStart=\/bin\/sh -c '\(.*\)' sh %h\/.config\/quickshell\/ii\/scripts\/caelestia4\/shell-start.sh$/\1/p" "$unit")
cmd=${cmd//\$\$/\$}
printf 'echo "started $0"\n' >"$t/start it.sh"
if [[ -n $cmd ]] && [[ $(sh -c "$cmd" sh "$t/start it.sh") == "started $t/start it.sh" ]]
then ok "unit: ExecStart runs shell-start.sh"; else bad "unit: ExecStart runs shell-start.sh (cmd '$cmd')"; fi

if (( fails )); then echo "$fails failed"; exit 1; fi
echo "egl-vendor: OK"
