import QtQuick
import Caelestia.Config as CC
import qs // caelestia4: keep (GlobalStates)
import qs.modules.common // caelestia4: keep (Config)
import qs.modules.common.widgets as E4W // caelestia4: keep (Favicon)
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.assistant
import "../../../common/functions/untrusted.js" as Untrusted

// caelestia4: a source the AI cited, as a Caelestia chip with the site's favicon; click opens it
ChipBase {
    id: root

    property string displayText
    property string url
    property real faviconSize: 20

    horizontalPadding: CC.Tokens.padding.small

    onClicked: {
        if (Untrusted.isWebUrl(url)) { // caelestia4: web links only (the citation comes from search results)
            Qt.openUrlExternally(url);
            GlobalStates.sidebarLeftOpen = false;
        }
    }

    E4W.Favicon {
        id: favicon
        anchors.verticalCenter: parent.verticalCenter
        url: root.url
        size: root.faviconSize
        displayText: root.displayText
    }

    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, root.labelRoom - favicon.width - CC.Tokens.spacing.extraSmall) // caelestia4
        elide: Text.ElideRight
        text: root.displayText
        font: CC.Tokens.font.body.small
        color: Colours.palette.m3onSurface
    }
}
