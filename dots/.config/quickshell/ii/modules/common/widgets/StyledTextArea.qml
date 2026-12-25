import qs.modules.common
import QtQuick
import QtQuick.Controls

/**
 * Does not include visual layout, but includes the easily neglected colors.
 */
TextArea {
    id: root
    background: null // caelestia4: the style's own is a box in the Qt theme's colour, white until there is one
    renderType: Text.QtRendering // caelestia4: native rendering rounds each glyph to whole device pixels; at 1.5x that opened gaps ("f older", "ser vices")
    selectedTextColor: Appearance.m3colors.m3onSecondaryContainer
    selectionColor: Appearance.colors.colSecondaryContainer
    placeholderTextColor: Appearance.m3colors.m3outline
    color: Appearance.colors.colOnLayer0
    font {
        family: Appearance.font.family.main
        pixelSize: Appearance.textSizesFor(root).small
        hintingPreference: Font.PreferNoHinting // caelestia4: full hinting broke glyph spacing at 1.5x scale
        variableAxes: Appearance.font.variableAxes.main
    }
}
