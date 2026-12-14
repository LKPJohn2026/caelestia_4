#!/usr/bin/env bash
# caelestia4: the review room log command (team-room.py), on real files in a temporary state folder
# Usage: tools/tests/team-room/run.sh        Exit: 0 passed, 1 failed
set -eu
exec python3 -I "$(dirname "$0")/run.py"
