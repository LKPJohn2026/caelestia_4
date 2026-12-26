#!/usr/bin/env bash
# caelestia4 VM memory test (tools/vm/vm.sh memtest), in the guest as the user: uses the shell the way a person does,
# in blocks of repeated cycles, and writes what it did when to events.csv, which tools/vm/memreport.py lines up with
# the sampler's numbers. One block exercises one part (drawers, Nexus, wallpapers...): memory that grows cycle after
# cycle inside a block points at that part.
#   scenario.sh OUT_DIR WARMUP CYCLES SETTLE_SECONDS IDLE_SECONDS BLOCK...
# Each cycle ends with a settle; the report reads memory at the end of it. Warm-up cycles (numbered below 0) fill the
# caches and aren't judged. Never used here: the lock, the session menu's actions, screen capture, a shell restart.
set -uo pipefail

out=$1 warmup=$2 cycles=$3 settle=$4 idle_s=$5
shift 5
blocks=("$@")
here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
# shellcheck source=tools/vm/guest/session-env.sh
. "$here/../session-env.sh"
walls=~/Pictures/Wallpapers/c4vm
mkdir -p "$out"
events=$out/events.csv
echo "t,block,cycle,step,phase,rc" >"$events"

block="" cycle=""
ev() { printf '%s,%s,%s,%s,%s,%s\n' "$(date +%s.%N | cut -c1-14)" "$block" "$cycle" "$1" "$2" "${3:-}" >>"$events"; }
q() { timeout 10 qs -c ii ipc call "$@" >/dev/null 2>&1; }
qget() { timeout 10 qs -c ii ipc call "$@" 2>/dev/null; }
global() { timeout 10 hyprctl dispatch "hl.dsp.global(\"$1\")" >/dev/null 2>&1; }
# wait_until SECONDS COMMAND...
wait_until() {
  local end=$((SECONDS + $1))
  shift
  until "$@" >/dev/null 2>&1; do
    [[ $SECONDS -lt $end ]] || return 1
    sleep 0.3
  done
}
# step NAME COMMAND...: one action, its start, end and exit code in events.csv. The code has to be the action's own
# (the report drops a block where many steps failed): parts joined with &&, or pair
step() {
  local name=$1 rc=0
  shift
  ev "$name" begin
  "$@" || rc=$?
  ev "$name" end "$rc"
}
# pair OPEN SECONDS CLOSE: both are run; the exit code is the first one that failed
pair() {
  local rc=0
  eval "$1" || rc=$?
  sleep "$2"
  eval "$3" || rc=$((rc ? rc : $?))
  return "$rc"
}
has_target() { grep -qx "target $1" <<<"$targets"; }
# (asked again for half a minute: with no answer every block would be skipped)
targets=""
for _ in {1..6}; do
  targets=$(timeout 10 qs -c ii ipc show 2>/dev/null) && [[ -n $targets ]] && break
  sleep 5
done

drawer_is() { [[ $(qget drawers isOpen "$1") == "$2" ]]; }
drawer() { # drawer NAME 1|0
  drawer_is "$1" "$2" || q drawers toggle "$1"
  wait_until 5 drawer_is "$1" "$2"
}
nexus_addr() { hyprctl -j clients | jq -r 'map(select(.title | startswith("Nexus")))[0].address // empty'; }
nexus_open() { q nexus "$@" && wait_until 15 eval '[[ -n $(nexus_addr) ]]'; }
nexus_close() {
  local a
  a=$(nexus_addr)
  [[ -z $a ]] || hyprctl dispatch "hl.dsp.window.close({ window = \"address:$a\" })" >/dev/null 2>&1
  wait_until 10 eval '[[ -z $(nexus_addr) ]]'
}
# The colour jobs a wallpaper or theme change starts have ended: scheme.py is caelestia-cli's path (the generation and
# its bridge hook), applycolor the time until apptheme.py. (Not switchwall.sh itself: it can leave a subshell that
# waits for an answer to its "Upscale the image?" notification, for as long as that one is shown)
helpers_idle() {
  wait_until 90 eval '! pgrep -f "scheme\.py|matugen|generate_colors|applycolor|apptheme|wallpaper-fit|upscayl" >/dev/null'
}
close_windows() {
  local a
  for a in $(hyprctl -j clients | jq -r '.[].address'); do
    hyprctl dispatch "hl.dsp.window.close({ window = \"address:$a\" })" >/dev/null 2>&1
  done
  wait_until 10 eval '[[ $(hyprctl -j clients | jq length) == 0 ]]'
}

# --- one cycle of each block ------------------------------------------------------------------------------------------

c_drawers() {
  local d
  for d in launcher dashboard sidebar utilities session assistant; do
    step "$d-open" drawer "$d" 1
    sleep 1.5
    if [[ $d == dashboard ]]; then
      step dash-next eval 'global caelestia:dashNext && sleep 0.7 && global caelestia:dashNext && sleep 0.7 && global caelestia:dashNext && sleep 0.7'
    fi
    step "$d-close" drawer "$d" 0
    sleep 1
  done
  step osd pair 'q osdVolume trigger' 1 'q osdVolume hide'
}
c_panels() {
  local p
  for p in search cheatsheet osk mediaControls; do
    step "$p" pair "q $p open" 1.5 "q $p close"
    sleep 0.5
  done
  step overlay pair 'q overlay toggle' 1.5 'q overlay toggle'
  step bar pair 'q bar close' 1 'q bar open'
}
c_nexus_window() {
  step open nexus_open open
  sleep 1.5
  step close nexus_close
}
nexus_pages=(appearance display network bluetooth audio power plugins hyprland panels apps services language about
  appearance/wallpapers panels/taskbar hyprland/keybinds services/notifications)
c_nexus_pages() {
  local p
  for p in "${nexus_pages[@]}"; do
    step "page-$p" eval "nexus_open openAt $p && sleep 1"
  done
  step close nexus_close
}
wall_n=0
c_wallpaper() {
  local files f
  mapfile -t files < <(find "$walls" -maxdepth 1 -type f | sort)
  wall_n=$((wall_n + 1))
  f=${files[wall_n % ${#files[@]}]}
  step set eval "q wallpaper set '$f' && wait_until 20 eval '[[ \$(qget wallpaper get) == \"$f\" ]]' && sleep 3 && helpers_idle"
  # (what a wallpaper change may have asked: a notification left open would keep its script waiting)
  q notifs clear
}
c_wallpaper_picker() {
  step picker pair 'q wallpaperSelector toggle' 4 'q wallpaperSelector toggle'
}
c_notifications() {
  local i
  step send eval 'for i in {1..40}; do notify-send -a "c4vm-$((i % 4))" "Test $i" "A notification of the memory test, number $i"; done'
  step toasts eval 'q toaster info T M info && q toaster success T M check && q toaster warn T M warning && q toaster error T M error'
  sleep 2
  step sidebar pair 'q sidebarRight open' 2 'q sidebarRight close'
  step clear q notifs clear
}
c_clipboard() {
  # shellcheck disable=SC2034  # bad: set and read inside the eval
  local i bad
  # (a copy that fails counts in the step's code, not only the update after them)
  step copy eval 'bad=0; for i in {1..20}; do echo "c4vm clipboard $RANDOM $i" | wl-copy >/dev/null 2>&1 || bad=1; sleep 0.1; done; q cliphistService update && ((bad == 0))'
  step view pair 'global quickshell:overviewClipboardToggle' 2 'drawer launcher 0'
  # The history emptied again: every cycle then holds the same 20 entries, and what still grows isn't the history
  cliphist wipe >/dev/null 2>&1
  q cliphistService update
}
c_windows() {
  step open eval 'for i in 1 2 3; do uwsm-app -- kitty >/dev/null 2>&1 & done; wait_until 20 eval "[[ \$(hyprctl -j clients | jq length) -ge 3 ]]"'
  step search pair 'q search open' 1.5 'q search close'
  step switcher eval 'q windowSwitcher next && sleep 0.7 && q windowSwitcher next && sleep 0.7 && q windowSwitcher cancel'
  step close close_windows
}
c_theme() {
  step toggle eval 'q theme toggleLightDark && sleep 3 && helpers_idle'
  step back eval 'q theme toggleLightDark && sleep 3 && helpers_idle'
}

# What each block needs from the shell: a missing IPC target skips the block. A skipped block is one row "BLOCK,,WHAT,
# skipped" with no cycle and nothing else of that block: memreport.py reads exactly that as "skipped", which is a finding
needs() {
  case $1 in
    drawers) echo drawers osdVolume ;;
    panels) echo search cheatsheet osk mediaControls overlay bar ;;
    nexus-window | nexus-pages) echo nexus ;;
    wallpaper) echo wallpaper ;;
    wallpaper-picker) echo wallpaperSelector ;;
    notifications) echo notifs toaster sidebarRight ;;
    clipboard) echo cliphistService drawers ;;
    windows) echo search windowSwitcher ;;
    theme) echo theme ;;
  esac
}

run_block() {
  local fn=c_${1//-/_} t n=$cycles w=$warmup
  block=$1 cycle=""
  for t in $(needs "$1"); do
    has_target "$t" || { ev "$t" skipped; return; }
  done
  [[ $1 == windows ]] && ! command -v kitty >/dev/null && { ev kitty skipped; return; }
  [[ $1 == wallpaper && -z $(find "$walls" -maxdepth 1 -type f -print -quit 2>/dev/null) ]] && { ev wallpapers skipped; return; }
  # A light/dark change redoes every colour: half the cycles, but not fewer than the report needs for a verdict
  # (memreport.py's MIN_POINTS) while that many were asked for. vm.sh's theme_cycles has the same rule
  if [[ $1 == theme ]]; then
    n=$(((cycles + 1) / 2)) w=1
    ((n < 6)) && n=$((cycles < 6 ? cycles : 6))
  fi
  ev block begin
  for ((cycle = -w; cycle < n; cycle++)); do
    "$fn"
    sleep "$settle"
    ev settle idle
  done
  cycle=""
  ev block end
}

# Nothing done, a mark every 30 s: what the session costs by itself
run_idle() {
  local i
  block=$1 cycle=""
  ev block begin
  for ((i = 0; i < idle_s / 30; i++)); do
    cycle=$i
    sleep 30
    ev settle idle
  done
  cycle=""
  ev block end
}

for b in "${blocks[@]}"; do
  case $b in
    idle | final-idle)
      if [[ $b == final-idle ]]; then
        nexus_close
        close_windows
        q notifs clear
      fi
      run_idle "$b"
      ;;
    *)
      if [[ -n $(needs "$b") ]]; then
        run_block "$b"
      else # (vm.sh refuses a block that doesn't exist; said here too)
        block=$b cycle=""
        ev block skipped
      fi
      ;;
  esac
done
touch "$out/done"
