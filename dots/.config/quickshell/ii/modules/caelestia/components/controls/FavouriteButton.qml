import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.modules.common.widgets as EW // caelestia4: keep (tooltips)
import qs.modules.caelestia.adapters

// caelestia4: the heart on a wallpaper's tile: filled while it is a favourite, a click adds or removes it
IconButton {
    id: root

    required property string path
    readonly property bool favourite: WallpaperLibrary.isFavourite(path)

    type: IconButton.Tonal
    icon: "favorite"
    font: Tokens.font.icon.small
    isToggle: true
    checked: favourite
    onClicked: WallpaperLibrary.toggleFavourite(path)

    Accessible.role: Accessible.CheckBox
    Accessible.name: tip.text
    Accessible.checkable: true
    Accessible.checked: favourite
    Accessible.onPressAction: clicked()

    EW.StyledToolTip {
        id: tip

        text: root.favourite ? Tr.tr("Remove from favourites") : Tr.tr("Add to favourites")
    }
}
