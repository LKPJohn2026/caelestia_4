// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiMedia.qml; caelestia4 changes: cover art through CA.Players.getArtUrl and Qt's loader only (no process), levels from End4PcState.visualizerPoints, titles shown as plain text, reads end4pc.bar, the island is reached through `di`, texts and icons in the island's contentColor, the control buttons take the pill's full height (DiButton) with a shorter wave beside them, the cover can be left to the panel's shape (lead*)
import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Caelestia.I18n
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA

// caelestia4: the playing track: cover, title and artist (shown on hover and for 3 s after the track changes), then
// either the controls or a visualizer, as the preset's dynamicIsland.showMediaControls / visualizerStyle say. Title,
// artist and art URL come from the player: the texts are plain text, and the art URL is handed to Qt's image loader
// only when it is a file, data, http or https URL, as the bar's media item does (Media.qml).
Item {
    id: diMediaRoot
    required property Item di
    anchors.fill: parent

    readonly property var islandConf: Config.options.end4pc.bar.dynamicIsland
    readonly property var player: diMediaRoot.di.activePlayer
    readonly property string artUrl: {
        const u = diMediaRoot.player ? CA.Players.getArtUrl(diMediaRoot.player) : "";
        if (!u)
            return "";
        if (u.startsWith("/"))
            return FileUtils.fileUrl(u);
        if (u.startsWith("file:/") || u.startsWith("data:image/") || u.startsWith("http://") || u.startsWith("https://"))
            return u;
        return "";
    }

    // What the panel's shape carries from this view into the card, as one picture (IslandMorph.qml): where it is, and
    // whether the shape draws it now
    readonly property string leadKind: "cover"
    readonly property rect leadRect: Qt.rect(artMask.x, (diMediaRoot.di.pillHeight - artMask.height) / 2, artMask.width, artMask.height)
    readonly property real leadRadius: Math.min(artMask.radius, artMask.height / 2)
    property bool leadHidden: false

    Rectangle {
        id: mediaMask
        anchors.fill: parent
        color: "transparent"
        radius: height / 2

        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: mediaMask.width
                height: mediaMask.height
                radius: mediaMask.radius
            }
        }

        Rectangle {
            id: artMask
            width: diMediaRoot.di.isMaterial ? diMediaRoot.di.pillHeight : diMediaRoot.di.pillHeight - Appearance.scaled(8)
            height: width
            anchors {
                left: parent.left
                leftMargin: diMediaRoot.di.isMaterial ? 0 : Appearance.scaled(4)
                verticalCenter: parent.verticalCenter
            }
            radius: diMediaRoot.di.isMaterial ? Appearance.rounding.full : Appearance.rounding.small
            color: Appearance.colors.colLayer1
            clip: true
            opacity: diMediaRoot.leadHidden ? 0 : 1

            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: artMask.width
                    height: artMask.height
                    radius: artMask.radius
                }
            }

            StyledImage {
                id: artImage
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                source: diMediaRoot.artUrl
                asynchronous: true
                sourceSize: WidgetScale.sourceSize(artImage, artMask.width, artMask.height)
                visible: diMediaRoot.artUrl !== "" && status === Image.Ready
            }

            MaterialSymbol {
                anchors.centerIn: parent
                text: "music_note"
                iconSize: Appearance.scaled(14)
                color: Appearance.colors.colOnLayer1
                visible: !artImage.visible
            }
        }

        // Unseen copies of the two lines, to size the pill to the full text
        StyledText {
            id: trackTitleMetrics
            visible: false
            text: diMediaRoot.player?.trackTitle ?? ""
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
        }
        StyledText {
            id: trackArtistMetrics
            visible: false
            text: diMediaRoot.player?.trackArtist ?? ""
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smallest
        }

        ColumnLayout {
            id: trackInfoColumn
            anchors {
                left: artMask.right
                leftMargin: Appearance.scaled(8)
                verticalCenter: parent.verticalCenter
                right: mediaControlsRow.visible ? mediaControlsRow.left
                    : (visualizerCanvas.visible ? visualizerCanvas.left
                    : (islandVisualizer.visible ? islandVisualizer.left : parent.right))
                rightMargin: Appearance.scaled(8)
            }
            spacing: diMediaRoot.di.isMaterial ? -Appearance.scaled(2) : -Appearance.scaled(4)
            opacity: diMediaRoot.di.mediaTrackInfoVisible ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: diMediaRoot.player?.trackTitle ?? ""
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: diMediaRoot.di.contentColor
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                maximumLineCount: 1
            }
            StyledText {
                Layout.fillWidth: true
                text: diMediaRoot.player?.trackArtist ?? ""
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: diMediaRoot.di.contentColor
                opacity: 0.7
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                maximumLineCount: 1
            }

            readonly property real widestLineWidth: Math.max(trackTitleMetrics.implicitWidth, trackArtistMetrics.implicitWidth)

            // The expanded pill's width (the island reads mediaTextContentWidth)
            readonly property real computedContentWidth: artMask.width
                + (diMediaRoot.di.isMaterial ? Appearance.scaled(14) : Appearance.scaled(8))
                + trackInfoColumn.widestLineWidth
                + Appearance.scaled(12)
                + (mediaControlsRow.visible ? mediaControlsRow.implicitWidth
                    : (visualizerCanvas.visible ? visualizerCanvas.width
                    : (islandVisualizer.visible ? islandVisualizer.width : 0)))
                + (diMediaRoot.di.isMaterial ? 0 : Appearance.scaled(4))
                + Appearance.scaled(10)

            onComputedContentWidthChanged: diMediaRoot.di.mediaTextContentWidth = trackInfoColumn.computedContentWidth
            Component.onCompleted: diMediaRoot.di.mediaTextContentWidth = trackInfoColumn.computedContentWidth
        }

        // Levels: End4PcState.visualizerPoints, computed only while End4PcState.visualizerWanted (it already counts the
        // island's "wave" style, and "dots" without the controls)
        WaveVisualizer {
            id: visualizerCanvas
            anchors {
                right: mediaControlsRow.visible ? mediaControlsRow.left : parent.right
                rightMargin: mediaControlsRow.visible ? Appearance.scaled(6) : Appearance.scaled(10)
                verticalCenter: parent.verticalCenter
            }
            // Beside the controls only what the collapsed pill (mediaCollapsedWidth) has left between cover and buttons
            width: mediaControlsRow.visible ? Appearance.scaled(28) : diMediaRoot.di.isMaterial ? Appearance.scaled(60) : Appearance.scaled(50)
            height: diMediaRoot.di.isMaterial ? diMediaRoot.di.pillHeight * 1.5 : diMediaRoot.di.pillHeight * 0.85
            // Not in the bar's own pill while the shape stands in for it (the shape's copy of this view hides its lead)
            live: (diMediaRoot.player?.isPlaying ?? false) && diMediaRoot.di.live
                && (diMediaRoot.leadHidden || !diMediaRoot.di.handedOver)
            points: End4PcState.visualizerPoints
            maxVisualizerValue: 1000
            smoothing: 2
            color: diMediaRoot.di.contentColor
            visible: diMediaRoot.islandConf.visualizerStyle === "wave"
        }

        Visualizer {
            id: islandVisualizer
            anchors {
                right: parent.right
                rightMargin: Appearance.scaled(10)
                verticalCenter: parent.verticalCenter
            }
            height: diMediaRoot.di.isMaterial ? diMediaRoot.di.pillHeight * 1.5 : diMediaRoot.di.pillHeight * 0.85
            isMaterial: false
            barCount: 5
            dotSize: Appearance.scaled(3)
            dotSpacing: Appearance.scaled(3)
            maxBarHeight: height
            contentColor: diMediaRoot.di.contentColor
            contentColorOverridden: true
            visible: !diMediaRoot.islandConf.showMediaControls && diMediaRoot.islandConf.visualizerStyle === "dots"
        }

        RowLayout {
            id: mediaControlsRow
            anchors {
                right: parent.right
                rightMargin: diMediaRoot.di.isMaterial ? Appearance.scaled(2) : Appearance.scaled(4)
                top: parent.top
                bottom: parent.bottom
            }
            // The buttons touch and never overlap (the fork's 20 px ones overlapped by 4)
            spacing: 0
            visible: diMediaRoot.islandConf.showMediaControls

            DiButton {
                Layout.fillHeight: true
                visible: diMediaRoot.player?.canGoPrevious ?? false
                icon: "skip_previous"
                iconSize: diMediaRoot.di.isMaterial ? Appearance.scaled(20) : Appearance.scaled(16)
                color: diMediaRoot.di.contentColor
                label: Tr.tr("Previous track")
                onClicked: diMediaRoot.player?.previous()
            }

            DiButton {
                Layout.fillHeight: true
                icon: (diMediaRoot.player?.isPlaying ?? false) ? "pause" : "play_arrow"
                iconSize: diMediaRoot.di.isMaterial ? Appearance.scaled(20) : Appearance.scaled(18)
                color: diMediaRoot.di.contentColor
                label: (diMediaRoot.player?.isPlaying ?? false) ? Tr.tr("Pause") : Translation.tr("Play")
                onClicked: diMediaRoot.player?.togglePlaying()
            }

            DiButton {
                Layout.fillHeight: true
                visible: diMediaRoot.player?.canGoNext ?? false
                icon: "skip_next"
                iconSize: diMediaRoot.di.isMaterial ? Appearance.scaled(20) : Appearance.scaled(16)
                color: diMediaRoot.di.contentColor
                label: Tr.tr("Next track")
                onClicked: diMediaRoot.player?.next()
            }
        }
    }
}
