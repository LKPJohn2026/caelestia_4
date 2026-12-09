// caelestia4: a command / tag / suggestion chip in Caelestia style (was end-4's GroupButton). Same interface as before:
// buttonText (or a custom contentItem), colBackground, downAction (run on click), hovered, clicked.
import QtQuick
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters

StyledRect {
    id: root

    property string buttonText
    property color colBackground: Colours.tPalette.m3surfaceContainerHighest
    property color colText: Colours.palette.m3onSurface // caelestia4: the label's colour (an error chip's)
    property bool bounce: true // kept for compatibility (end-4 press animation); unused
    property var downAction
    // caelestia4: past this width the label is elided (wrap: false) or wraps (wrap: true); a row with Layout.fillWidth
    // sets it from its own width, so a long label never runs out of the chip
    property real maximumLabelWidth: Infinity
    property bool wrap: false
    property Item contentItem: StyledText {
        width: Math.min(implicitWidth, root.maximumLabelWidth)
        text: root.buttonText
        font: Tokens.font.body.small
        color: root.colText
        elide: root.wrap ? Text.ElideNone : Text.ElideRight
        wrapMode: root.wrap ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
    }
    readonly property alias hovered: stateLayer.containsMouse

    signal clicked

    implicitWidth: Math.min(contentItem?.implicitWidth ?? 0, maximumLabelWidth) + Tokens.padding.medium * 2
    implicitHeight: (contentItem?.implicitHeight ?? 0) + Tokens.padding.small * 2
    radius: Tokens.rounding.full
    color: colBackground

    onContentItemChanged: {
        if (contentItem) {
            contentItem.parent = root;
            contentItem.anchors.centerIn = root;
        }
    }
    Component.onCompleted: contentItemChanged()

    StateLayer {
        id: stateLayer

        radius: root.radius
        onClicked: {
            root.downAction?.();
            root.clicked();
        }
    }
}
