#!/usr/bin/env bash
# modules/common/functions/latex.js with node: which parts of a reply are drawn as maths, and that prices, shell
# variables and code aren't. Then every text of the shell itself that has a dollar sign, in all its languages.
# Usage: tools/tests/latex-maths/run.sh
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
exec node "$here/test.js" "$here/../../../dots/.config/quickshell/ii"
