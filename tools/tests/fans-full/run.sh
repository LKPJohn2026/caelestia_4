#!/usr/bin/env bash
# Tests for tools/fans-full/fans-full.py (root's helper for "Fans at full speed meanwhile") and tools/fans-full-setup.sh
# (which installs it). No fan, graphics card, systemd or root is used: the helper runs against a made-up /sys tree of
# plain files and a stand-in for NVIDIA's library, the setup tool in a test root (checks.py says how). Checked:
#   - only 255, automatic (2) and the driver's lease are ever written to the board, the lease before the first channel,
#     and what is taken is written down before the first write; put() refuses any other value;
#   - nothing is written when fan_config reads "default", when it can't be read, when the lease file belongs to another
#     driver or isn't there; a channel in manual mode and a card's fan set by hand are left alone;
#   - a refused write: 2 back on that channel, the others given back, the board not tried again; a channel that doesn't
#     come back leaves the lease armed; a channel someone else set back is let go; a lease that ran out is taken again,
#     and one that somebody ended is armed again with the channels still held;
#   - the fan driver loaded again while the fans are up (the unlisted-board map, another driver under the same folder
#     number, another number): nothing more is written, at the look and at the end;
#   - the card: set again after a reset; the second call when its policy stays manual; it refuses and the board still
#     works; a set call that fails half way gives the fan back at once and isn't made again before the next connection;
#     when that fails too it is tried again at every look, and serve doesn't end before it has worked;
#     a maximum of 0 or below the fan's speed is never set (under the helper's own class, with the library stood in for);
#   - what one run could not give back is held and given back by the next, and the lease stays armed until then;
#   - as a process: one line for each client, the fifth turned away, a silent one dropped, the last one gone, TERM, and
#     kill -9 followed by "normal": everything back each time; many connections at once are taken some per turn;
#   - the helper takes two words and only from root; the setup tool: enable (what it writes), status, outdated, try,
#     disable leaves nothing, CoolerControl steering a fan is refused by name, a test root is refused as root;
#   - the setup tool with systemd stood in for: "on" only with the socket enabled and listening, the stamp gone before
#     anything is stopped, an earlier failure forgotten at enable, a disable that can't put a fan back keeps its record
#     and says so, try turned away says so in a sentence; as root (in a user namespace of its own) nothing is looked up
#     in the caller's PATH.
# Usage: tools/tests/fans-full/run.sh
set -euo pipefail
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh): the setup tool names systemctl
[[ -n ${C4_SANDBOX:-} ]] || exec "$(dirname "${BASH_SOURCE[0]}")/../../ci/sandbox.sh" "$0" "$@"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../.." && pwd)
[[ $(id -u) -ne 0 ]] || { echo "Not as root: the setup tool would work on the real system." >&2; exit 1; }
exec python3 -I "$here/checks.py" "$repo"
