// caelestia4: end-4's wallpaper selector (Ctrl+Super+T) in Caelestia style. Same service (end-4 Wallpapers: folder
// model with history, search, apply through switchwall.sh), same IPC / shortcuts / keys; Caelestia's cached thumbnails
// (Caelestia.Multimedia's Visual: cached, sized to the tile) instead of end-4's thumbnail script. Videos are listed too (mpvpaper plays them).
// Keys: type to search (/ focuses it), arrows move, Enter applies or opens a folder, Alt+Left/Right/Up back/forward/up,
// Ctrl+L edits the path, Ctrl+V with a copied file/folder goes there, Esc closes. Mouse back/forward buttons work.
// The filters over the grid (shape, colour) search the folders inside this one too, and show files only. The heart on
// a tile, or Ctrl+D, makes it a favourite; Favourites on the left lists them, from any folder.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Caelestia.Config
import Caelestia.Multimedia
import Caelestia.I18n
import qs as E4G // caelestia4: keep (GlobalStates)
import qs.services as E4 // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.common.functions as E4F // caelestia4: keep
import qs.modules.common.widgets as EW // caelestia4: keep (tooltips)
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.components.images
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import "../adapters/wallpaperlib.js" as WallpaperLib

Scope {
    id: root

    function toggle(): void {
        if (E4C.Config.options.wallpaperSelector.useSystemFileDialog) {
            E4.Wallpapers.openFallbackPicker(E4C.Appearance.m3colors.darkmode);
            return;
        }
        E4G.GlobalStates.wallpaperSelectorOpen = !E4G.GlobalStates.wallpaperSelectorOpen;
    }

    LazyLoader {
        active: E4G.GlobalStates.wallpaperSelectorOpen

        StyledWindow {
            id: win

            screen: Quickshell.screens.find(s => s.name === Hypr.focusedMonitor?.name) ?? Quickshell.screens[0]
            name: "wallpaper-selector"
            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            // Scrim: click outside the panel to close
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colours.palette.m3scrim, 0.35)
                opacity: 0
                Component.onCompleted: opacity = 1

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: E4G.GlobalStates.wallpaperSelectorOpen = false
                }
            }

            Panel {
                anchors.centerIn: parent
                width: Math.min(win.width * 0.7, 1400)
                height: Math.min(win.height * 0.78, 880)
            }
        }
    }

    component Panel: StyledRect {
        id: panel

        property bool darkMode: E4C.Appearance.m3colors.darkmode
        property bool editingPath: false
        readonly property int columns: Math.max(3, Math.floor(grid.width / 280))

        // The filters. With one on, the grid shows `found` in place of the folder; gone when the selector closes
        property string shape // "", "screen" or one of wallpaperlib.js' shapes
        property string colour // "" or a name from scripts/caelestia4/wallpaper-index.py
        property bool favourites // the Favourites place: those instead of a folder
        readonly property bool filtering: WallpaperLib.filtering({
            shape: shape,
            colour: colour,
            favourites: favourites
        })
        property var foundPaths: []
        property string foundFor // the filters, the search and the folder they were found with

        function find(): void {
            findSoon.stop();
            const filter = {
                shape: panel.shape,
                colour: panel.colour,
                favourites: panel.favourites,
                text: search.text
            };
            // (not the property: it may not have followed the change that brought us here yet)
            if (!WallpaperLib.filtering(filter)) {
                panel.foundFor = "";
                panel.foundPaths = [];
                found.clear();
                return;
            }
            const names = {};
            for (const w of Wallpapers.list)
                names[w.path] = w.relativePath;
            const index = WallpaperLibrary.index;
            const ratio = WallpaperLibrary.screenRatio;
            const from = panel.favourites ? [...WallpaperLibrary.shownFavourites] : WallpaperLib.libraryPart(Paths.toLocalFile(E4.Wallpapers.directory), Paths.wallsdir, Object.keys(names));
            const paths = from.filter(p => WallpaperLib.matches(names[p] ?? p, index[p], filter, ratio));
            const rows = list => list.map(p => ({
                        filePath: p,
                        fileName: p.slice(p.lastIndexOf("/") + 1),
                        fileIsDir: false
                    }));
            const asked = JSON.stringify([filter, String(E4.Wallpapers.directory)]);
            if (asked !== panel.foundFor) {
                panel.foundFor = asked;
                panel.foundPaths = paths;
                found.clear();
                found.append(rows(paths));
                grid.current = 0;
                grid.positionViewAtBeginning();
                return;
            }
            // The same question again (the index grew, a heart was taken away): no tile moves under the pointer or the
            // highlight
            const change = WallpaperLib.refill(panel.foundPaths, paths, grid.current);
            for (const row of change.gone)
                found.remove(row);
            if (change.added.length)
                found.append(rows(change.added));
            panel.foundPaths = change.list;
            grid.current = change.row;
        }

        function clearFilters(): void {
            panel.shape = "";
            panel.colour = "";
        }

        // Back from the favourites is the folder they were opened from
        function back(): void {
            if (panel.favourites)
                panel.favourites = false;
            else
                E4.Wallpapers.navigateBack();
        }

        function random(): void {
            if (panel.filtering)
                panel.choose(WallpaperLib.pick(panel.foundPaths, E4C.Config.options.background.wallpaperPath, Math.random()));
            else
                E4.Wallpapers.randomFromCurrentFolder(panel.darkMode);
        }

        onShapeChanged: find()
        onColourChanged: find()
        onFavouritesChanged: find()
        Component.onDestruction: E4.Wallpapers.searchQuery = "" // the next one opens with an empty search field

        ListModel {
            id: found
        }

        // Typing, and an index that fills in, come in quick succession
        Timer {
            id: findSoon

            interval: 100
            onTriggered: panel.find()
        }

        Connections {
            function onIndexChanged(): void {
                findSoon.restart();
            }

            function onShownFavouritesChanged(): void {
                panel.find();
            }

            target: WallpaperLibrary
        }

        Connections {
            function onListChanged(): void {
                findSoon.restart();
            }

            target: Wallpapers
        }

        Connections {
            function onDirectoryChanged(): void {
                panel.favourites = false;
                findSoon.restart();
            }

            target: E4.Wallpapers
        }

        function choose(path: string): void {
            if (!path)
                return;
            E4.Wallpapers.select(path, panel.darkMode);
            search.text = "";
        }

        function pasteLocation(event: var): void {
            const entry = E4.Cliphist.entries[0] ?? "";
            if (/^\d+\tfile:\/\/\S+/.test(entry)) {
                E4.Wallpapers.setDirectory(E4F.FileUtils.trimFileProtocol(decodeURIComponent(E4F.StringUtils.cleanCliphistEntry(entry))));
                event.accepted = true;
            } else {
                event.accepted = false;
            }
        }

        radius: Tokens.rounding.extraLarge
        color: Colours.palette.m3surface
        focus: true
        scale: 0.94
        opacity: 0
        Component.onCompleted: {
            scale = 1;
            opacity = 1;
            search.forceActiveFocus();
            WallpaperLibrary.want();
            WallpaperLibrary.checkFavourites();
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        // Swallow clicks so they don't reach the scrim; mouse back/forward navigate
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.BackButton | Qt.ForwardButton
            onPressed: event => {
                if (event.button === Qt.BackButton)
                    panel.back();
                else if (event.button === Qt.ForwardButton)
                    E4.Wallpapers.navigateForward();
            }
        }

        Keys.onPressed: event => event.accepted = panel.handleKey(event)

        // Shared by the panel and the search field (which forwards navigation keys here). true = handled.
        function handleKey(event: var): bool {
            const alt = event.modifiers & Qt.AltModifier;
            const ctrl = event.modifiers & Qt.ControlModifier;
            if (event.key === Qt.Key_Escape && shapeButton.expanded) {
                shapeButton.expanded = false;
            } else if (event.key === Qt.Key_Escape) {
                E4G.GlobalStates.wallpaperSelectorOpen = false;
            } else if (ctrl && event.key === Qt.Key_V) {
                panel.pasteLocation(event);
                return event.accepted;
            } else if (alt && event.key === Qt.Key_Up) {
                E4.Wallpapers.navigateUp();
            } else if (alt && event.key === Qt.Key_Left) {
                panel.back();
            } else if (alt && event.key === Qt.Key_Right) {
                E4.Wallpapers.navigateForward();
            } else if (ctrl && event.key === Qt.Key_L) {
                panel.editingPath = true;
            } else if (ctrl && event.key === Qt.Key_D) {
                grid.toggleFavourite();
            } else if (event.key === Qt.Key_Left) {
                grid.move(-1);
            } else if (event.key === Qt.Key_Right) {
                grid.move(1);
            } else if (event.key === Qt.Key_Up) {
                grid.move(-panel.columns);
            } else if (event.key === Qt.Key_Down) {
                grid.move(panel.columns);
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                grid.activate();
            } else {
                return false;
            }
            return true;
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.large

            // ---- Places
            StyledRect {
                Layout.fillHeight: true
                Layout.preferredWidth: Math.round(200 * Math.max(1, Config.appearance.font.scale))
                radius: Tokens.rounding.large
                color: Colours.tPalette.m3surfaceContainer

                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.extraSmall

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: Tokens.padding.small
                        Layout.bottomMargin: Tokens.spacing.medium
                        text: Tr.tr("Wallpapers")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.body.builders.large.weight(Font.Bold).build()
                    }

                    Repeater {
                        model: [
                            {
                                icon: "wallpaper",
                                name: Tr.tr("Wallpapers"),
                                path: `${E4C.Directories.pictures}/Wallpapers`
                            },
                            {
                                icon: "heart_check",
                                name: Tr.tr("Favourites"),
                                path: "",
                                favourites: true
                            },
                            ...(E4C.Config.options.policies.weeb === 1 ? [
                                    {
                                        icon: "favorite",
                                        name: Tr.tr("Homework"),
                                        path: `${E4C.Directories.pictures}/homework`
                                    }
                                ] : []),
                            {
                                icon: "image",
                                name: Tr.tr("Pictures"),
                                path: E4C.Directories.pictures
                            },
                            {
                                icon: "movie",
                                name: Tr.tr("Videos"),
                                path: E4C.Directories.videos
                            },
                            {
                                icon: "download",
                                name: Tr.tr("Downloads"),
                                path: E4C.Directories.downloads
                            },
                            {
                                icon: "description",
                                name: Tr.tr("Documents"),
                                path: E4C.Directories.documents
                            },
                            {
                                icon: "home",
                                name: Tr.tr("Home"),
                                path: E4C.Directories.home
                            }
                        ]

                        StyledRect {
                            id: place

                            required property var modelData
                            readonly property bool selected: panel.favourites ? !!modelData.favourites : E4.Wallpapers.effectiveDirectory === E4F.FileUtils.trimFileProtocol(modelData.path)

                            Layout.fillWidth: true
                            implicitHeight: placeRow.implicitHeight + Tokens.padding.medium * 2
                            radius: Tokens.rounding.full
                            color: Qt.alpha(Colours.palette.m3secondaryContainer, selected ? 1 : 0)

                            StateLayer {
                                color: place.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                                onClicked: {
                                    panel.favourites = !!place.modelData.favourites;
                                    if (!panel.favourites)
                                        E4.Wallpapers.setDirectory(place.modelData.path);
                                }
                            }

                            RowLayout {
                                id: placeRow

                                anchors.fill: parent
                                anchors.leftMargin: Tokens.padding.large
                                anchors.rightMargin: Tokens.padding.large
                                spacing: Tokens.spacing.medium

                                MaterialIcon {
                                    text: place.modelData.icon
                                    fill: place.selected ? 1 : 0
                                    color: place.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: place.modelData.name
                                    elide: Text.ElideRight
                                    color: place.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                                }
                            }
                        }
                    }
                }
            }

            // ---- Path bar, grid, toolbar
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    IconButton {
                        type: IconButton.Text
                        icon: "arrow_back"
                        onClicked: panel.back()
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "arrow_forward"
                        onClicked: E4.Wallpapers.navigateForward()
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "arrow_upward"
                        disabled: E4.Wallpapers.effectiveDirectory === "/"
                        onClicked: E4.Wallpapers.navigateUp()
                    }

                    // Path: click (or Ctrl+L) to type one
                    StyledRect {
                        Layout.fillWidth: true
                        implicitHeight: Math.max(pathText.implicitHeight, pathField.implicitHeight) + Tokens.padding.small * 2
                        radius: Tokens.rounding.full
                        color: Colours.tPalette.m3surfaceContainer

                        StateLayer {
                            visible: !panel.editingPath
                            radius: parent.radius
                            onClicked: panel.editingPath = true
                        }

                        RowLayout {
                            visible: !panel.editingPath
                            anchors.fill: parent
                            anchors.leftMargin: Tokens.padding.large
                            anchors.rightMargin: Tokens.padding.large
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                text: panel.favourites ? "favorite" : "folder"
                                fill: 1
                                color: Colours.palette.m3primary
                            }

                            StyledText {
                                id: pathText

                                Layout.fillWidth: true
                                text: panel.favourites ? Tr.tr("Favourites") : E4.Wallpapers.effectiveDirectory.replace(E4C.Directories.home.replace("file://", ""), "~")
                                elide: Text.ElideMiddle
                                color: Colours.palette.m3onSurface
                            }
                        }

                        StyledTextField {
                            id: pathField

                            visible: panel.editingPath
                            anchors.fill: parent
                            type: StyledTextField.Filled
                            verticalPadding: Tokens.padding.small
                            radius: Tokens.rounding.full
                            leadingIcon: "edit"
                            onVisibleChanged: {
                                if (visible) {
                                    text = E4.Wallpapers.effectiveDirectory;
                                    forceActiveFocus();
                                    selectAll();
                                }
                            }
                            onAccepted: {
                                E4.Wallpapers.setDirectory(text.trim().replace(/^~/, E4C.Directories.home.replace("file://", "")));
                                panel.editingPath = false;
                                search.forceActiveFocus();
                            }
                            Keys.onEscapePressed: {
                                panel.editingPath = false;
                                search.forceActiveFocus();
                            }
                        }
                    }
                }

                // ---- Filters. A Flow: in a narrow window or with a larger text they take a second line
                Flow {
                    id: filters

                    readonly property real rowHeight: shapeButton.implicitHeight

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    SplitButton {
                        id: shapeButton

                        type: SplitButton.Tonal
                        disabled: WallpaperLibrary.missingPillow
                        stateLayer.onClicked: expanded = !expanded
                        menu.onItemSelected: item => panel.shape = item.value
                        menuItems: [
                            MenuItem {
                                value: ""
                                icon: "aspect_ratio"
                                text: Tr.tr("Any shape")
                            },
                            MenuItem {
                                value: "screen"
                                icon: "monitor"
                                text: Tr.tr("My screen's shape")
                            },
                            MenuItem {
                                value: "landscape"
                                icon: "crop_landscape"
                                text: Tr.trCtx("Landscape", "picture shape")
                            },
                            MenuItem {
                                value: "portrait"
                                icon: "crop_portrait"
                                text: Tr.trCtx("Portrait", "picture shape")
                            },
                            MenuItem {
                                value: "ultrawide"
                                icon: "panorama_wide_angle"
                                text: Tr.tr("Ultrawide")
                            },
                            MenuItem {
                                value: "square"
                                icon: "crop_square"
                                text: Tr.tr("Square")
                            }
                        ]

                        Connections {
                            function onShapeChanged(): void {
                                shapeButton.active = shapeButton.menuItems.find(i => i.value === panel.shape) ?? null;
                            }

                            target: panel
                        }
                    }

                    // One colour at a time; a second click on it clears it. Samples, the same in every theme
                    Repeater {
                        model: [
                            {
                                name: "red",
                                sample: "#e5484d",
                                text: Tr.trCtx("Red", "wallpaper colour")
                            },
                            {
                                name: "orange",
                                sample: "#f2700f",
                                text: Tr.trCtx("Orange", "wallpaper colour")
                            },
                            {
                                name: "yellow",
                                sample: "#f0d000",
                                text: Tr.trCtx("Yellow", "wallpaper colour")
                            },
                            {
                                name: "green",
                                sample: "#3f9f51",
                                text: Tr.trCtx("Green", "wallpaper colour")
                            },
                            {
                                name: "teal",
                                sample: "#12a594",
                                text: Tr.trCtx("Teal", "wallpaper colour")
                            },
                            {
                                name: "blue",
                                sample: "#3e63dd",
                                text: Tr.trCtx("Blue", "wallpaper colour")
                            },
                            {
                                name: "purple",
                                sample: "#8e4ec6",
                                text: Tr.trCtx("Purple", "wallpaper colour")
                            },
                            {
                                name: "pink",
                                sample: "#e54fa0",
                                text: Tr.trCtx("Pink", "wallpaper colour")
                            },
                            {
                                name: "grey",
                                sample: "#8b8d98",
                                text: Tr.trCtx("Grey", "wallpaper colour")
                            }
                        ]

                        Item {
                            id: dot

                            required property var modelData
                            readonly property bool chosen: panel.colour === modelData.name

                            function choose(): void {
                                panel.colour = dot.chosen ? "" : dot.modelData.name;
                            }

                            implicitWidth: Math.round(filters.rowHeight * 0.8)
                            implicitHeight: filters.rowHeight
                            opacity: WallpaperLibrary.missingPillow ? 0.38 : 1

                            Accessible.role: Accessible.RadioButton
                            Accessible.name: modelData.text
                            Accessible.checkable: true
                            Accessible.checked: chosen
                            Accessible.onPressAction: choose()

                            StyledRect {
                                anchors.centerIn: parent
                                implicitWidth: Math.round(filters.rowHeight * (dot.chosen ? 0.8 : 0.62))
                                implicitHeight: implicitWidth
                                radius: implicitWidth / 2
                                color: dot.modelData.sample
                                border.width: dot.chosen ? 2 : 1
                                border.color: dot.chosen ? Colours.palette.m3onSurface : Colours.palette.m3outline

                                Behavior on implicitWidth {
                                    Anim {}
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    visible: dot.chosen
                                    text: "check"
                                    color: dot.modelData.name === "yellow" ? "black" : "white"
                                    fontStyle: Tokens.font.icon.small
                                }
                            }

                            StateLayer {
                                id: dotLayer

                                radius: height / 2
                                disabled: WallpaperLibrary.missingPillow
                                onClicked: dot.choose()
                            }

                            EW.StyledToolTip {
                                extraVisibleCondition: false
                                alternativeVisibleCondition: dotLayer.containsMouse
                                text: dot.modelData.text
                            }
                        }
                    }

                    IconTextButton {
                        visible: panel.shape !== "" || panel.colour !== ""
                        type: IconTextButton.Text
                        icon: "filter_alt_off"
                        text: Tr.tr("Clear filters")
                        implicitHeight: filters.rowHeight
                        onClicked: panel.clearFilters()
                    }

                    StyledText {
                        visible: text !== ""
                        width: Math.min(implicitWidth, filters.width)
                        height: Math.max(filters.rowHeight, contentHeight)
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.WordWrap
                        text: {
                            if (WallpaperLibrary.missingPillow)
                                return Tr.tr("Shapes and colours need the package python-pillow");
                            if (!panel.filtering)
                                return "";
                            return WallpaperLibrary.indexing && (panel.shape || panel.colour) ? Tr.tr("Reading your wallpapers…") : Tr.trN("%n wallpaper", "%n wallpapers", found.count);
                        }
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                    }
                }

                StyledRect {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Tokens.rounding.large
                    color: Colours.tPalette.m3surfaceContainerLow
                    clip: true

                    GridView {
                        id: grid

                        property int current: 0

                        function move(delta: int): void {
                            current = Math.max(0, Math.min(count - 1, current + delta));
                            positionViewAtIndex(current, GridView.Contain);
                        }

                        // (a ListModel and a folder's model are asked in different ways)
                        function pathAt(i: int): string {
                            if (i < 0 || i >= count)
                                return "";
                            return panel.filtering ? found.get(i).filePath : E4.Wallpapers.folderModel.get(i, "filePath");
                        }

                        function activate(): void {
                            panel.choose(pathAt(current));
                        }

                        function toggleFavourite(): void {
                            if (panel.filtering || !E4.Wallpapers.folderModel.get(current, "fileIsDir"))
                                WallpaperLibrary.toggleFavourite(pathAt(current));
                        }

                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small
                        cellWidth: width / panel.columns
                        cellHeight: cellWidth * 0.72
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: panel.filtering ? found : E4.Wallpapers.folderModel
                        // (find() sets it for the files found, which change while the user is at them)
                        onCountChanged: {
                            if (!panel.filtering)
                                current = 0;
                        }
                        onModelChanged: current = 0

                        delegate: Item {
                            id: tile

                            required property int index
                            required property string filePath
                            required property string fileName
                            required property bool fileIsDir
                            readonly property bool isVideo: /\.(mp4|webm|mkv|avi|mov)$/i.test(fileName)
                            readonly property bool isCurrent: filePath === E4C.Config.options.background.wallpaperPath
                            readonly property bool isSelected: index === grid.current

                            width: grid.cellWidth
                            height: grid.cellHeight

                            StyledRect {
                                id: card

                                anchors.fill: parent
                                anchors.margins: Tokens.padding.small
                                radius: Tokens.rounding.medium
                                color: tile.isSelected ? Colours.palette.m3primaryContainer : tile.isCurrent ? Colours.palette.m3secondaryContainer : "transparent"

                                Behavior on color {
                                    CAnim {}
                                }

                                StateLayer {
                                    radius: card.radius
                                    onEntered: grid.current = tile.index
                                    onClicked: panel.choose(tile.filePath)
                                }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.padding.small
                                    spacing: Tokens.spacing.extraSmall

                                    ClipRect {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: Tokens.rounding.small
                                        color: Colours.tPalette.m3surfaceContainerHigh

                                        Loader {
                                            anchors.fill: parent
                                            active: !tile.fileIsDir && !tile.isVideo
                                            asynchronous: true

                                            sourceComponent: Visual {
                                                source: tile.filePath
                                                fillMode: VisualSource.PreserveAspectCrop
                                            }
                                        }

                                        MaterialIcon {
                                            visible: tile.fileIsDir || tile.isVideo
                                            anchors.centerIn: parent
                                            text: tile.fileIsDir ? "folder" : "movie"
                                            fill: 1
                                            color: tile.fileIsDir ? Colours.palette.m3primary : Colours.palette.m3tertiary
                                            fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.6).build()
                                        }

                                        FavouriteButton {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.margins: Tokens.padding.small
                                            visible: !tile.fileIsDir && (tile.isSelected || favourite)
                                            path: tile.filePath
                                        }

                                        // Applied now
                                        StyledRect {
                                            visible: tile.isCurrent
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: Tokens.padding.small
                                            implicitWidth: implicitHeight
                                            implicitHeight: checkIcon.implicitHeight + Tokens.padding.small
                                            radius: Tokens.rounding.full
                                            color: Colours.palette.m3primary

                                            MaterialIcon {
                                                id: checkIcon

                                                anchors.centerIn: parent
                                                text: "check"
                                                color: Colours.palette.m3onPrimary
                                            }
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: tile.fileName
                                        elide: Text.ElideMiddle
                                        font: Tokens.font.body.small
                                        color: tile.isSelected ? Colours.palette.m3onPrimaryContainer : tile.isCurrent ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                    }
                                }
                            }
                        }

                        StyledScrollBar.vertical: StyledScrollBar {
                            flickable: grid
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        visible: grid.count === 0
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: panel.favourites && !WallpaperLibrary.shownFavourites.length ? "favorite" : panel.filtering ? "filter_alt_off" : search.text ? "search_off" : "hide_image"
                            color: Colours.palette.m3outline
                            fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
                        }

                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: {
                                if (panel.favourites && !WallpaperLibrary.shownFavourites.length)
                                    return Tr.tr("No favourites yet: press the heart on a wallpaper");
                                if (panel.filtering)
                                    return WallpaperLibrary.indexing && (panel.shape || panel.colour) ? Tr.tr("Reading your wallpapers…") : Tr.tr("No wallpapers match these filters");
                                return search.text ? Tr.tr("No wallpapers match “%1”").arg(search.text) : Tr.tr("No images or videos in this folder");
                            }
                            color: Colours.palette.m3outline
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledTextField {
                        id: search

                        Layout.fillWidth: true
                        type: StyledTextField.Filled
                        radius: Tokens.rounding.full
                        verticalPadding: Tokens.padding.medium
                        leadingIcon: "search"
                        placeholderText: Tr.tr("Search this folder")
                        onTextChanged: {
                            E4.Wallpapers.searchQuery = text;
                            findSoon.restart();
                        }
                        Keys.onPressed: event => {
                            // Arrows, Enter, Esc and shortcuts go to the panel; typing stays here
                            const nav = [Qt.Key_Up, Qt.Key_Down, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Escape].includes(event.key);
                            const ctrlV = (event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V;
                            if (ctrlV)
                                panel.pasteLocation(event);
                            else
                                event.accepted = (nav || (event.modifiers & (Qt.AltModifier | Qt.ControlModifier))) && panel.handleKey(event);
                        }
                    }

                    IconTextButton {
                        type: IconTextButton.Tonal
                        icon: "shuffle"
                        text: Tr.tr("Random")
                        padding: Tokens.padding.medium
                        onClicked: panel.random()
                    }

                    IconTextButton {
                        type: IconTextButton.Tonal
                        isToggle: true
                        checked: panel.darkMode
                        icon: panel.darkMode ? "dark_mode" : "light_mode"
                        text: panel.darkMode ? Tr.tr("Dark") : Tr.tr("Light")
                        padding: Tokens.padding.medium
                        onClicked: panel.darkMode = !panel.darkMode
                    }

                    IconButton {
                        type: IconButton.Tonal
                        icon: "open_in_new"
                        onClicked: {
                            E4.Wallpapers.openFallbackPicker(panel.darkMode);
                            E4G.GlobalStates.wallpaperSelectorOpen = false;
                        }
                    }

                    IconButton {
                        icon: "close"
                        onClicked: E4G.GlobalStates.wallpaperSelectorOpen = false
                    }
                }
            }
        }

        // Applying a wallpaper closes the selector (end-4 behaviour)
        Connections {
            target: E4.Wallpapers

            function onChanged(): void {
                E4G.GlobalStates.wallpaperSelectorOpen = false;
            }
        }
    }

    IpcHandler {
        target: "wallpaperSelector"

        function toggle(): void {
            root.toggle();
        }

        function random(): void {
            E4.Wallpapers.randomFromCurrentFolder();
        }
    }

    GlobalShortcut {
        name: "wallpaperSelectorToggle"
        description: "Toggle wallpaper selector"
        onPressed: root.toggle()
    }

    GlobalShortcut {
        name: "wallpaperSelectorRandom"
        description: "Select random wallpaper in current folder"
        onPressed: E4.Wallpapers.randomFromCurrentFolder()
    }
}
