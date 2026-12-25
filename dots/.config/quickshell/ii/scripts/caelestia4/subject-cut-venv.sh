#!/usr/bin/env bash
# caelestia4: starts subject-cut.py in the shell's Python environment, which has OpenCV and numpy, as the
# least-busy-region-venv.sh beside the other picture scripts does. nice, since nobody waits for it: the clock is there
# already and only steps behind the subject when this is done
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# (the setting may hold a ~, so it is expanded)
# shellcheck disable=SC1090,SC1091
source "$(eval echo "$ILLOGICAL_IMPULSE_VIRTUAL_ENV")/bin/activate"
# numpy's OpenBLAS (and OpenMP) would start a thread per CPU for next to nothing. OpenCV's own number, which the model
# runs on, is set in the script
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
exec nice -n 10 python3 "$here/subject-cut.py" "$@"
