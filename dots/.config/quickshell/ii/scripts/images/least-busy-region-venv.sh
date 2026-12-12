#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# caelestia4: the activate path quoted (a space in it split the word), and exec so the caller gets the script's exit
# status: a deactivate after it always returned 0, so a failure looked like empty output
source "$(eval echo "$ILLOGICAL_IMPULSE_VIRTUAL_ENV")/bin/activate"
# caelestia4: numpy's OpenBLAS (and OpenMP) start a thread per CPU for small one-shot work: about 7x the CPU time for
# the same wall time (wallpaper regions: 2.9 CPU-s -> 0.8; text colour: 2.0 -> 0.1)
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
# caelestia4: OpenCV's own pthreads pool (a thread per CPU) ignores the two above; cv2.resize fans out over it
export OPENCV_FOR_THREADS_NUM=1
exec "$SCRIPT_DIR/least_busy_region.py" "$@"
