pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus.common

PageBase {
    id: root

    readonly property bool favourites: nState.selectedWallpaperCategory === nState.favouriteWallpapers

    title: {
        if (favourites)
            return Tr.tr("Favourites");
        const c = nState.selectedWallpaperCategory;
        return c.slice(0, 1).toUpperCase() + c.slice(1);
    }
    isSubPage: true

    GridLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        columns: Config.nexus.wallpapersPerRow
        rowSpacing: Tokens.spacing.medium
        columnSpacing: Tokens.spacing.large

        // caelestia4: the last heart was taken away here
        StyledText {
            Layout.columnSpan: Config.nexus.wallpapersPerRow
            Layout.fillWidth: true
            visible: root.favourites && WallpaperLibrary.shownFavourites.length === 0
            text: Tr.tr("No favourites yet: press the heart on a wallpaper")
            color: Colours.palette.m3outline
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: {
                // caelestia4: favourites can be anywhere, so they are only a path and a name
                const walls = root.favourites ? WallpaperLibrary.shownFavourites.map(p => ({
                            path: p,
                            name: p.slice(p.lastIndexOf("/") + 1)
                        })) : Wallpapers.list.filter(w => Wallpapers.getCategoryFor(w) === root.nState.selectedWallpaperCategory).sort((a, b) => a.name.localeCompare(b.name));
                while (walls.length < Config.nexus.wallpapersPerRow)
                    walls.push(null);
                return walls;
            }

            WallItem {
                required property var modelData

                // Empty placeholders for sizing
                opacity: modelData ? 1 : 0
                enabled: modelData

                source: String(modelData?.path ?? "")
                text: modelData?.name ?? ""
                favouritePath: modelData?.path ?? ""
                onClicked: {
                    Wallpapers.setWallpaper(modelData.path);
                    root.nState.closeSubPage();
                    root.nState.closeSubPage();
                }
            }
        }
    }
}
