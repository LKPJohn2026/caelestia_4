// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiNotifs.qml; caelestia4 changes: the notification is Caelestia's (the island's latestNotification), its texts shown as plain text, the icon through IconPath, hover and click do what Caelestia's popup does (End4PcNotifications), the corner shows the notification's age, the island is reached through `di`, texts in the island's contentColor, a popup that ends stays drawn while the view fades out
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets

// caelestia4: the island's notification popup (the newest, a critical one first), one line of summary and one of body. Summary, body and icon name come from
// whatever app sent the notification: the texts are plain text (a summary with markup must not draw images or links
// in the bar), and the icon is resolved by name through IconPath like the rest of the port.
Item {
    id: diNotifsRoot
    required property Item di
    anchors.fill: parent

    readonly property var notif: diNotifsRoot.di.latestNotification
    // What is drawn: the last popup there was. The island fades this view out after its popup ended (DiViewSwitch), and
    // the texts must not go blank before that. Hover and click act on `notif` only. A QtObject property: null once the
    // notification is destroyed.
    property QtObject drawnNotif: null

    // Hovering keeps the popup up, as on Caelestia's popup (End4PcNotifications.holdExpiry): the one held is let go
    // when the pointer leaves, when another notification takes the pill, and when this view goes (a QtObject property,
    // so a notification destroyed meanwhile reads as null here and is not touched).
    property QtObject heldNotif: null
    function updateHold(): void {
        const want = hover.hovered ? diNotifsRoot.notif : null;
        if (want === diNotifsRoot.heldNotif)
            return;
        if (diNotifsRoot.heldNotif)
            End4PcNotifications.holdExpiry(diNotifsRoot.heldNotif, false);
        diNotifsRoot.heldNotif = want;
        if (want)
            End4PcNotifications.holdExpiry(want, true);
    }
    onNotifChanged: {
        if (diNotifsRoot.notif)
            diNotifsRoot.drawnNotif = diNotifsRoot.notif;
        diNotifsRoot.updateHold();
    }
    Component.onCompleted: diNotifsRoot.drawnNotif = diNotifsRoot.notif
    Component.onDestruction: {
        if (diNotifsRoot.heldNotif)
            End4PcNotifications.holdExpiry(diNotifsRoot.heldNotif, false);
    }

    HoverHandler {
        id: hover
        onHoveredChanged: diNotifsRoot.updateHold()
    }
    readonly property string appIcon: diNotifsRoot.drawnNotif?.appIcon ?? ""

    Image {
        id: notifIcon
        width: Appearance.scaled(20)
        height: Appearance.scaled(20)
        anchors {
            left: parent.left
            leftMargin: diNotifsRoot.di.isMaterial ? Appearance.scaled(4) : Appearance.scaled(12)
            verticalCenter: parent.verticalCenter
        }
        source: diNotifsRoot.appIcon !== "" ? IconPath.iconPath(diNotifsRoot.appIcon, "notification-symbolic") : ""
        visible: diNotifsRoot.appIcon !== ""
        fillMode: Image.PreserveAspectFit
        sourceSize: WidgetScale.sourceSize(notifIcon, width, height)
        asynchronous: true
    }

    MaterialShapeWrappedMaterialSymbol {
        anchors {
            left: parent.left
            leftMargin: diNotifsRoot.di.isMaterial ? 0 : Appearance.scaled(4)
            verticalCenter: parent.verticalCenter
        }
        wrappedShape: MaterialShape.Shape.Cookie12Sided
        color: Appearance.colors.colPrimary
        colSymbol: Appearance.colors.colOnPrimary
        text: "notifications"
        iconSize: diNotifsRoot.di.isMaterial ? Appearance.scaled(20) : Appearance.scaled(14)
        fill: 1
        padding: Appearance.scaled(4)
        visible: diNotifsRoot.appIcon === ""
    }

    ColumnLayout {
        anchors {
            left: notifIcon.right
            leftMargin: diNotifsRoot.di.isMaterial ? Appearance.scaled(14) : Appearance.scaled(2)
            verticalCenter: parent.verticalCenter
            right: nowLabel.left
            rightMargin: Appearance.scaled(8)
        }
        spacing: diNotifsRoot.di.isMaterial ? -Appearance.scaled(2) : -Appearance.scaled(4)

        StyledText {
            Layout.fillWidth: true
            text: String(diNotifsRoot.drawnNotif?.summary ?? "").replace(/\n/g, " ")
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: diNotifsRoot.di.contentColor
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            maximumLineCount: 1
        }
        StyledText {
            Layout.fillWidth: true
            text: String(diNotifsRoot.drawnNotif?.body ?? "").replace(/\n/g, " ")
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: diNotifsRoot.di.contentColor
            opacity: 0.7
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            maximumLineCount: 1
        }
    }

    // A click runs the single action as Caelestia's popup does with notifs.actionOnClick, then takes the popup down
    // (End4PcNotifications.activate; it stays in Caelestia's notification list). The island shows the next one, if any
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: End4PcNotifications.activate(diNotifsRoot.notif)
    }

    StyledText {
        id: nowLabel
        anchors {
            right: parent.right
            top: parent.top
            rightMargin: Appearance.scaled(10)
            topMargin: Appearance.scaled(8)
        }
        // The notification's age as Caelestia shows it ("now", "5m", "now ×3", ...); the fork showed the clock here
        text: diNotifsRoot.drawnNotif?.whenStr ?? ""
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.small - Appearance.scaled(2)
        color: diNotifsRoot.di.contentColor
        opacity: 0.8
    }
}
