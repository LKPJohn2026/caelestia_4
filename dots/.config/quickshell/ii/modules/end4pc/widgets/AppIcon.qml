// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/AppIcon.qml; caelestia4 changes: Quickshell's IconImage instead of Kirigami's Icon, no cross-fade
import QtQuick
import Quickshell.Widgets

// caelestia4: the fork drew app icons with org.kde.kirigami's Icon, which nothing else in this shell uses and the
// install does not list as a dependency. Its callers (the bar's workspace app icons) always pass an image URL
// (Quickshell.iconPath through the icon lookup), so Quickshell's IconImage shows the same picture without it.
// What is lost is Kirigami's cross-fade when the icon changes; `animated` is kept so the fork's callers still compile,
// and does nothing.
IconImage {
    id: root

    property bool animated: true

    implicitSize: 26
}
