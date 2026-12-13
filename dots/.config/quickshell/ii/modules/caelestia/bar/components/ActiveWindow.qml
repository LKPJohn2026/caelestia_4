pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils

Item {
    id: root

    required property var bar
    required property Brightness.Monitor monitor
    property color colour: Colours.palette.m3primary

    readonly property string windowTitle: {
        const title = Hypr.activeToplevel?.title;
        if (!title)
            return Tr.trCtx("Desktop", "shown when no window is focused");
        if (Config.bar.activeWindow.compact) {
            // " - " (standard hyphen), " — " (em dash), " – " (en dash)
            const parts = title.split(/\s+[\-\u2013\u2014]\s+/);
            if (parts.length > 1)
                return parts[parts.length - 1].trim();
        }
        return title;
    }

    // caelestia4 (upstream 1e44367c): a title that changes by only a character or two (a counter, a clock, a
    // progress percentage) swaps without the fade, so it doesn't flicker on every update
    // caelestia4: it's only false for the one swap, so turning bar.activeWindow.showTitle on or off fades
    property bool animateTitleChange: true
    readonly property int maxHeight: {
        const otherModules = bar.children.filter(c => c.entryId && c.item !== this && c.entryId !== "spacer");
        const otherHeight = otherModules.reduce((acc, curr) => acc + (curr.item.nonAnimHeight ?? curr.height), 0);
        // Length - 2 cause repeater counts as a child
        return bar.height - otherHeight - bar.spacing * (bar.children.length - 1) - bar.vPadding * 2;
    }
    property Title current: text1

    // True when first and second differ by more than threshold edits; banded, stops as soon as it's over
    function levenshteinGreaterThan(first: string, second: string, threshold: int): bool {
        if (Math.abs(first.length - second.length) > threshold)
            return true;
        if (first === second)
            return false;

        const rows = first.length;
        const columns = second.length;
        const beyond = threshold + 1;

        let previous = new Array(columns + 1).fill(beyond);
        let current = new Array(columns + 1).fill(beyond);

        for (let j = 0; j <= Math.min(columns, threshold); j++)
            previous[j] = j;

        for (let i = 1; i <= rows; i++) {
            const start = Math.max(1, i - threshold);
            const end = Math.min(columns, i + threshold);

            current[0] = Math.min(i, beyond);
            if (start > 1)
                current[start - 1] = beyond;

            let minDistance = current[0];

            for (let j = start; j <= end; j++) {
                const substitutionCost = first[i - 1] === second[j - 1] ? 0 : 1;
                current[j] = Math.min(current[j - 1] + 1, previous[j] + 1, previous[j - 1] + substitutionCost);
                minDistance = Math.min(minDistance, current[j]);
            }

            if (minDistance > threshold)
                return true;

            if (end < columns)
                current[end + 1] = beyond;

            const swap = previous;
            previous = current;
            current = swap;
        }

        return previous[columns] > threshold;
    }

    clip: true
    implicitWidth: Math.max(icon.implicitWidth, current.implicitHeight)
    // caelestia4 (upstream #2097): bar.activeWindow.showTitle off leaves only the app icon
    implicitHeight: icon.implicitHeight + (Config.bar.activeWindow.showTitle ? current.implicitWidth + current.anchors.topMargin : 0)

    Loader {
        asynchronous: true
        anchors.fill: parent
        active: !Config.bar.activeWindow.showOnHover

        sourceComponent: MouseArea {
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onPositionChanged: {
                const popouts = root.bar.popouts;
                if (popouts.hasCurrent && popouts.currentName !== "activewindow")
                    popouts.hasCurrent = false;
            }
            onClicked: {
                const popouts = root.bar.popouts;
                if (popouts.hasCurrent) {
                    popouts.hasCurrent = false;
                } else {
                    popouts.currentName = "activewindow";
                    popouts.currentCenter = root.mapToItem(root.bar, 0, root.implicitHeight / 2).y;
                    popouts.hasCurrent = true;
                }
            }
        }
    }

    MaterialIcon {
        id: icon

        anchors.horizontalCenter: parent.horizontalCenter

        animate: true
        text: Icons.getAppCategoryIcon(Hypr.activeToplevel?.lastIpcObject.class, "desktop_windows")
        color: root.colour
    }

    Title {
        id: text1
    }

    Title {
        id: text2
    }

    TextMetrics {
        id: metrics

        text: root.windowTitle
        font: root.Tokens.font.body.builders.small.letterSpacing(1.4).build()
        elide: Qt.ElideRight
        elideWidth: root.maxHeight - icon.height

        onTextChanged: {
            // caelestia4: with the title hidden there's nothing to fade, so the distance isn't worked out. root.Config:
            // a bare Config here attaches to the TextMetrics, which has no screen ("Config.bar accessed without a screen")
            root.animateTitleChange = !root.Config.bar.activeWindow.showTitle || root.levenshteinGreaterThan(root.current.text, elidedText, 2);
            const next = root.current === text1 ? text2 : text1;
            next.text = elidedText;
            root.current = next;
            if (!root.animateTitleChange)
                Qt.callLater(() => root.animateTitleChange = true); // caelestia4: suppress the fade for this swap only
        }
        onElideWidthChanged: root.current.text = elidedText
    }

    Behavior on implicitHeight {
        Anim {}
    }

    component Title: StyledText {
        id: text

        anchors.horizontalCenter: icon.horizontalCenter
        anchors.top: icon.bottom
        anchors.topMargin: Tokens.spacing.small

        font: metrics.font
        color: root.colour
        opacity: root.Config.bar.activeWindow.showTitle && root.current === this ? 1 : 0
        horizontalAlignment: Text.AlignLeft

        transform: [
            Translate {
                x: root.Config.bar.activeWindow.inverted ? -text.implicitWidth + text.implicitHeight : 0
            },
            Rotation {
                angle: root.Config.bar.activeWindow.inverted ? 270 : 90
                origin.x: text.implicitHeight / 2
                origin.y: text.implicitHeight / 2
            }
        ]

        width: implicitHeight
        height: implicitWidth

        Behavior on opacity {
            enabled: root.animateTitleChange

            Anim {
                type: Anim.DefaultEffects
            }
        }
    }
}
