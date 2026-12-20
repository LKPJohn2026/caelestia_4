// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/functions/NumberUtils.qml; caelestia4 changes: moved under modules/end4pc/services (this shell's common functions have no NumberUtils)
pragma Singleton

import Quickshell

Singleton {
    id: root

    // Rounds to the nearest even integer: the fork's bar uses it to keep centred items on whole pixels
    function roundToEven(num: real): real {
        return Math.round(num / 2) * 2;
    }
}
