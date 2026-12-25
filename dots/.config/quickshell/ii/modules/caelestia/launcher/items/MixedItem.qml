import QtQuick
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters

// caelestia4: a row of the launcher's list of apps, and of the mixed one (services/unified.js): an app as AppItem, any
// other kind as an end-4 search result
Item {
    id: root

    required property var modelData // { key, kind, entry | result }
    required property ScreenState screenState

    function activate(): void {
        row.item?.activate();
    }

    implicitHeight: row.implicitHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    Loader {
        id: row

        anchors.left: parent.left
        anchors.right: parent.right
        sourceComponent: root.modelData?.kind === "app" ? appItem : resultItem
    }

    Component {
        id: appItem

        AppItem {
            modelData: root.modelData?.entry ?? null
            screenState: root.screenState
        }
    }

    Component {
        id: resultItem

        E4ResultItem {
            modelData: root.modelData?.result ?? null
            screenState: root.screenState
            current: root.ListView.isCurrentItem
        }
    }
}
