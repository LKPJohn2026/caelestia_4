#!/usr/bin/env bash
# caelestia4: the hourly forecast on the dashboard's weather page: modules/caelestia/utils/hourly.js with node, with made-up
# answers of Open-Meteo and a made-up time. Run on a PC in three time zones, as the location's hours mustn't depend on it.
# Usage: tools/tests/hourly-weather/run.sh        Exit: 0 passed, 1 failed
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ii=$here/../../../dots/.config/quickshell/ii
for zone in UTC America/Chicago Asia/Tokyo; do
  echo "== the PC in $zone"
  TZ=$zone node "$here/test.js" "$ii"
done
