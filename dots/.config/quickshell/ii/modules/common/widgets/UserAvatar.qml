import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell.Io
import Qt5Compat.GraphicalEffects

Rectangle {
    id: root

    property real iconSize: 32
    property color iconColor: Appearance.colors.colOnPrimaryContainer
    readonly property alias status: avatarImage.status
    readonly property string picturePath: Config.options.profile.avatarPath !== "" && Config.options.profile.avatarPicture !== ""
        ? Config.options.profile.avatarPicture
        : `${FileUtils.trimFileProtocol(Directories.home)}/.face`
    // caelestia4: ~/.face written over (a preset's avatar) keeps its path: a new query has the picture loaded again
    property int revision

    FileView {
        path: root.picturePath
        preload: false
        watchChanges: true
        printErrors: false
        onFileChanged: root.revision++
    }

    implicitWidth: 48
    implicitHeight: 48
    radius: width / 2
    color: avatarImage.status !== Image.Ready ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1

    Image {
        id: avatarImage
        anchors.fill: parent
        anchors.margins: root.border.width
        source: `${FileUtils.fileUrl(root.picturePath)}?${root.revision}`
        sourceSize: WidgetScale.sourceSize(avatarImage, width * 1.1, height * 1.1) // 1.1: the bar's avatar grows that much under the pointer
        fillMode: Image.PreserveAspectCrop
        cache: false
        visible: status === Image.Ready
        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: avatarImage.width
                height: avatarImage.height
                radius: Math.max(0, root.radius - root.border.width)
            }
        }
    }

    MaterialSymbol {
        anchors.centerIn: parent
        text: "account_circle"
        iconSize: root.iconSize
        color: root.iconColor
        visible: avatarImage.status !== Image.Ready
    }
}
