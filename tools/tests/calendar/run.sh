#!/usr/bin/env bash
# caelestia4: the calendar's own arithmetic (services/calendar/*.js): Vietnamese lunar dates, public holidays, week numbers,
# reading a typed event and when it is reminded of. In three time zones: a lunar date or a holiday must be the same day in
# each. Offline, nothing but node. Without node it's skipped with a note (CI=true: a failure, as with ci-lint's other
# tools).
# Usage: tools/tests/calendar/run.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."

if ! command -v node >/dev/null; then
  if [[ "${CI:-}" == true ]]; then echo "FAIL: node is not installed"; exit 1; fi
  echo "skip: node is not installed"; echo "calendar tests: OK"; exit 0
fi

for zone in UTC Asia/Ho_Chi_Minh America/New_York; do
  echo "== $zone"
  TZ=$zone node tools/tests/calendar/test.js
done
echo "calendar tests: OK"
