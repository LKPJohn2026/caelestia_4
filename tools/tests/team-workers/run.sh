#!/usr/bin/env bash
set -eu
here=$(dirname "$0")
# The two halves share nothing (run.py makes each its own private copy, home and runtime folder)
exec 3< <(python3 -I "$here/run.py" recovery 2>&1) # its output is read once the first half has ended
recovery=$! fail=0
python3 -I "$here/run.py" stopping || fail=1
cat <&3
wait "$recovery" || fail=1
if ((fail)); then echo "team-workers tests: FAILED"; exit 1; fi
echo "team-workers tests: OK"
