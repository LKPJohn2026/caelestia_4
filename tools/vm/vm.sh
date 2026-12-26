#!/usr/bin/env bash
# caelestia4: caelestia_4 in a QEMU/KVM virtual machine, to try it before installing it on a real machine, and to test
# it (memory: `memtest`). No root on the host, nothing of the host changed: the VM's files are in
# ~/.cache/caelestia4/vm (the Arch Linux cloud image, checked against its signature) and ~/.local/state/caelestia4/vm.
# The guest is a clean Arch Linux where the repo's own ./install.sh runs unattended, the same as on a real machine.
#
#   tools/vm/vm.sh doctor            what the host lacks, if anything
#   tools/vm/vm.sh try [--dev]       image -> install (about an hour, once) -> the session in a window
#   tools/vm/vm.sh install [--dev]   the same without the window    (--dev: this working tree, not GitHub's main)
#   tools/vm/vm.sh run               the installed VM in a window   (--headless: no window)
#   tools/vm/vm.sh sync              a --dev VM that is running: this working tree's configs again, the shell restarted
#   tools/vm/vm.sh memtest [--quick] the memory test (docs/vm.md), on a throwaway copy of the installed VM
#   tools/vm/vm.sh report DIR        a run's report again
#   tools/vm/vm.sh smoke [--from DIR] [--quick]  does this tree install and work on a clean machine? In a VM of its own
#   tools/vm/vm.sh ssh [command] | status | logs [install|console|shell] | stop
#   tools/vm/vm.sh reset             back to freshly installed       (--pristine: back to before the install)
#   tools/vm/vm.sh destroy           remove the VM                   (--cache: and the downloaded image)
# --name N before the command: another VM beside the default one. docs/vm.md has the rest.
#
# What the guest can reach: the internet and, like any program of this account, the host's network and the services
# listening on the host's loopback (QEMU's user-mode network). It builds AUR packages. The host reaches it by ssh on a
# 127.0.0.1 port, with a key made for this VM.
set -euo pipefail

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
repo=$(dirname -- "$(dirname -- "$here")")
cache=${XDG_CACHE_HOME:-$HOME/.cache}/caelestia4/vm
state=${XDG_STATE_HOME:-$HOME/.local/state}/caelestia4/vm
image_url=${C4VM_IMAGE_URL:-https://geo.mirror.pkgbuild.com/images/latest/Arch-Linux-x86_64-cloudimg.qcow2}
image=$cache/Arch-Linux-x86_64-cloudimg.qcow2
# arch-boxes' key (tools/vm/arch-boxes.asc, from its README): the image's signature has to be made by it
key_fpr=1B9A16984A4E8CB448712D2AE0B78BF4326C6F8F
qemu=${C4VM_QEMU:-qemu-system-x86_64}
disk_size=40G
guest_user=arch
# Who the VM's key logs in as, and what the first boot sets up. The smoke test's VM (smoke.sh) differs in both: its
# key is root's, so that the account's own sudo can ask for its password
ssh_login=$guest_user
user_data=$here/user-data.in
qemu_extra=()

name=default
[[ ${1:-} == --name ]] && { name=${2:?--name needs a name}; shift 2; }
[[ $name =~ ^[a-z0-9][a-z0-9_-]{0,30}$ ]] || { echo "--name: lower-case letters, digits, - and _ only." >&2; exit 2; }
vm=$state/$name
[[ ! -f $vm/smoke ]] || ssh_login=root

die_rc=1
die() { echo "vm.sh: $*" >&2; exit "$die_rc"; }
note() { echo ":: $*"; }
# Text from the guest, before it reaches this terminal: printable characters only
clean() { LC_ALL=C tr -cd '[:print:]\n\t'; }
stage() { cat "$vm/stage" 2>/dev/null || echo none; }
set_stage() { echo "$1" >"$vm/stage"; }
conf() { sed -n "s/^$1=//p" "$vm/vm.conf" 2>/dev/null | tail -n 1; }
set_conf() { echo "$1=$2" >>"$vm/vm.conf"; }

usage() {
  sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed -e '$d' -e 's/^# \{0,1\}//'
  exit 2
}

# --- the host ---------------------------------------------------------------------------------------------------------

doctor() {
  local bad=0 c window=${1:-yes}
  miss() { echo "missing: $*"; bad=1; }
  for c in "$qemu" qemu-img mformat mcopy ssh ssh-keygen curl gpg python3 socat flock setsid; do
    command -v "$c" >/dev/null || miss "$c"
  done
  if command -v "$qemu" >/dev/null; then
    grep -q '"virtio-vga"' < <("$qemu" -device help 2>/dev/null) || miss "QEMU's virtio-vga device"
    [[ $window == no ]] || grep -qx -e gtk -e sdl < <("$qemu" -display help 2>/dev/null) || miss "a QEMU window (gtk or sdl display)"
  fi
  [[ -r /dev/kvm && -w /dev/kvm ]] || miss "/dev/kvm (hardware virtualisation off in the firmware, or this account not allowed to use it)"
  [[ $window == no || -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]] || miss "a desktop session for the window (or --headless)"
  if [[ $bad -ne 0 ]]; then
    command -v pacman >/dev/null && echo "On Arch: sudo pacman -S --needed qemu-desktop mtools openssh socat"
    return 1
  fi
  mkdir -p "$state"
  local free_gb
  free_gb=$(df -BG --output=avail "$state" | tail -n 1 | tr -dc 0-9)
  [[ $free_gb -ge 45 ]] || echo "warning: ${free_gb} GB free in $state; an installed VM takes about 25 GB."
}

fetch_image() {
  [[ -f $image ]] && return
  local tmp gnupg status
  mkdir -p "$cache"
  note "downloading the Arch Linux cloud image (about 550 MB)"
  for tmp in "" .sig; do
    curl --fail --location --proto '=https' --progress-bar -o "$image$tmp.part" "$image_url$tmp" || die "download failed: $image_url$tmp"
  done
  gnupg=$(mktemp -d)
  chmod 700 "$gnupg"
  gpg --homedir "$gnupg" --batch --quiet --import "$here/arch-boxes.asc" 2>/dev/null
  status=$(gpg --homedir "$gnupg" --batch --status-fd 1 --verify "$image.sig.part" "$image.part" 2>/dev/null) || true
  rm -rf "$gnupg"
  # VALIDSIG's last field: the primary key that made the signature
  grep -q "^\[GNUPG:\] VALIDSIG .* $key_fpr\$" <<<"$status" || {
    rm -f "$image.part" "$image.sig.part"
    die "the image's signature isn't arch-boxes' (or its key in tools/vm/arch-boxes.asc has expired): nothing kept."
  }
  rm -f "$image.sig.part"
  chmod 0444 "$image.part"
  mv "$image.part" "$image"
  note "image verified (signed by arch-boxes)"
}

# The VM's folder: its ssh key, the cloud-init seed (who logs in, with which key) and the disk, a layer over the image
# The stage file is written last: a folder without one is half-made and is made again. A step that fails leaves no
# folder behind
create_vm() {
  [[ -f $vm/stage ]] && return
  fetch_image
  mkdir -p "$vm"
  chmod 0700 "$vm"
  lock
  [[ -f $vm/stage ]] && return
  rm -f "$vm/id_ed25519" "$vm/id_ed25519.pub"
  local rc=0
  # (a subshell that is not part of a || list: errexit works in it)
  local -
  set +e
  (
    set -e
    make_vm_files "$vm/disk.qcow2"
  )
  rc=$?
  if [[ $rc -ne 0 ]]; then
    rm -rf "${vm:?}"
    die "the VM '$name' couldn't be made (nothing of it is kept)."
  fi
  set_stage created
}

# make_vm_files DISK: the VM's key, its seed and its first disk
make_vm_files() {
  ssh-keygen -q -t ed25519 -N '' -C "c4vm-$name" -f "$vm/id_ed25519"
  make_seed
  qemu-img create -q -f qcow2 -F qcow2 -b "$image" "$1" "$disk_size"
}

make_seed() {
  local tmp
  tmp=$(mktemp -d)
  sed "s|@SSH_PUBKEY@|$(<"$vm/id_ed25519.pub")|" "$user_data" >"$tmp/user-data"
  printf 'instance-id: c4vm-%s-%s\nlocal-hostname: c4vm\n' "$name" "$(date +%s)" >"$tmp/meta-data"
  rm -f "$vm/seed.img" "$vm/known_hosts"
  mformat -i "$vm/seed.img" -C -f 1440 -v CIDATA ::
  mcopy -oi "$vm/seed.img" "$tmp/user-data" "$tmp/meta-data" ::
  rm -rf "$tmp"
}

# --- QEMU -------------------------------------------------------------------------------------------------------------

qemu_pid() {
  local pid
  pid=$(cat "$vm/qemu.pid" 2>/dev/null) || return 1
  [[ -n $pid ]] && grep -qa "c4vm-$name" "/proc/$pid/cmdline" 2>/dev/null && echo "$pid"
}
running() { qemu_pid >/dev/null; }

lock() {
  exec 8>"$vm/lock"
  flock -n 8 || die "another vm.sh is working on the VM '$name'."
}

# start_vm DISK window|headless CPUS MEM_G [install]: (install: disk writes aren't synced, a crash loses the disk)
gpu=soft gpu_used="" display="" res=1920x1080 net=on
start_vm() {
  local disk=$1 mode=$2 cpus=$3 mem=$4 unsafe=${5:+,cache=unsafe} port envs=() args restrict=""
  running && die "the VM '$name' is running (tools/vm/vm.sh stop)."
  [[ $res =~ ^[0-9]{3,5}x[0-9]{3,5}$ ]] || die "--res: WIDTHxHEIGHT"
  [[ $net == off ]] && restrict=,restrict=on
  port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  echo "$port" >"$vm/ssh.port"
  args=(-name "c4vm-$name" -machine "q35,accel=kvm" -cpu host -smp "$cpus" -m "${mem}G"
    -drive "file=$disk,if=virtio,format=qcow2,discard=unmap$unsafe"
    -drive "file=$vm/seed.img,if=virtio,format=raw,readonly=on"
    -nic "user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:$port-:22$restrict"
    -device virtio-rng-pci -device virtio-keyboard-pci -device virtio-tablet-pci
    -serial "file:$vm/console.log" -monitor "unix:$vm/monitor.sock,server=on,wait=off" -pidfile "$vm/qemu.pid" -vga none "${qemu_extra[@]}")
  # The guest's graphics. soft (the default): drawn by the guest's CPUs, works everywhere, slower. virgl, only when
  # asked for and in a window: by the host's GPU through Mesa (not NVIDIA's own driver). The guest's drawing commands
  # are then read by the host's QEMU, which is less of a wall between the two
  gpu_used=soft
  if [[ $mode == headless ]]; then
    args+=(-device "virtio-vga,xres=${res%x*},yres=${res#*x}" -display none)
  else
    [[ -n $display ]] || { grep -qx gtk < <("$qemu" -display help) && display=gtk || display=sdl; }
    if [[ $gpu == virgl ]]; then
      grep -q '"virtio-vga-gl"' < <("$qemu" -device help 2>/dev/null) || die "--gpu virgl: this QEMU has no virtio-vga-gl device."
      gpu_used=virgl
      args+=(-device "virtio-vga-gl,xres=${res%x*},yres=${res#*x}" -display "$display,gl=on")
      [[ -e /usr/share/glvnd/egl_vendor.d/50_mesa.json ]] && envs=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json)
    else
      args+=(-device "virtio-vga,xres=${res%x*},yres=${res#*x}" -display "$display,gl=off")
    fi
  fi
  rm -f "$vm/qemu.pid"
  # (8: this script's lock, not QEMU's to keep)
  env "${envs[@]}" setsid -f "$qemu" "${args[@]}" </dev/null >"$vm/qemu.log" 2>&1 8>&-
  for _ in {1..50}; do
    running && return
    sleep 0.2
  done
  clean <"$vm/qemu.log" >&2
  die "QEMU didn't start."
}

# ssh into the guest with this VM's key and nothing of the user's ssh setup: no config file, no agent and none of its
# keys, nothing forwarded, no shared connection
gssh() {
  ssh -F /dev/null -p "$(<"$vm/ssh.port")" -i "$vm/id_ed25519" -o IdentitiesOnly=yes -o IdentityAgent=none \
    -o ForwardAgent=no -o ForwardX11=no -o ClearAllForwardings=yes -o ControlMaster=no -o ControlPath=none \
    -o UserKnownHostsFile="$vm/known_hosts" -o StrictHostKeyChecking=accept-new \
    -o BatchMode=yes -o ConnectTimeout=5 -o LogLevel=ERROR "$ssh_login@127.0.0.1" "$@"
}

# wait_ssh SECONDS
wait_ssh() {
  local end=$((SECONDS + $1))
  until gssh true 2>/dev/null; do
    running || die "the VM stopped (tools/vm/vm.sh logs console)."
    [[ $SECONDS -lt $end ]] || { tail -n 40 "$vm/console.log" | clean >&2; die "no ssh after $1 s (the console's last lines are above)."; }
    sleep 2
  done
}

reboot_vm() {
  gssh 'sudo systemctl reboot' 2>/dev/null || true
  sleep 8
  wait_ssh 240
}

monitor() { echo "$1" | socat - "unix-connect:$vm/monitor.sock" >/dev/null 2>&1 || true; }
wait_off() {
  local end=$((SECONDS + $1))
  while running; do
    [[ $SECONDS -lt $end ]] || return 1
    sleep 1
  done
}
# stop_forced=yes afterwards: the guest didn't power off by itself, its disk may not be whole
stop_forced=no
stop_vm() {
  local pid
  stop_forced=no
  running || return 0
  gssh 'sudo systemctl poweroff' 2>/dev/null || true
  wait_off 40 && return
  monitor system_powerdown
  wait_off 30 && return
  stop_forced=yes
  monitor quit
  wait_off 10 && return
  if pid=$(qemu_pid); then kill -KILL "$pid" 2>/dev/null || true; fi
  wait_off 5 || die "QEMU doesn't end (pid ${pid:-?})."
}

# --- the install ------------------------------------------------------------------------------------------------------

# This working tree as a repo of its own: HEAD's history, and every tracked and untracked (not ignored) file as it is
# now. The checkout isn't touched and nothing is committed. (Its submodule stays empty: the installer fetches it)
snapshot() {
  local out=$1 f
  # --no-local: only what HEAD reaches is copied. A plain local clone links the whole object store (other branches,
  # dropped stashes, amended commits). No remote is kept: it would be a path of the host
  # (|| return: a failure counts also where the caller tests the result, which turns errexit off in here)
  # (--no-checkout: the working tree is the only source of files, so one that was deleted, moved or `git rm`ed is out)
  git clone -q --no-local --single-branch --no-tags --no-checkout "$repo" "$out" || return
  git -C "$out" remote remove origin || return
  # (a tracked file deleted in the working tree is still listed, and tar fails on a name that isn't there)
  git -C "$repo" ls-files -z -co --exclude-standard |
    while IFS= read -r -d '' f; do
      if [[ -e $repo/$f || -L $repo/$f ]]; then printf '%s\0' "$f"; fi
    done |
    tar -C "$repo" --null --no-recursion -T - -cf - | tar -xf - -C "$out" || return
  # The index as HEAD has it, the files as they are: git status in the copy shows the working tree's changes
  git -C "$out" reset -q
}

# ship_tree GUEST_DIR
ship_tree() {
  local tmp rc=0
  tmp=$(mktemp -d "$vm/snap.XXXXXX")
  snapshot "$tmp/tree" && tar -C "$tmp/tree" -cf - . | gssh "mkdir -p '$1' && tar --warning=no-timestamp -xf - -C '$1'" || rc=$?
  rm -rf "$tmp"
  [[ $rc -eq 0 ]] || die "this working tree couldn't be copied to the guest."
}

push_guest_files() {
  tar -C "$here" -cf - guest | gssh 'rm -rf ~/.c4vm/guest && mkdir -p ~/.c4vm && tar -xf - -C ~/.c4vm'
}

collect_logs() {
  mkdir -p "$vm/logs"
  gssh 'cat ~/.c4vm/install.out' >"$vm/logs/install.out" 2>/dev/null || true
  gssh 'cat ~/.local/state/caelestia4/install-*.log' >"$vm/logs/install.log" 2>/dev/null || true
  gssh 'journalctl -b --no-pager' >"$vm/logs/journal.txt" 2>/dev/null || true
  gssh 'journalctl --user -b --no-pager' >"$vm/logs/journal-user.txt" 2>/dev/null || true
}

cmd_install() {
  local dev=no branch=main url="" cpus mem=12 timeout=180 verbose=no resume=no
  cpus=$(($(nproc) - 2))
  ((cpus > 16)) && cpus=16
  ((cpus < 2)) && cpus=2
  while [[ $# -gt 0 ]]; do
    case $1 in
      --dev) dev=yes ;;
      --branch) branch=${2:?}; shift ;;
      --repo-url) url=${2:?}; shift ;;
      --install-cpus) cpus=${2:?}; shift ;;
      --install-mem) mem=${2:?}; shift ;;
      --timeout) timeout=${2:?}; shift ;;
      --resume) resume=yes ;;
      -v | --verbose) verbose=yes ;;
      *) die "install: unknown option $1" ;;
    esac
    shift
  done
  doctor no || exit 2
  create_vm
  lock
  case $(stage) in
    installed) note "already installed (tools/vm/vm.sh reset --pristine to install again)."; return ;;
    installing | setup) [[ $resume == yes ]] || die "an install was started and didn't end: install --resume to go on, reset --pristine to start over." ;;
  esac
  # (stopped while sealing, after the disk got its final name)
  if [[ $(stage) == setup && ! -e $vm/disk.qcow2 && -f $vm/installed.qcow2 ]]; then seal; return; fi
  running || start_vm "$vm/disk.qcow2" headless "$cpus" "$mem" install
  note "waiting for the VM (first boot: cloud-init)"
  wait_ssh 240
  gssh 'cloud-init status --wait >/dev/null 2>&1 || true'
  local root_gb
  root_gb=$(gssh "df -BG --output=size / | tail -n 1" | tr -dc 0-9)
  [[ ${root_gb:-0} -ge 30 ]] || die "the guest's disk wasn't grown (${root_gb:-?} GB)."
  push_guest_files
  if [[ $(stage) == created ]]; then
    note "updating the guest (pacman -Syu), then a reboot into its new kernel"
    gssh 'sudo bash ~/.c4vm/guest/prep.sh' 2>&1 | clean | tail -n 3
    reboot_vm
    set_stage prepped
  fi
  if [[ $(stage) == prepped ]]; then
    : >"$vm/vm.conf"
    if [[ $dev == yes ]]; then
      note "copying this working tree to the guest"
      ship_tree /home/$guest_user/caelestia_4
      set_conf source "dev $(git -C "$repo" rev-parse --short HEAD)$(git -C "$repo" diff --quiet HEAD || echo +changes)"
      set_conf guest_repo /home/$guest_user/caelestia_4
      gssh "echo /home/$guest_user/caelestia_4 > ~/.c4vm/workdir"
    else
      # install.sh alone: with no tools/ beside it, it clones the repo itself, as the one-line install does
      gssh 'mkdir -p ~/.c4vm/boot' && gssh 'cat > ~/.c4vm/boot/install.sh' <"$repo/install.sh"
      set_conf source "${url:-GitHub} $branch"
      set_conf guest_repo /home/$guest_user/.local/share/caelestia_4
      gssh "echo /home/$guest_user/.c4vm/boot > ~/.c4vm/workdir; printf 'C4_BRANCH=%s\nC4_REPO_URL=%s\n' '$branch' '$url' > ~/.c4vm/env"
    fi
    set_stage installing
  fi
  if [[ $(stage) == installing ]]; then run_installer "$cpus" "$mem" "$timeout" "$verbose"; fi
  note "setting up the session (autologin, no idle lock, wallpapers)"
  gssh 'bash ~/.c4vm/guest/session-prep.sh' 2>&1 | clean ||
    die "the session setup failed; the VM is still running (tools/vm/vm.sh ssh). Try again: tools/vm/vm.sh install --resume"
  reboot_vm
  wait_session 300 || {
    collect_logs
    die "installed, but the session doesn't start. Logs: $vm/logs; the VM is still running (tools/vm/vm.sh ssh).
  Try again: tools/vm/vm.sh install --resume"
  }
  # The first wallpaper (the shell starts with none), kept in its settings
  gssh '. ~/.c4vm/guest/session-env.sh; qs -c ii ipc call wallpaper set ~/Pictures/Wallpapers/c4vm/wall-1.jpg >/dev/null 2>&1; sleep 20' || true
  note "the session runs; sealing the installed VM"
  stop_vm
  # (the install's disk writes aren't synced: only a guest that powered off by itself has all of them)
  [[ $stop_forced == no ]] || die "the guest didn't power off by itself, so its disk isn't sealed. Try again: tools/vm/vm.sh install --resume"
  seal
}

# The installer, in a unit of the guest's systemd manager, so that it goes on when this script or its ssh ends; then
# its output followed until it has written its result. Stage installing -> setup
run_installer() {
  local cpus=$1 mem=$2 timeout=$3 verbose=$4 seen start=$SECONDS out st rc=""
  # (what install.out already has was printed by an earlier run)
  seen=$(gssh 'cat ~/.c4vm/install.out 2>/dev/null | wc -l' 2>/dev/null | tr -dc 0-9) || true
  seen=${seen:-0}
  if gssh 'systemctl --user is-active -q c4vm-install' 2>/dev/null; then
    note "an install is still running in the guest: following it"
  elif [[ $(gssh 'cat ~/.c4vm/result 2>/dev/null' 2>/dev/null | tr -dc 0-9) == 0 ]]; then
    note "the install in the guest had already ended well"
  else
    note "installing caelestia_4 in the guest with ./install.sh --yes --no-login (about an hour; $cpus CPUs, $mem GB)"
    gssh 'rm -f ~/.c4vm/result; systemctl --user reset-failed c4vm-install 2>/dev/null; systemd-run --user --quiet --unit c4vm-install --collect \
      -p StandardOutput=append:/home/'$guest_user'/.c4vm/install.out -p StandardError=inherit bash ~/.c4vm/guest/run-install.sh' ||
      die "the installer couldn't be started in the guest. Try again: tools/vm/vm.sh install --resume"
  fi
  while :; do
    # (an ssh that fails gives nothing this round; the checks below still run)
    out=$(gssh "tail -n +$((seen + 1)) ~/.c4vm/install.out" 2>/dev/null | clean) || out=""
    if [[ -n $out ]]; then
      seen=$((seen + $(wc -l <<<"$out")))
      if [[ $verbose == yes ]]; then printf '%s\n' "$out"
      else grep '^==> [0-9]' <<<"$out" | sed "s/^==> /   [$(((SECONDS - start) / 60)) min] /" || true; fi
    fi
    # First line: the unit's state. Second: the result, once there is one. Nothing: ssh failed
    st=$(gssh 'systemctl --user is-active c4vm-install; cat ~/.c4vm/result 2>/dev/null' 2>/dev/null | clean) || true
    rc=$(tail -n +2 <<<"$st" | tr -dc 0-9)
    [[ -n $rc ]] && break
    case $st in
      "" | activ* | deactiv*) ;;
      *) rc="it ended without a result"; break ;;
    esac
    running || die "the VM stopped during the install."
    if ((SECONDS - start > timeout * 60)); then
      die "the install hasn't ended after $timeout min; it goes on in the guest. Follow it: tools/vm/vm.sh install --resume"
    fi
    sleep 10
  done
  if [[ $rc != 0 ]]; then
    collect_logs
    tail -n 40 "$vm/logs/install.out" | clean >&2
    echo >&2
    die "the install failed ($rc); the VM is still running. Logs: $vm/logs. Look inside: tools/vm/vm.sh ssh;
  try again: tools/vm/vm.sh install --resume; start over: tools/vm/vm.sh reset --pristine"
  fi
  note "installed ($(((SECONDS - start) / 60)) min)"
  set_stage setup
}

# The install's disk becomes the read-only base, with a fresh layer over it for what is done in the VM. Each step can
# be done again: install --resume ends a sealing that was stopped half-way
seal() {
  if [[ -e $vm/disk.qcow2 ]]; then mv "$vm/disk.qcow2" "$vm/installed.qcow2"; fi
  chmod 0444 "$vm/installed.qcow2"
  rm -f "$vm/run.qcow2"
  qemu-img create -q -f qcow2 -F qcow2 -b "$vm/installed.qcow2" "$vm/run.qcow2"
  set_stage installed
}

# The session is up when the shell answers on its IPC
wait_session() {
  local end=$((SECONDS + $1))
  until gssh '. ~/.c4vm/guest/session-env.sh; systemctl --user is-active -q caelestia4-shell.service && qs -c ii ipc show 2>/dev/null | grep -q "target nexus"' 2>/dev/null; do
    [[ $SECONDS -lt $end ]] || return 1
    sleep 3
  done
}

# --- the memory test --------------------------------------------------------------------------------------------------

# Where the shell is now, as JSON fields: its process and how often systemd restarted it
shell_state() {
  gssh "systemctl --user show caelestia4-shell.service -p MainPID -p NRestarts --value | tr '\n' ' '"
}

# theme_cycles CYCLES: a light/dark change redoes every colour, so that block gets half the cycles, but not fewer than
# the report needs for a verdict (memreport.py's MIN_POINTS) while that many were asked for. scenario.sh has the same rule
theme_cycles() {
  local n=$((($1 + 1) / 2))
  if ((n < 6)); then n=$(($1 < 6 ? $1 : 6)); fi
  echo "$n"
}

# mt_minutes WARMUP CYCLES SETTLE IDLE_S BLOCK...: about how long a run takes. Per block: the seconds one cycle sleeps
# in scenario.sh and a little for its commands, then the settle. 3 minutes for the boot and the rest before the start
mt_minutes() {
  local warmup=$1 cycles=$2 settle=$3 idle_s=$4 b per n w s=180
  shift 4
  for b in "$@"; do
    n=$cycles w=$warmup
    case $b in
      idle | final-idle) s=$((s + idle_s)); continue ;;
      drawers) per=20 ;;
      panels) per=12 ;;
      nexus-window) per=3 ;;
      nexus-pages) per=19 ;;
      theme) per=8 w=1 n=$(theme_cycles "$cycles") ;;
      *) per=5 ;;
    esac
    s=$((s + (w + n) * (per + settle)))
  done
  echo $(((s + 59) / 60))
}

# A run's report. Its text has names that the guest wrote: through clean, with memreport's exit code
show_report() {
  local rc=0
  python3 -I "$here/memreport.py" "$1" | clean || rc=${PIPESTATUS[0]}
  return "$rc"
}

# However the test ends, its VM is stopped and its disk removed
mt_disk="" mt_keep=no
mt_cleanup() {
  trap '' INT TERM
  (stop_vm) || true
  [[ $mt_keep == yes ]] || rm -f "$mt_disk"
  trap - EXIT INT TERM
}

cmd_memtest() {
  local warmup=3 cycles=20 settle=20 idle_s=600 ts dir s0 s1 last="" now st silent=0 complete=true b f list="" rc=0
  local all="idle drawers panels nexus-window nexus-pages wallpaper wallpaper-picker notifications clipboard windows theme final-idle"
  local blocks=$all thp="" mconf=""
  # Exit code 1 is the report's "findings": a test that can't start is 2, one that fails on the way 3
  die_rc=2
  while [[ $# -gt 0 ]]; do
    case $1 in
      # (enough idle marks and theme cycles for a verdict: memreport.py's MIN_POINTS)
      --quick) warmup=2 cycles=8 settle=10 idle_s=240 ;;
      --cycles | --settle | --blocks | --net | --thp | --malloc-conf) [[ $# -ge 2 ]] || die "memtest: $1 needs a value" ;;&
      --cycles) cycles=$2; shift ;;
      --settle) settle=$2; shift ;;
      --blocks) blocks=${2//,/ }; shift ;;
      --net) net=$2; shift ;;
      --thp) thp=$2; shift ;;
      --malloc-conf) mconf=$2; shift ;;
      --keep) mt_keep=yes ;;
      *) die "memtest: unknown option $1" ;;
    esac
    shift
  done
  [[ $cycles =~ ^[1-9][0-9]{0,3}$ && $settle =~ ^(0|[1-9][0-9]{0,3})$ && $net =~ ^(on|off)$ ]] ||
    die "memtest: --cycles N (1 or more), --settle SECONDS, --net on|off"
  [[ -z $thp || $thp =~ ^(always|madvise|never)$ ]] || die "memtest: --thp always|madvise|never"
  [[ -z $mconf || $mconf =~ ^[a-z_]+:[a-z0-9_]+(,[a-z_]+:[a-z0-9_]+)*$ ]] || die "memtest: --malloc-conf key:value,key:value"
  # A block that doesn't exist would be left out without a word
  for b in $blocks; do
    [[ " $all " == *" $b "* ]] || die "memtest: no block '$b' (there are: ${all// /, })"
    list+=" $b"
  done
  blocks=${list# }
  [[ -n $blocks ]] || die "memtest: --blocks a,b,c (there are: ${all// /, })"
  [[ $(stage) == installed ]] || die "the VM '$name' isn't installed yet: tools/vm/vm.sh install."
  doctor no || exit 2
  lock
  running && die "the VM '$name' is running: tools/vm/vm.sh stop first (the test starts its own copy)."
  # A copy of the installed VM that only this run uses: every run starts from the same state. Fixed size, graphics
  # drawn by the guest's CPUs: every texture is then ordinary memory of the process that owns it, and gets counted
  ts=$(date -u +%Y%m%d-%H%M%S)
  mt_disk=$vm/mem-$ts.qcow2
  dir=$vm/reports/$ts
  mkdir -p "$dir"
  die_rc=3
  trap mt_cleanup EXIT
  trap 'exit 130' INT TERM
  qemu-img create -q -f qcow2 -F qcow2 -b "$vm/installed.qcow2" "$mt_disk" || die "the test VM's disk couldn't be made."
  start_vm "$mt_disk" headless 8 8
  note "starting the test VM"
  wait_ssh 240
  wait_session 300 || die "the shell didn't start in the test VM."
  push_guest_files || die "the test's files couldn't be copied to the test VM."
  # No swap (memory that is swapped out isn't counted where it belongs), the Nexus welcome dismissed, no wallpaper
  # upscaling (an AI upscaler on a software GPU: minutes of noise), empty clipboard and notifications; then the shell
  # started again with that, and left alone for a minute
  # --thp: the guest kernel's transparent huge pages (Arch's default: always). With them on, the kernel goes on turning
  # the shell's heap into 2 MB pages, which counts as memory growing while nothing happens; never shows what is left
  [[ -z $thp ]] || gssh "echo $thp | sudo tee /sys/kernel/mm/transparent_hugepage/enabled >/dev/null" || die "couldn't set --thp."
  thp=$(gssh "sed 's/.*\\[\\(.*\\)\\].*/\\1/' /sys/kernel/mm/transparent_hugepage/enabled" | tr -dc a-z) || true
  # --malloc-conf: jemalloc's settings for the shell (MALLOC_CONF in a drop-in for its unit), to compare with the unit's own
  [[ -z $mconf ]] || gssh "mkdir -p ~/.config/systemd/user/caelestia4-shell.service.d
    printf '[Service]\\nEnvironment=MALLOC_CONF=%s\\n' '$mconf' > ~/.config/systemd/user/caelestia4-shell.service.d/zz-memtest-malloc.conf
    systemctl --user daemon-reload" || die "couldn't set --malloc-conf."
  gssh '. ~/.c4vm/guest/session-env.sh
    sudo swapoff -a; echo 0 | sudo tee /sys/module/zswap/parameters/enabled >/dev/null
    mkdir -p ~/.local/state/caelestia4 && echo "{\"done\": true}" > ~/.local/state/caelestia4/nexus-welcome.json
    c=~/.config/illogical-impulse/config.json; t=$(mktemp); jq ".background.wallpaperFit.enable = false" "$c" > "$t" && cat "$t" > "$c"; rm -f "$t"
    cliphist wipe 2>/dev/null; systemctl --user restart caelestia4-shell.service' || true
  wait_session 300 || die "the shell didn't come back in the test VM."
  sleep 60
  s0=$(shell_state) || die "the shell's state can't be read in the test VM."
  # shellcheck disable=SC2086  # the blocks: one argument each
  gssh "rm -rf ~/.c4vm/mt; mkdir -p ~/.c4vm/mt
    systemd-run --user --quiet --collect --unit c4vm-sampler python3 -I ~/.c4vm/guest/memtest/sampler.py --out /home/$guest_user/.c4vm/mt
    systemd-run --user --quiet --collect --unit c4vm-memtest bash ~/.c4vm/guest/memtest/scenario.sh /home/$guest_user/.c4vm/mt $warmup $cycles $settle $idle_s $blocks" ||
    die "the sampler or the scenario didn't start."
  # shellcheck disable=SC2086
  note "running: ${blocks// /, } ($cycles cycles each after $warmup warm-up; about $(mt_minutes "$warmup" "$cycles" "$settle" "$idle_s" $blocks) minutes)"
  local start=$SECONDS
  while :; do
    running || die "the test VM stopped."
    # First line: the state of the scenario's unit. Last: "done", once it has ended by itself. Nothing: ssh failed,
    # which says nothing about the scenario: asked again next round
    st=$(gssh 'systemctl --user is-active c4vm-memtest; test -e ~/.c4vm/mt/done && echo done' 2>/dev/null | clean) || true
    case $st in
      *done) break ;;
      "")
        silent=$((silent + 1))
        [[ $silent -lt 20 ]] || die "the test VM doesn't answer any more."
        ;;
      activ* | deactiv*) silent=0 ;;
      *) echo "warning: the scenario ended early." >&2; complete=false; break ;;
    esac
    now=$(gssh "awk -F, '\$4 == \"block\" && \$5 == \"begin\" { b = \$2 } END { print b }' ~/.c4vm/mt/events.csv" 2>/dev/null | clean) || true
    [[ -n $now && $now != "$last" ]] && { echo "   [$(((SECONDS - start) / 60)) min] $now"; last=$now; }
    sleep 15
  done
  gssh 'systemctl --user stop c4vm-sampler' 2>/dev/null || true
  s1=$(shell_state) || die "the shell's state can't be read in the test VM."
  for f in proc.csv cg.csv sys.csv events.csv; do
    gssh "cat ~/.c4vm/mt/$f" 2>/dev/null | head -c 268435456 >"$dir/$f" || die "the run has no $f (did the sampler start?)."
  done
  gssh 'journalctl --user -b --no-pager -u caelestia4-shell.service' | head -c 67108864 >"$dir/shell.log" || true
  # complete and blocks: the report then knows a run that was cut short, and a block that never ran
  gssh ". ~/.c4vm/guest/session-env.sh; jq -n --arg source '$(conf source)' --arg run '$ts' --argjson cycles $cycles --argjson warmup $warmup \
      --argjson settle $settle --arg net '$net' --arg gpu '$gpu_used' --arg thp '$thp' --arg mconf '$mconf' --arg s0 '$s0' --arg s1 '$s1' \
      --argjson complete $complete --arg blocks '$blocks' \
      --arg packages \"\$(pacman -Q caelestia4-quickshell hyprland aquamarine mesa linux qt6-base 2>/dev/null | tr '\n' ';')\" \
      --arg cpus \"\$(nproc)\" --arg mem_kb \"\$(awk '/MemTotal/ {print \$2}' /proc/meminfo)\" \
      '{source: \$source, run: \$run, cycles: \$cycles, warmup: \$warmup, settle_s: \$settle, net: \$net, gpu: \$gpu, thp: \$thp, malloc_conf: \$mconf,
        complete: \$complete, blocks: (\$blocks | split(\" \")), packages: \$packages, cpus: \$cpus, mem_kb: \$mem_kb,
        shell_pid_start: (\$s0 | split(\" \")[0] | tonumber), shell_restarts_start: (\$s0 | split(\" \")[1] | tonumber),
        shell_pid_end: (\$s1 | split(\" \")[0] | tonumber), shell_restarts_end: (\$s1 | split(\" \")[1] | tonumber)}'" >"$dir/meta.json" || true
  mt_cleanup
  show_report "$dir" || rc=$?
  echo "report: $dir/report.md"
  return "$rc"
}

# --- running it -------------------------------------------------------------------------------------------------------

cmd_run() {
  local mode=window cpus mem=8 disk=$vm/run.qcow2
  cpus=$(($(nproc) / 2))
  ((cpus > 8)) && cpus=8
  ((cpus < 2)) && cpus=2
  while [[ $# -gt 0 ]]; do
    case $1 in
      --headless) mode=headless ;;
      --gpu) gpu=${2:?}; shift ;;
      --display) display=${2:?}; shift ;;
      --res) res=${2:?}; shift ;;
      --cpus) cpus=${2:?}; shift ;;
      --mem) mem=${2:?}; shift ;;
      --net) net=${2:?}; shift ;;
      *) die "run: unknown option $1" ;;
    esac
    shift
  done
  [[ $gpu =~ ^(soft|virgl)$ && $net =~ ^(on|off)$ ]] || die "run: --gpu soft|virgl, --net on|off"
  [[ $(stage) == installed ]] || die "the VM '$name' isn't installed yet: tools/vm/vm.sh try (or install)."
  doctor "$([[ $mode == headless ]] && echo no || echo yes)" || exit 2
  lock
  start_vm "$disk" "$mode" "$cpus" "$mem"
  note "starting (the desktop takes about a minute)"
  wait_ssh 240
  wait_session 300 || echo "warning: the shell hasn't answered yet (tools/vm/vm.sh logs shell)."
  cat <<EOF
The VM '$name' is running: caelestia_4 from $(conf source).
  Password (lock screen, sudo): $guest_user
  In the window, Ctrl+Alt+G gives the keyboard to the VM, so that Super shortcuts reach it (again to release).
  $([[ $gpu_used == virgl ]] && echo "Its graphics are drawn by the host's GPU (a black or broken window: run without --gpu virgl)." ||
    echo "Its graphics are drawn by the CPU: animations are slower than on a real machine (run --gpu virgl: the host's GPU).")
  tools/vm/vm.sh ssh | stop | reset (back to freshly installed) | destroy
EOF
}

cmd_sync() {
  local dir
  running || die "the VM '$name' isn't running (tools/vm/vm.sh run)."
  dir=$(conf guest_repo)
  [[ -n $dir ]] || die "no install recorded for this VM."
  note "copying this working tree to $dir in the guest, then tools/install-main.sh"
  ship_tree "$dir"
  gssh "cd '$dir' && ./tools/install-main.sh && systemctl --user restart caelestia4-shell.service" 2>&1 | clean | tail -n 15
}

cmd_reset() {
  lock
  stop_vm
  rm -f "$vm"/mem-*.qcow2
  if [[ ${1:-} == --pristine ]]; then
    # (before anything is removed: the image may be gone, destroy --cache)
    fetch_image
    rm -f "$vm/run.qcow2" "$vm/installed.qcow2" "$vm/disk.qcow2" "$vm/vm.conf"
    make_seed
    qemu-img create -q -f qcow2 -F qcow2 -b "$image" "$vm/disk.qcow2" "$disk_size"
    set_stage created
    note "back to before the install."
  elif [[ $(stage) == installed ]]; then
    rm -f "$vm/run.qcow2"
    qemu-img create -q -f qcow2 -F qcow2 -b "$vm/installed.qcow2" "$vm/run.qcow2"
    note "back to freshly installed."
  else
    die "nothing installed to go back to (reset --pristine starts over)."
  fi
}

cmd_destroy() {
  local d
  if [[ ${1:-} == --cache ]]; then
    # Every VM's disk is a layer over the one downloaded image: without it, or over a newer one, the disk is lost
    for d in "$state"/*/; do
      [[ ! -d $d || ${d%/} == "$vm" ]] || die "--cache: the VM '$(basename "$d")' still uses the downloaded image: destroy it first."
    done
  fi
  if [[ -d $vm ]]; then
    # (a half-made VM has no stage yet)
    [[ $vm == "$state"/* && (-f $vm/stage || -f $vm/lock || -f $vm/id_ed25519) ]] || die "$vm isn't one of this tool's VMs."
    lock
    stop_vm
    rm -rf "${vm:?}"
    note "removed the VM '$name'."
  fi
  if [[ ${1:-} == --cache ]]; then
    rm -rf "${cache:?}"
    note "removed the downloaded image."
  fi
}

cmd_status() {
  [[ -d $vm ]] || { echo "no VM '$name' (tools/vm/vm.sh try)"; return; }
  echo "VM '$name': $(stage)$(running && echo ", running (ssh port $(<"$vm/ssh.port"))" || echo ", stopped")"
  [[ -s $vm/vm.conf ]] && echo "  caelestia_4 from $(conf source)"
  echo "  $(du -sh "$vm" | cut -f1) in $vm"
}

cmd_logs() {
  case ${1:-install} in
    console) clean <"$vm/console.log" ;;
    install) gssh 'cat ~/.c4vm/install.out' | clean ;;
    shell) gssh 'journalctl --user -b --no-pager -u caelestia4-shell.service' | clean ;;
    *) die "logs: install, console or shell" ;;
  esac
}

# (tools/tests/vm sources this file for its functions)
[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0

cmd=${1:-}
[[ $# -gt 0 ]] && shift
# The smoke test's VM has other disks and another first boot: these would make something else of it
if [[ -f $vm/smoke && $cmd =~ ^(install|try|run|sync|memtest|reset)$ ]]; then
  die "'$name' is the smoke test's VM: vm.sh smoke uses it, destroy removes it; $cmd needs another --name."
fi
case $cmd in
  doctor) doctor && echo "ok: this host can run the VM." ;;
  install) cmd_install "$@" ;;
  try)
    # install's options, then run's defaults
    cmd_install "$@"
    exec 8>&-
    cmd_run
    ;;
  run) cmd_run "$@" ;;
  sync) cmd_sync ;;
  memtest) cmd_memtest "$@" ;;
  smoke)
    [[ $name != default ]] || name=smoke
    exec bash "$here/smoke.sh" --name "$name" "$@"
    ;;
  report)
    [[ $# -gt 0 ]] || { die_rc=2; die "report: the folder of a run (reports/...)"; }
    show_report "$1"
    ;;
  ssh) running || die "the VM '$name' isn't running."; gssh "$@" ;;
  status) cmd_status ;;
  logs) cmd_logs "$@" ;;
  stop) [[ -d $vm ]] || exit 0; lock; stop_vm; note "stopped." ;;
  reset) [[ -d $vm ]] || die "no VM '$name'."; cmd_reset "$@" ;;
  destroy) cmd_destroy "$@" ;;
  *) usage ;;
esac
