// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/StyledBlurEffect.qml; caelestia4 changes: no default source (the fork pointed at a `wallpaper` id that only its own callers had)
import QtQuick
import QtQuick.Effects

// A strong, slightly desaturated blur, used as a layer.effect (the dock's media cover art behind its controls). As a
// layer effect the item it is set on is the source; used standalone, the caller sets `source` (and its own anchors).
MultiEffect {
    id: root
    saturation: 0.2
    blurEnabled: true
    blurMax: 100
    blur: 1
}
