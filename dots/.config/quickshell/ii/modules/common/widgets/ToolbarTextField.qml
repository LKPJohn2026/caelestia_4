import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets

TextField {
    id: filterField

    property alias colBackground: background.color

    Layout.fillHeight: true
    // caelestia4: wide enough for its hint in any language and text size ("Incorrect password"). 8 px more: the lock
    // screen's mask over this field is that much narrower
    implicitWidth: Math.max(Appearance.scaledFor(filterField, 200), Math.ceil(hintMetrics.advanceWidth) + leftPadding + rightPadding + 8)
    padding: 10
    // caelestia4: below 100 % text the toolbar is too low for 10 px above and below the text, which cut what is typed in
    // half (the text is centred, so it stays where it is)
    topPadding: Appearance.fontScale < 1 ? 4 : 10
    bottomPadding: topPadding

    placeholderTextColor: Appearance.colors.colSubtext
    color: Appearance.colors.colOnLayer1
    font {
        family: Appearance.font.family.main
        pixelSize: Appearance.textSizesFor(filterField).small
        hintingPreference: Font.PreferNoHinting // caelestia4: full hinting broke glyph spacing at 1.5x scale
        variableAxes: Appearance.font.variableAxes.main
    }
    renderType: Text.QtRendering // caelestia4: native rendering opened gaps between letters at 1.5x (StyledText)
    selectedTextColor: Appearance.colors.colOnSecondaryContainer
    selectionColor: Appearance.colors.colSecondaryContainer

    TextMetrics {
        id: hintMetrics
        font: filterField.font
        text: filterField.placeholderText
    }

    background: Rectangle {
        id: background
        color: Appearance.colors.colLayer1
        radius: Appearance.rounding.full
    }
}
