#!/usr/bin/env bash
set -eu
python3 -I "$(dirname "$0")/ollama.py"
exec python3 -I "$(dirname "$0")/run.py"
