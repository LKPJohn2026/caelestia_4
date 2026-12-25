import QtQuick
import Qt5Compat.GraphicalEffects
import qs
import qs.modules.common.functions
import qs.services

/**
 * caelestia4: holds a desktop clock and lets the wallpaper's subject stand in front of it: the clock is see-through where
 * SubjectMask.qml has the subject (background.depth). As large as the clock itself. What is put in here is drawn as ever,
 * with its shadow or soft edge, and then cut out, so there is no edge along the cut.
 * Only while the subject takes a fitting part of the clock. When it would hide too much of it, or more than a third of one
 * digit of the time (`times`), the clock stays whole in front: a time without its first digit looks like another one.
 * Whole too on the lock screen, and while the wallpaper changes or is a video.
 */
Item {
    id: root

    property Item picture: null // the wallpaper's item: subjectMask, sliding (Background.qml). Without a mask nothing happens
    property bool held: false // in the user's hand: judged again when it is let go
    // What the time is read from: texts with its hours and minutes, each digit of which has to stay, or an item that has to
    // stay as a whole (the middle of a dial, where both hands begin)
    property var times: []
    default property alias content: inner.data

    // The subject is in front of the clock now
    readonly property bool behind: verdict === "behind" && (mask?.strength ?? 0) > 0 && !GlobalStates.screenLocked
    // What it covers, for the colour of the text: chosen for the part that is seen (WallpaperTone.patch)
    readonly property var cover: behind ? SubjectCut.coverOf(mask.entry) : null

    readonly property real least: 0.02 // of the clock: less isn't worth it
    // The date often stands below the time and goes first, so more than half of the clock can be gone with the time still
    // there: that is what digitMost is for
    readonly property real most: 0.6
    readonly property real mostKept: 0.65 // so that a clock that grows and shrinks with its digits doesn't change every minute
    readonly property real digitMost: 0.34 // of any one digit
    readonly property real digitMostKept: 0.4

    readonly property Item mask: picture?.subjectMask ?? null
    readonly property bool waits: held || (picture?.sliding ?? false)
    property string verdict: "" // "", "behind", "front", "apart" (SubjectCut.verdicts)
    property string judged // the mask that was for
    property rect area // of the wallpaper under `stage`

    // The room around the clock that its shadow or soft edge may need, and all of it on whole pixels of the screen, or the
    // clock would be a little blurred as a texture
    readonly property real pixels: WidgetScale.renderScale(root) || WidgetScale.windowRatio(root)
    readonly property real room: Math.ceil(32 * pixels) / pixels

    // Where the clock is on the wallpaper is nothing a binding can follow (mapToItem), so: all that can change it, up to
    // the window (as WidgetScale does). Nothing is looked at without a subject
    readonly property var place: {
        if (!mask?.entry)
            return null;
        const all = [stage.width, stage.height];
        for (const end of [root, mask])
            for (let p = end; p; p = p.parent)
                all.push(p.x, p.y, p.width, p.height, p.scale, p.widgetScale ?? 1);
        for (const time of times) {
            for (let p = time; p && p !== root; p = p.parent)
                all.push(p.x, p.y, p.width, p.height, p.scale);
            all.push(time?.text, time?.contentWidth);
        }
        return all;
    }

    onPlaceChanged: {
        follow(); // at once, to stay in step while it moves
        again.restart(); // and when all that changes together has (a widget's Scale, say)
    }
    onWaitsChanged: judge()
    onVerdictChanged: SubjectCut.report(mask?.screenName ?? "", root, verdict)
    Component.onDestruction: SubjectCut.report(mask?.screenName ?? "", root, "")

    // (not Qt.callLater, which would still come after the clock has gone)
    Timer {
        id: again

        interval: 0
        onTriggered: root.follow()
    }

    function follow(): void {
        if (place) {
            const from = stage.mapToItem(mask, 0, 0), to = stage.mapToItem(mask, stage.width, stage.height);
            area = Qt.rect(from.x, from.y, to.x - from.x, to.y - from.y);
        }
        judge();
    }

    // The most the subject takes of one digit of the time
    function hidesOfTime(): real {
        let most = 0;
        for (const time of times) {
            if (!time)
                continue;
            // the digits themselves: a text can be wider than what is written in it
            const written = Math.min(time.width, time.contentWidth ?? time.width), free = time.width - written;
            const left = time.horizontalAlignment === Text.AlignHCenter ? free / 2 : time.horizontalAlignment === Text.AlignRight ? free : 0;
            const from = time.mapToItem(mask, left, 0), to = time.mapToItem(mask, left + written, time.height);
            most = Math.max(most, SubjectCut.hidesOne(mask.entry, mask.width, mask.height, from.x, from.y, to.x - from.x, to.y - from.y, Math.max(1, time.text?.length ?? 1)));
        }
        return most;
    }

    function judge(): void {
        const file = mask?.file ?? "";
        if (file !== judged || !file) {
            verdict = "";
            judged = file;
        }
        if (!file || waits || !(width > 0) || !(height > 0))
            return;
        const from = root.mapToItem(mask, 0, 0), to = root.mapToItem(mask, width, height);
        const share = SubjectCut.hides(mask.entry, mask.width, mask.height, from.x, from.y, to.x - from.x, to.y - from.y);
        const was = verdict === "behind";
        if (share < least)
            verdict = "apart";
        else
            verdict = share <= (was ? mostKept : most) && hidesOfTime() <= (was ? digitMostKept : digitMost) ? "behind" : "front";
    }

    Item {
        id: stage

        x: -root.room
        y: -root.room
        width: Math.ceil((root.width + root.room * 2) * root.pixels) / root.pixels
        height: Math.ceil((root.height + root.room * 2) * root.pixels) / root.pixels

        layer.enabled: root.behind
        layer.textureSize: Qt.size(width * root.pixels, height * root.pixels)
        layer.effect: OpacityMask {
            invert: true
            maskSource: ShaderEffectSource {
                width: stage.width
                height: stage.height
                visible: false
                smooth: true
                sourceItem: root.mask
                sourceRect: root.area
            }
        }

        Item {
            id: inner

            x: root.room
            y: root.room
            width: root.width
            height: root.height
        }
    }
}
