import QtQuick
import Caelestia.Config
import qs.modules.common.functions
import qs.services

// caelestia4: where the wallpaper's subject is (services/SubjectCut.qml), as a picture that is never shown: white, with
// the subject in its alpha. It lies on the wallpaper, framed as that is, and goes along with its zoom and parallax;
// pcwidgets/ClockBehindSubject.qml takes the part under the clock and makes the clock see-through there. So nothing of the
// wallpaper is drawn a second time, and nothing changes its place in front or behind
Item {
    id: root

    required property string wallpaperPath // what the screen shows
    required property bool settled // and all it shows: no transition, no video
    property string screenName

    readonly property var entry: SubjectCut.entryFor(wallpaperPath)
    readonly property string file: entry?.mask ?? ""
    readonly property bool ready: settled && image.status === Image.Ready
    // how much of it counts: nothing at once when the wallpaper changes, and it comes slowly
    property real strength: 0

    visible: false

    onReadyChanged: {
        if (ready) {
            appear.start();
        } else {
            appear.stop();
            strength = 0;
        }
    }

    NumberAnimation {
        id: appear

        target: root
        property: "strength"
        from: 0
        to: 1
        duration: 300 * Tokens.anim.durations.scale
        easing.type: Easing.OutCubic
    }

    Image {
        id: image

        anchors.fill: parent
        source: root.file ? FileUtils.fileUrl(root.file) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        opacity: root.strength
    }
}
