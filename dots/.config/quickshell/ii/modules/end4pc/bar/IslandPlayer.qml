// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/Player.qml and modules/common/widgets/PlayerContent.qml; caelestia4 changes: one file, no shell or curl cover-art download (Qt loads the player's art URL, as DockMedia), art colour only from local art with the AdaptedMaterialScheme colours inlined, no lyrics, equalizer or volume dial (not ported), track text shown as plain text, its position timer only while the panel is live
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris

// caelestia4: the fork's media player card (what its Super+M showed under the bar, modules/ii/mediaControls), the first
// card of the island's expanded panel (IslandPanel.qml): the cover blurred behind, the art, title, artist, the time, a
// wavy seek slider (a progress bar when the player cannot seek), previous / play-pause / next, and the visualiser wave
// (End4PcState.visualizerPoints, Caelestia's cava, wanted while a panel is open).
// - Cover art: the fork downloaded http(s) art through bash running curl with the URL pasted into the command (plan
//   D6). Here no process runs: the images are given the player's art URL (CA.Players.getArtUrl: http, https, file or a
//   data image) and Qt loads it, as DockMedia and the bar's media item do. The tint is quantized from local art only
//   (ColorQuantizer reads files, not the network); with remote art the card takes the theme's primary colour.
// - Left out: the lyrics view (it also wrote the owner's bar config), the equalizer button (that window is not ported)
//   and the volume dial over the art (MaterialDial is not ported). Everything else keeps the fork's layout, sizes and
//   animations.
Item {
    id: root
    required property MprisPlayer player
    // The panel is on screen and not behind the lock (its host's `live`): only then does the position timer run
    property bool live: true
    property real radius: Appearance.rounding.normal
    property list<real> visualizerPoints: []
    property real maxVisualizerValue: 1000
    property int visualizerSmoothing: 2

    readonly property real cardMargin: Appearance.sizes.elevationMargin

    readonly property string artUrl: root.player ? CA.Players.getArtUrl(root.player) : ""
    readonly property string displayedArtFilePath: {
        const u = root.artUrl;
        if (!u)
            return "";
        if (u.startsWith("/"))
            return FileUtils.fileUrl(u);
        if (u.startsWith("file:/") || u.startsWith("data:image/") || u.startsWith("http://") || u.startsWith("https://"))
            return u;
        return "";
    }
    readonly property bool artIsLocal: root.displayedArtFilePath.startsWith("file:/")
        || root.displayedArtFilePath.startsWith("data:image/")

    property color artDominantColor: ColorUtils.mix(
        (root.artIsLocal ? colorQuantizer?.colors[0] : undefined) ?? Appearance.colors.colPrimary,
        Appearance.colors.colPrimaryContainer,
        0.8)

    // The fork's AdaptedMaterialScheme (modules/common/models), only the colours this card uses (as DockMedia)
    readonly property QtObject blendedColors: QtObject {
        readonly property color color: root.artDominantColor
        readonly property bool colorIsDark: color.hslLightness < 0.5
        readonly property color colLayer0: ColorUtils.mix(Appearance.colors.colLayer0, color, (colorIsDark && Appearance.m3colors.darkmode) ? 0.6 : 0.5)
        readonly property color colLayer1: ColorUtils.mix(Appearance.colors.colLayer1, color, 0.5)
        readonly property color colOnLayer0: ColorUtils.mix(Appearance.colors.colOnLayer0, color, 0.5)
        readonly property color colSubtext: ColorUtils.mix(Appearance.colors.colOnLayer1, color, 0.5)
        readonly property color colPrimary: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.colors.colPrimary, color), color, 0.5)
        readonly property color colPrimaryHover: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.colors.colPrimaryHover, color), color, 0.3)
        readonly property color colPrimaryActive: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.colors.colPrimaryActive, color), color, 0.3)
        readonly property color colSecondaryContainer: ColorUtils.mix(Appearance.m3colors.m3secondaryContainer, color, 0.15)
        readonly property color colSecondaryContainerHover: ColorUtils.mix(Appearance.colors.colSecondaryContainerHover, color, 0.3)
        readonly property color colSecondaryContainerActive: ColorUtils.mix(Appearance.colors.colSecondaryContainerActive, color, 0.5)
        readonly property color colOnPrimary: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.m3colors.m3onPrimary, color), color, 0.5)
        readonly property color colOnSecondaryContainer: ColorUtils.mix(Appearance.m3colors.m3onSecondaryContainer, color, 0.5)
    }

    ColorQuantizer {
        id: colorQuantizer
        source: root.artIsLocal ? root.displayedArtFilePath : ""
        depth: 0
        rescaleSize: 1
    }

    // MPRIS sends no position updates while playing: the fork asked for one every resources.updateInterval. Here only
    // while the panel is live (it exists only while expanded) and the player plays.
    Timer {
        id: positionTimer
        running: root.live && root.player?.playbackState == MprisPlaybackState.Playing
        interval: Config.options.resources.updateInterval
        repeat: true
        onTriggered: root.player?.positionChanged()
    }

    implicitWidth: Appearance.sizes.mediaControlsWidth
    implicitHeight: Appearance.sizes.mediaControlsHeight

    StyledRectangularShadow {
        target: background
    }

    Rectangle {
        id: background
        anchors.fill: parent
        anchors.margins: root.cardMargin
        color: ColorUtils.applyAlpha(root.blendedColors.colLayer0, 1)
        radius: root.radius

        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: background.width
                height: background.height
                radius: background.radius
            }
        }

        Image {
            id: blurredArt
            anchors.fill: parent
            source: root.displayedArtFilePath
            sourceSize.width: background.width
            sourceSize.height: background.height
            fillMode: Image.PreserveAspectCrop
            cache: false
            antialiasing: true
            asynchronous: true

            layer.enabled: true
            layer.effect: StyledBlurEffect {}

            Rectangle {
                anchors.fill: parent
                color: ColorUtils.transparentize(root.blendedColors.colLayer0, 0.3)
                radius: root.radius
            }
        }

        WaveVisualizer {
            anchors.fill: parent
            live: root.live && (root.player?.isPlaying ?? false)
            points: root.visualizerPoints
            maxVisualizerValue: root.maxVisualizerValue
            smoothing: root.visualizerSmoothing
            color: root.blendedColors.colPrimary
        }

        // ---- the fork's PlayerContent (its lyrics-mode interpolation left out: always the normal layout)
        Item {
            id: content
            anchors.fill: parent

            readonly property real pad: 13
            readonly property real gap: 15
            readonly property real artSize: 114
            readonly property real textX: pad + artSize + gap
            readonly property real textWidth: Math.max(0, width - textX - pad)
            readonly property real bottomPad: 13
            readonly property real rowSpacing: 5
            readonly property real rowHeight: Math.max(24, progressBarContainer.implicitHeight)
            readonly property real rowY: content.height - content.bottomPad - content.rowHeight

            component TrackChangeButton: RippleButton {
                implicitWidth: 24
                implicitHeight: 24
                property var iconName
                colBackground: ColorUtils.transparentize(root.blendedColors.colSecondaryContainer, 1)
                colBackgroundHover: root.blendedColors.colSecondaryContainerHover
                colRipple: root.blendedColors.colSecondaryContainerActive
                contentItem: MaterialSymbol {
                    iconSize: Appearance.font.pixelSize.huge
                    fill: 1
                    horizontalAlignment: Text.AlignHCenter
                    color: root.blendedColors.colOnSecondaryContainer
                    text: iconName
                    Behavior on color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                    }
                }
            }

            Rectangle {
                id: artBackground
                x: content.pad
                y: content.pad
                width: content.artSize
                height: content.artSize
                radius: Appearance.rounding.verysmall
                color: ColorUtils.transparentize(root.blendedColors.colLayer1, 0.5)

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: artBackground.width
                        height: artBackground.height
                        radius: artBackground.radius + 6
                    }
                }

                StyledImage {
                    anchors.fill: parent
                    source: root.displayedArtFilePath
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    antialiasing: true
                    sourceSize.width: 150
                    sourceSize.height: 150
                }
            }

            StyledText {
                id: trackTitle
                x: content.textX
                y: content.pad
                width: content.textWidth
                font.pixelSize: Appearance.font.pixelSize.large
                color: root.blendedColors.colOnLayer0
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: StringUtils.cleanMusicTitle(root.player?.trackTitle) || Translation.tr("Untitled")
                animateChange: true
                animationDistanceX: 6
                animationDistanceY: 0
            }

            StyledText {
                id: trackArtist
                x: content.textX
                y: trackTitle.y + trackTitle.implicitHeight + 2
                width: content.textWidth
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.blendedColors.colSubtext
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.player?.trackArtist ?? ""
                animateChange: true
                animationDistanceX: 6
                animationDistanceY: 0
            }

            StyledText {
                id: trackTime
                x: content.textX
                y: content.rowY - height - 5
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.blendedColors.colSubtext
                elide: Text.ElideRight
                font.features: {
                    "tnum": 1
                }
                textFormat: Text.PlainText
                text: `${StringUtils.friendlyTimeForSeconds(root.player?.position ?? 0)} / ${StringUtils.friendlyTimeForSeconds(root.player?.length ?? 0)}`
            }

            TrackChangeButton {
                id: prevButton
                x: content.textX
                y: content.rowY + (content.rowHeight - height) / 2
                iconName: "skip_previous"
                downAction: () => root.player?.previous()
            }

            Item {
                id: progressBarContainer
                x: prevButton.x + prevButton.width + content.rowSpacing
                y: content.rowY
                width: Math.max(0, nextButton.x - content.rowSpacing - x)
                implicitHeight: Math.max(sliderLoader.implicitHeight, progressBarLoader.implicitHeight)
                height: content.rowHeight

                Loader {
                    id: sliderLoader
                    anchors.fill: parent
                    active: root.player?.canSeek ?? false
                    sourceComponent: StyledSlider {
                        configuration: StyledSlider.Configuration.Wavy
                        highlightColor: root.blendedColors.colPrimary
                        trackColor: root.blendedColors.colSecondaryContainer
                        handleColor: root.blendedColors.colPrimary
                        value: (root.player?.length ?? 0) > 0 ? root.player.position / root.player.length : 0
                        onMoved: {
                            if (root.player)
                                root.player.position = value * root.player.length;
                        }
                    }
                }

                Loader {
                    id: progressBarLoader
                    anchors {
                        verticalCenter: parent.verticalCenter
                        left: parent.left
                        right: parent.right
                    }
                    active: !(root.player?.canSeek ?? false)
                    sourceComponent: StyledProgressBar {
                        wavy: root.player?.isPlaying ?? false
                        highlightColor: root.blendedColors.colPrimary
                        trackColor: root.blendedColors.colSecondaryContainer
                        value: (root.player?.length ?? 0) > 0 ? root.player.position / root.player.length : 0
                    }
                }
            }

            TrackChangeButton {
                id: nextButton
                x: content.width - content.pad - width
                y: content.rowY + (content.rowHeight - height) / 2
                iconName: "skip_next"
                downAction: () => root.player?.next()
            }

            RippleButton {
                id: playPauseButton
                x: content.width - content.pad - width
                y: content.rowY - height - 5
                property real size: 44
                implicitWidth: size
                implicitHeight: size
                downAction: () => root.player?.togglePlaying()

                buttonRadius: root.player?.isPlaying ? Appearance?.rounding.normal : size / 2
                colBackground: root.player?.isPlaying ? root.blendedColors.colPrimary : root.blendedColors.colSecondaryContainer
                colBackgroundHover: root.player?.isPlaying ? root.blendedColors.colPrimaryHover : root.blendedColors.colSecondaryContainerHover
                colRipple: root.player?.isPlaying ? root.blendedColors.colPrimaryActive : root.blendedColors.colSecondaryContainerActive

                contentItem: MaterialSymbol {
                    iconSize: Appearance.font.pixelSize.huge
                    fill: 1
                    horizontalAlignment: Text.AlignHCenter
                    color: root.player?.isPlaying ? root.blendedColors.colOnPrimary : root.blendedColors.colOnSecondaryContainer
                    text: root.player?.isPlaying ? "pause" : "play_arrow"
                    Behavior on color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                    }
                }
            }
        }
    }
}
