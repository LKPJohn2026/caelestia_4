pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.caelestia.background.pcwidgets
import qs.modules.caelestia.adapters as CA // caelestia4: Hypr, for desktopCovered

AbstractBackgroundWidget {
    id: root

    configEntryName: "sticker"
    hoverEnabled: true
    // caelestia4: the placeholder sits on the wallpaper: its colour comes from it
    needsColText: root.imagePath === "" || (stickerLoader.item as Image)?.status !== Image.Ready

    property string imagePath: Config.options.background.widgets.sticker.path ?? ""
    property bool dropHover: false
    property real widgetSize: Config.options.background.widgets.sticker.size ?? 200
    property real widgetRotation: Config.options.background.widgets.sticker.rotation ?? 0
    property color outlineColor: Config.options.background.widgets.sticker.outlineColor !== ""
        ? Config.options.background.widgets.sticker.outlineColor
        : "#ffffff"
    property real outlineWidth: Config.options.background.widgets.sticker.outlineWidth ?? 8

    // caelestia4: a GIF or WebP plays (AnimatedImage); a single-frame one stops by itself after its first frame. Any
    // other file, or one AnimatedImage can't read, stays on the plain Image as before
    property bool animatedFailed: false
    onImagePathChanged: animatedFailed = false
    readonly property bool animated: !animatedFailed && /\.(gif|webp)$/i.test(root.imagePath)
    // caelestia4: frames only while the desktop shows: not behind the lock screen, and not while windows cover this
    // screen's desktop (each frame redraws the sticker and its shadow layer). Paused, not stopped, so it goes on from
    // the same frame. Same rule as the desktop visualizer's desktopCovered (visualizer/VisualizerWidget.qml): a tiled
    // or fullscreen window on the screen's workspace; floating windows alone leave the desktop showing
    readonly property bool desktopCovered: root.animated && (CA.Hypr.monitorFor((QsWindow.window as QsWindow)?.screen)?.activeWorkspace?.toplevels?.values
        .some(t => !t.lastIpcObject?.floating || (t.lastIpcObject?.fullscreen ?? 0) > 0) ?? false)
    readonly property bool framesWanted: root.animated && root.visible && !GlobalStates.screenLocked && !root.desktopCovered

    onDoubleClicked: (mouse) => {
        if (mouse.button !== Qt.LeftButton) return
        root.widgetRotation = 0
        Config.options.background.widgets.sticker.rotation = 0
    }

    implicitWidth: contentItem.implicitWidth
    implicitHeight: contentItem.implicitHeight

    Item {
        id: contentItem
        implicitWidth: root.widgetSize
        implicitHeight: root.widgetSize
        rotation: root.widgetRotation

        Behavior on implicitWidth {
            animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
        }
        Behavior on implicitHeight {
            animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
        }

        Loader {
            id: stickerLoader
            anchors.fill: parent
            sourceComponent: root.animated ? animatedSticker : staticSticker
        }

        Component {
            id: staticSticker

            StyledImage {
                // caelestia4: anchored, not sized by the Loader, so the first load already has its sourceSize
                anchors.fill: parent
                source: root.imagePath !== "" ? root.imagePath : ""
                fillMode: Image.PreserveAspectFit
                cache: false
                antialiasing: true
                sourceSize.width: width * root.renderScale
                sourceSize.height: height * root.renderScale
                visible: root.imagePath !== "" && status === Image.Ready

                layer.enabled: true
                layer.textureSize: Qt.size(width * root.renderScale, height * root.renderScale)
                layer.effect: stickerShadow
            }
        }

        // caelestia4: AnimatedImage honours sourceSize (frames decoded at the drawn size). While paused no frame
        // changes, so the shadow layer is not rendered again
        Component {
            id: animatedSticker

            AnimatedImage {
                anchors.fill: parent
                source: root.imagePath
                fillMode: Image.PreserveAspectFit
                cache: false
                asynchronous: true
                antialiasing: true
                sourceSize.width: width * root.renderScale
                sourceSize.height: height * root.renderScale
                paused: !root.framesWanted
                visible: status === Image.Ready
                onStatusChanged: if (status === Image.Error) root.animatedFailed = true
                // caelestia4: StyledImage's fade-in
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }

                layer.enabled: true
                layer.textureSize: Qt.size(width * root.renderScale, height * root.renderScale)
                layer.effect: stickerShadow
            }
        }

        Component {
            id: stickerShadow

            DropShadow {
                horizontalOffset: 0
                verticalOffset: 0
                radius: 4
                spread: root.outlineWidth / 24
                samples: 24
                color: root.outlineColor
                transparentBorder: true
            }
        }

        MaterialSymbol {
            anchors.centerIn: parent
            iconSize: contentItem.implicitWidth / 3
            text: root.dropHover ? "download" : "sticker"
            fill: root.dropHover ? 1 : 0
            color: root.dropHover
                ? Appearance.colors.colPrimary
                : root.colText // caelestia4: on the wallpaper itself
            visible: root.imagePath === "" || (stickerLoader.item as Image)?.status !== Image.Ready
            Behavior on color { animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this) }
        }

        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onEntered: (drag) => {
                drag.accept(Qt.CopyAction)
                root.dropHover = true
            }
            onExited: {
                root.dropHover = false
            }
            onDropped: (drop) => {
                if (drop.hasUrls && drop.urls.length > 0) {
                    var cleanPath = drop.urls[0].toString().replace(/^file:\/\//, "")
                    var ext = cleanPath.split(".").pop().toLowerCase()
                    var accepted = ["png", "svg", "webp", "gif"] 
                    if (accepted.indexOf(ext) !== -1) {
                        Config.options.background.widgets.sticker.path = cleanPath
                    }
                }
                root.dropHover = false
            }
        }

        ResizeHandler {
            anchorItem: stickerLoader
            hoverActive: root.containsMouse
            locked: Config.options.background.widgetsLocked
            currentWidth: root.widgetSize
            resizeMode: "diagonal"
            rotatable: true
            currentRotation: root.widgetRotation
            z: 1
            onResized: (newValue) => {
                root.widgetSize = Math.max(60, newValue)
            }
            onResizeFinished: {
                Config.options.background.widgets.sticker.size = root.widgetSize
            }
            onRotated: (newAngle) => {
                root.widgetRotation = newAngle
            }
            onRotateFinished: {
                Config.options.background.widgets.sticker.rotation = root.widgetRotation
            }
        }
    }
}