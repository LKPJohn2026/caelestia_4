#!/usr/bin/env bash
# caelestia4: which copies caelestia4-clip-persist takes over. The command is read from the unit as systemd reads it, and
# its expression is tried on the formats real programs offer (formats.py): text and pictures stay, secrets, documents and
# files are left to their app. Then the unit: only in this session, only with the program; and tools/uwsm-setup.sh, run
# in a made-up home with stub commands, enables it only where wl-clip-persist is installed, which the package list has.
# Usage: tools/tests/clip-persist/run.sh
set -uo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.." || exit 2
unit=dots/.config/systemd/user/caelestia4-clip-persist.service
T=$(mktemp -d) || exit 2
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { # check WHAT GOT WANT
  if [[ $2 == "$3" ]]; then echo "ok: $1"; else echo "FAIL: $1: '$2', not '$3'"; fail=1; fi
}

python3 -I tools/tests/clip-persist/formats.py "$unit" || fail=1

value() { sed -n "s/^$1=//p" "$unit"; }
check "only in this session" "$(value ConditionEnvironment)" "CAELESTIA4_UWSM=1"
check "only with the program" "$(value ConditionFileIsExecutable)" "$(value ExecStart | cut -d' ' -f1)"
check "ends with the session" "$(value PartOf) $(value WantedBy)" "graphical-session.target graphical-session.target"
check "the package is installed" "$(env -i bash -c 'source sdata/dist-arch/illogical-impulse-caelestia4/PKGBUILD; printf "%s\n" "${depends[@]}"' | grep -cx wl-clip-persist)" 1

# uwsm-setup.sh with stubs only, but for the tools it needs
mkdir -p "$T/bin" "$T/tools"
for name in bash sed grep install mkdir cat basename dirname readlink rm rmdir env; do
  ln -s "$(command -v "$name")" "$T/tools/$name"
done
for name in uwsm uwsm-app; do printf '#!/bin/sh\n' >"$T/bin/$name"; done
printf '#!/bin/sh\necho "$@" >>"$LOG"\n' >"$T/bin/systemctl"
chmod +x "$T/bin/"*
enabled() { # what is enabled, one a line
  rm -rf -- "${T:?}/home" "${T:?}/log"
  mkdir -p "$T/home"
  env -i PATH="$T/bin:$T/tools" HOME="$T/home" LOG="$T/log" bash tools/uwsm-setup.sh >"$T/out" 2>&1 || { tail -5 "$T/out"; return; }
  sed -n 's/^--user reenable //p' "$T/log" | tr ' ' '\n'
}
check "without the program: not enabled" "$(enabled | grep -c 'clip-persist\|cliphist@text')" 1
printf '#!/bin/sh\n' >"$T/bin/wl-clip-persist"
chmod +x "$T/bin/wl-clip-persist"
check "with it: enabled" "$(enabled | grep -cx 'caelestia4-clip-persist.service')" 1
check "and the unit is there" "$(cmp "$unit" "$T/home/.config/systemd/user/${unit##*/}" && echo same)" same

[[ $fail -eq 0 ]] && echo "clip-persist tests: OK" || echo "clip-persist tests: FAILED"
exit $fail
