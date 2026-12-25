import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters

// caelestia4: a section's heading: read out as one, and listed in the page's outline (PageBase.registerSection)
StyledText {
    id: root

    property bool first
    readonly property string outlineText: text
    property Item _page

    Component.onCompleted: {
        let p = root.parent;
        while (p && !p.nexusPageBase)
            p = p.parent;
        root._page = p;
        p?.registerSection(root);
    }
    Component.onDestruction: root._page?.unregisterSection(root)

    Accessible.role: Accessible.Heading
    Accessible.name: text

    Layout.fillWidth: true
    Layout.topMargin: first ? 0 : Tokens.spacing.extraLarge - ((parent as ColumnLayout)?.spacing ?? 0)
    Layout.bottomMargin: Tokens.spacing.extraSmall
    Layout.leftMargin: Tokens.padding.small

    color: Colours.palette.m3onSurface
    font: Tokens.font.title.small
    wrapMode: Text.WordWrap
}
