#!/usr/bin/env bash
# The three parts of "One heavy app at a time" together: the real gpu-turn command with its launcher, the real watcher and
# root's real fan server, which meet only at the files in $XDG_RUNTIME_DIR/caelestia4/gpu-turn and at the fans' socket.
# Each has a test of its own against stand-ins for the others (gpu-turn, gpu-turn-watch, fans-full); this one finds what
# those can't: that two parts understand the agreement differently. checks.py says what stands in for the computer.
# Usage: tools/tests/gpu-turn-together/run.sh [WORD]     only the checks with WORD in their name
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh): it kills what it started
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
exec python3 -I "$(dirname "${BASH_SOURCE[0]}")/checks.py" "$@"
