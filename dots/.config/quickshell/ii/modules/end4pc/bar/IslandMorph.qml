// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DynamicIsland.qml and modules/common/widgets/StyledPopup.qml; caelestia4 changes: new, the island's pill and its expanded panel as one shape (the fork's island never expands): the pill's rectangle, radius and colour grow into the card and shrink back, moved by a spring
pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.end4pc

// caelestia4: the shape the pill becomes. It fills IslandPanel's window, which lies over the bar, and draws in that
// window's coordinates (`place`, worked out once by IslandPanel.placement).
//
// - One number, `progress`, is the whole motion: 0 is the pill (its rectangle read from the bar as it is at that moment,
//   IslandPanel gives the island), 1 is the card. Shape, radius, cover and avatar all follow it, and so does the content:
//   it is the card drawn at the shape's width (scaled from its top left), so nothing of it is cut at the shape's side
//   while the shape is smaller than the card. Three fades run beside it: the pill's view, the card's top (player and
//   header) and the card's rest (`lateOpacity`: the lines below the header).
// - Stages: "waiting" (made, not yet on screen), "opening", "open", "closing", "landing". Turning round half way starts
//   from wherever things are, and the shape keeps the speed it has (SpringValue.qml): it runs on for a moment and turns,
//   as a thing thrown up does.
// - Nexus > Look & feel > Animation duration scales all of it (End4PcAppearance.ms). At 0 the shape is there, or gone, at
//   once: the stages and the hand-over are gone through all the same.
// - Hand-over. The shape starts as the pill's exact picture over the pill and moves at once: waiting for the window's
//   first frame to be on screen first cost two or three frames before anything happened. It always covers the pill as
//   it grows, so the bar's own pill under it shows nowhere, and only once that first frame has been swapped does the bar
//   leave its pill out (End4PcState.setIslandDrawn). Back: the bar draws its pill again under the shape, and the window
//   goes once the bar has swapped that frame. So there is always one pill, never none and never two side by side.
// - Bar edge: the card's edge nearest the screen's (top bar: the top one) lies on the bar surface's outer edge
//   (IslandPanel.placement), with square corners there when that surface touches the screen; the shape goes there from
//   the pill's edge as it grows. The bar's items under the card fade out meanwhile (End4PcState.islandCovers).
// - With no pill (a vertical bar) it grows from a small shape at the top centre, which fades in as it does.
Item {
    id: root

    property string screenName: ""
    property bool live: true
    property bool open: true
    property Item island: null
    // { seed, cardX, cardWidth, edgeY, maxHeight, atBottom }, see IslandPanel.placement
    property var place: null

    signal sidebarRequested()

    readonly property alias content: content
    // What the window takes input on
    readonly property Item shownArea: shape

    property string stage: "waiting"
    property real progress: 0
    property real contentOpacity: 0
    property real lateOpacity: 0
    property real pillOpacity: 1

    function mix(a: real, b: real): real {
        return a + (b - a) * root.progress;
    }
    function mixRect(a: rect, b: rect): rect {
        return Qt.rect(root.mix(a.x, b.x), root.mix(a.y, b.y), root.mix(a.width, b.width), root.mix(a.height, b.height));
    }

    // ---- the pill's end. The arguments are only there for the binding: the bar's own layout is not something a binding
    // here can follow, so the pill is asked again on every step of the motion and whenever its width moves
    readonly property rect pillRect: root.pillAt(root.place, root.progress, root.stage, root.island?.pillWidth ?? 0)
    function pillAt(place: var, progress: real, stage: string, width: real): rect {
        const seed = place?.seed ?? Qt.rect(0, 0, 0, 0);
        const r = root.island?.pillOnScreen() ?? Qt.rect(0, 0, 0, 0);
        return r.width > 0 && place ? Qt.rect(r.x - place.winX, r.y - place.winY, r.width, r.height) : seed;
    }

    // ---- the card's end. Its height follows the content only at rest: while the shape moves it is held, so one
    // animation is in charge, and what changed meanwhile is caught up with afterwards
    readonly property real cardHeight: Math.min(content.implicitHeight, root.place?.maxHeight ?? content.implicitHeight)
    property real shownHeight: 0
    // Where the content is at rest, in the window's coordinates
    readonly property real contentX: root.place?.cardX ?? 0
    readonly property real contentY: root.place?.atBottom ? root.place.edgeY - root.shownHeight : root.place?.edgeY ?? 0
    // ... and while the shape moves: the card at the shape's width, from the shape's top left. At rest it is the card
    // Exactly 1 at rest (a scale a hair off it would draw every text of the open card blurred), and never past 1 (in the
    // spring's overshoot the card would stick out of the shape's side)
    readonly property real contentScale: root.stage === "open" || content.width <= 0 ? 1 : Math.min(1, shape.width / content.width)
    function inContent(r: rect): rect {
        return Qt.rect(shape.x + r.x * root.contentScale, shape.y + r.y * root.contentScale,
            r.width * root.contentScale, r.height * root.contentScale);
    }
    NumberAnimation {
        id: heightAnim
        target: root
        property: "shownHeight"
        duration: End4PcAppearance.ms(350)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
    }
    function followHeight(): void {
        heightAnim.stop();
        if (root.stage === "waiting") {
            root.shownHeight = root.cardHeight;
        } else if (root.stage === "open" && root.shownHeight !== root.cardHeight) {
            heightAnim.to = root.cardHeight;
            heightAnim.start();
        }
    }
    onCardHeightChanged: root.followHeight()

    // ---- the motion
    onOpenChanged: root.open ? root.begin() : root.finish()
    onStageChanged: root.followHeight()
    Component.onCompleted: {
        root.followHeight();
        content.sessionShown = root.sessionAsked;
        if (root.ready)
            Qt.callLater(root.start);
    }

    function begin(): void {
        if (root.stage === "waiting" || root.stage === "opening" || root.stage === "open")
            return;
        closeAnim.stop();
        content.sessionShown = root.sessionAsked;
        root.grow();
    }
    function grow(): void {
        // Turned round after the first frame: the window is on screen already, the bar's pill can go at once
        if (root.shown)
            End4PcState.setIslandDrawn(root.screenName, true);
        root.stage = "opening";
        root.coverBar(true);
        // Passes the card's size once, by 1.5 %, and is there after about 350 ms
        root.move(openAnim, 1, 0.26, 0.8);
    }
    SpringValue {
        id: motion
        objectName: "e4pcMotion"
        min: 0 // never smaller than the pill
        max: 1.03 // the window's room for it (IslandPanel.room)
        onValueChanged: root.progress = motion.value
        onSettled: root.arrived()
    }
    // The spring and the fades beside it start together. With animations off either is over before the other has begun,
    // so what comes after waits for both to have been started
    property bool starting: false
    function move(fades: ParallelAnimation, to: real, response: real, zeta: real): void {
        root.starting = true;
        motion.value = root.progress;
        motion.go(to, response * End4PcAppearance.motionScale, zeta);
        fades.restart();
        root.starting = false;
        root.arrived();
    }
    // The end of a motion: the shape is there and the fades are through, whichever was last
    function arrived(): void {
        if (root.starting || motion.moving || openAnim.running || closeAnim.running)
            return;
        if (root.stage === "opening") {
            root.stage = "open";
        } else if (root.stage === "closing") {
            root.stage = "landing";
            End4PcState.setIslandDrawn(root.screenName, false);
            if (!root.island) // no pill to wait for
                End4PcState.islandClosed(root.screenName);
        }
    }
    // What of the bar the card will cover, for its items there to fade (BarContent.qml); none once it shrinks
    function coverBar(on: bool): void {
        const island = root.island;
        if (!on || !island || !root.place) {
            End4PcState.setIslandCover(root.screenName, null);
            return;
        }
        const x0 = island.windowX(root.place.winX + root.place.cardX);
        End4PcState.setIslandCover(root.screenName, { x0: x0, x1: x0 + content.width });
    }
    Component.onDestruction: End4PcState.setIslandCover(root.screenName, null)
    function finish(): void {
        if (root.stage === "waiting" || root.stage === "closing" || root.stage === "landing")
            return;
        const atRest = root.stage === "open";
        openAnim.stop();
        // Off and on again takes the pointer from whatever holds it (the seek slider under a drag): the area over the
        // card only stops new presses. Not left off: a disabled button is drawn dimmed, seen while the card fades
        content.enabled = false;
        content.enabled = true;
        root.stage = "closing"; // makes the pill's view again, so what it leads with is known
        if (atRest)
            root.takeLead();
        root.coverBar(false);
        // Without passing the pill's size, there after about 280 ms and nearly there after half of that
        root.move(closeAnim, 0, 0.2, 1);
    }

    // Opening: the pill's view goes within the first frames (seen through the growing shape it was a ghost of the
    // pill), the card's top comes in with the shape and its rest just after, so the shape is never an empty slab
    ParallelAnimation {
        id: openAnim
        onFinished: root.arrived()
        NumberAnimation {
            target: root
            property: "pillOpacity"
            to: 0
            duration: End4PcAppearance.ms(40)
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: root
            property: "contentOpacity"
            to: 1
            duration: End4PcAppearance.ms(150)
            easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            PauseAnimation {
                duration: End4PcAppearance.ms(50)
            }
            NumberAnimation {
                target: root
                property: "lateOpacity"
                to: 1
                duration: End4PcAppearance.ms(150)
                easing.type: Easing.OutCubic
            }
        }
    }
    // Closing: the card shrinks with the shape, whole, so the shape is not an empty block below its header; the rest of
    // it goes a little before its top, which leaves as the pill's view comes back: the two overlap and there is never a
    // blank shape in between. The shape is small early (the spring leaves at once), so the fades are early too
    ParallelAnimation {
        id: closeAnim
        onFinished: root.arrived()
        SequentialAnimation {
            PauseAnimation {
                duration: End4PcAppearance.ms(20)
            }
            NumberAnimation {
                target: root
                property: "lateOpacity"
                to: 0
                duration: End4PcAppearance.ms(70)
            }
        }
        SequentialAnimation {
            PauseAnimation {
                duration: End4PcAppearance.ms(40)
            }
            NumberAnimation {
                target: root
                property: "contentOpacity"
                to: 0
                duration: End4PcAppearance.ms(80)
            }
        }
        SequentialAnimation {
            PauseAnimation {
                duration: End4PcAppearance.ms(50)
            }
            NumberAnimation {
                target: root
                property: "pillOpacity"
                to: 1
                duration: End4PcAppearance.ms(90)
            }
        }
    }

    // ---- the hand-over. The shape moves as soon as it can be drawn as the pill (`ready`); the bar's pill goes once the
    // window's first frame with it is on screen (`shown`). A swap reported may be of a frame begun before the shape was
    // there, so the second one counts; asking for an update makes sure there is a second. The timers are for a window
    // that swaps nothing (none is on screen). Only the first frame waits for the picture: a track change later on loads
    // another one, and the shape stays
    readonly property bool ready: root.place !== null && (root.waited || root.stage !== "waiting"
        || ((root.lead !== "cover" || cover.settled) && (root.lead !== "avatar" || avatar.settled)))
    property bool waited: false
    property bool shown: false
    property int swaps: 0
    // Later in this turn of the event loop, still before any frame: whoever made this sees it as the pill first
    onReadyChanged: {
        root.swaps = 0;
        if (root.ready && root.stage === "waiting")
            Qt.callLater(root.start);
    }
    function start(): void {
        if (root.stage === "waiting" && root.open)
            root.grow();
    }
    function show(): void {
        root.shown = true;
        if (root.open)
            End4PcState.setIslandDrawn(root.screenName, true);
    }
    Timer {
        interval: 120
        running: root.live && root.stage === "waiting" && !root.ready
        onTriggered: root.waited = true
    }
    Timer {
        interval: 150
        running: root.live && root.ready && !root.shown
        onTriggered: root.show()
    }
    Connections {
        target: root.Window.window
        enabled: root.live && root.ready && !root.shown
        ignoreUnknownSignals: true
        function onFrameSwapped() {
            root.swaps += 1;
            if (root.swaps >= 2)
                root.show();
            else
                root.Window.window.update();
        }
    }
    property int barSwaps: 0
    Timer {
        interval: 150
        running: root.live && root.stage === "landing"
        onRunningChanged: root.barSwaps = 0
        onTriggered: End4PcState.islandClosed(root.screenName)
    }
    Connections {
        target: root.island?.Window.window ?? null
        enabled: root.live && root.stage === "landing"
        ignoreUnknownSignals: true
        function onFrameSwapped() {
            root.barSwaps += 1;
            if (root.barSwaps >= 2)
                End4PcState.islandClosed(root.screenName);
            else
                root.island.Window.window.update();
        }
    }

    // ---- the picture that travels: what the pill shows on its left ("cover", "avatar" or, for the other views, "").
    // Settled when a motion starts from rest, so an alert half way does not send the picture elsewhere
    property string lead: ""
    property rect leadRect: Qt.rect(0, 0, 0, 0)
    property real leadRadius: 0
    function takeLead(): void {
        const view = pillView.item;
        root.lead = view?.leadKind ?? "";
        root.leadRect = view?.leadRect ?? Qt.rect(0, 0, 0, 0);
        root.leadRadius = view?.leadRadius ?? 0;
    }
    // Where it is on the way: it moves within the card as the card is drawn at that moment, from the place in it that
    // falls on the pill's picture at 0 to its slot at 1. Straight across the window instead it lagged behind the card
    // it was flying into, far behind over a bottom bar (the pill under the card's bottom, the slot at its top)
    function travel(slot: rect): rect {
        const k = Math.max(0.01, root.pillRect.width / Math.max(1, content.width));
        const from = Qt.rect(root.leadRect.x / k, root.leadRect.y / k, root.leadRect.width / k, root.leadRect.height / k);
        return root.inContent(root.mixRect(from, slot));
    }
    // On the way back the pill may have turned to an alert meanwhile: no place to land, so it goes with the content.
    // And the player may quit at any moment: the card has no cover then, and none may be left lying on it
    readonly property bool leadLost: ((root.stage === "closing" || root.stage === "landing")
        && (pillView.item?.leadKind ?? "") !== root.lead)
        || (root.lead === "cover" && content.coverSlot.width <= 0)

    // ---- the session strip: while the panel is open, Ctrl+Alt+Delete's strip is the panel's own
    readonly property bool sessionAsked: End4PcState.islandSessionOn(root.screenName)
    onSessionAskedChanged: {
        if (root.open)
            content.sessionShown = root.sessionAsked;
    }

    StyledRectangularShadow {
        target: shape
        visible: shape.visible && opacity > 0
        opacity: Math.max(0, Math.min(1, root.progress)) * shape.opacity
    }

    Rectangle {
        id: shape
        visible: root.ready && root.place !== null
        x: root.mix(root.pillRect.x, root.place?.cardX ?? 0)
        width: root.mix(root.pillRect.width, content.width)
        height: root.mix(root.pillRect.height, root.shownHeight)
        y: root.place?.atBottom ? root.mix(root.pillRect.y + root.pillRect.height, root.place.edgeY) - height
            : root.mix(root.pillRect.y, root.place?.edgeY ?? 0)
        radius: Math.min(height / 2, root.mix(root.pillRect.height / 2, Appearance.rounding.large))
        // The corners on the bar's side: square where the bar's surface is, else as the others (IslandPanel.placement)
        readonly property real edgeRadius: Math.min(height / 2, root.mix(root.pillRect.height / 2,
            root.place?.edgeRadius ?? Appearance.rounding.large))
        readonly property bool atBottom: root.place?.atBottom ?? false
        topLeftRadius: shape.atBottom ? shape.radius : shape.edgeRadius
        topRightRadius: shape.atBottom ? shape.radius : shape.edgeRadius
        bottomLeftRadius: shape.atBottom ? shape.edgeRadius : shape.radius
        bottomRightRadius: shape.atBottom ? shape.edgeRadius : shape.radius
        clip: true

        // The pill's colour. A theme with see-through surfaces, or a pill that leaves its fill to the bar group behind
        // it: the card must not show the bar's items (or the bar's own pill, until the hand-over) through itself, so it
        // starts as clear as the pill and is solid within the first frame or two.
        // No outline: over the bar it drew a seam across it, and below it the shadow sets the card off
        readonly property color fill: root.island?.surfaceColor ?? End4PcAppearance.islandSurface
        readonly property real pillAlpha: root.island?.pillFill.a ?? 1
        color: ColorUtils.applyAlpha(shape.fill, shape.fill.a > 0.99 ? 1
            : shape.pillAlpha + (1 - shape.pillAlpha) * Math.max(0, Math.min(1, root.progress * 8)))
        border.width: 0
        opacity: root.island ? 1 : Math.max(0, Math.min(1, root.progress * 5))

        // Everything inside is placed in the window's coordinates and does not move with the shape: the shape uncovers it
        Item {
            x: -shape.x
            y: -shape.y
            width: root.width
            height: root.height

            // The pill's own click, where the pill was: closes. Under the content, whose buttons come first
            MouseArea {
                x: root.pillRect.x
                y: root.pillRect.y
                width: root.pillRect.width
                height: root.pillRect.height
                cursorShape: Qt.PointingHandCursor
                onClicked: End4PcState.setIslandExpanded(root.screenName, false)
            }

            // The shape's own `clip` cuts a plain rectangle, and its corners are round: the notification cards showed past
            // them while the shape moved. A rectangle this much further in lies inside the round one (1 - 1/sqrt(2) of the
            // radius), and it is less than the content's own margin, so the finished card loses nothing
            Item {
                id: contentClip
                readonly property real inset: shape.radius * 0.3
                clip: true
                x: shape.x + inset
                y: shape.y + inset
                width: Math.max(0, shape.width - inset * 2)
                height: Math.max(0, shape.height - inset * 2)

                IslandPanelContent {
                    id: content
                    // At rest exactly contentX / contentY at scale 1 (shape and card are one rectangle then)
                    x: shape.x - contentClip.x
                    y: shape.y - contentClip.y
                    transformOrigin: Item.TopLeft
                    scale: root.contentScale
                    width: root.place?.cardWidth ?? implicitWidth
                    height: Math.min(implicitHeight, maxHeight)
                    maxHeight: root.place?.maxHeight ?? Infinity
                    opacity: root.contentOpacity
                    lateOpacity: root.lateOpacity
                    live: root.live
                    surfaceColor: ColorUtils.applyAlpha(shape.fill, 1)
                    coverElsewhere: true
                    avatarElsewhere: true
                    alertView: root.island?.briefAlert ?? null
                    hostTimerKind: root.island?.engagedTimerKind ?? ""
                    // A timer stopped here must not be left in the pill
                    onEngagedTimerKindChanged: {
                        if (root.island && root.stage !== "waiting")
                            root.island.engagedTimerKind = content.engagedTimerKind;
                    }
                    onSessionShownChanged: {
                        if (root.open && content.sessionShown !== root.sessionAsked)
                            End4PcState.setIslandSession(root.screenName, content.sessionShown);
                    }
                    onCloseRequested: End4PcState.setIslandExpanded(root.screenName, false)
                    onSidebarRequested: root.sidebarRequested()
                }

                // The shape's height runs ahead of the content's (drawn at the shape's width), so its lower edge cuts the
                // last line while it moves. That line fades into the edge instead, in full before the edge is past the
                // content's own bottom margin; at rest nothing is over the edge and this is not there
                Rectangle {
                    id: edgeFade
                    objectName: "e4pcEdgeFade"
                    readonly property real over: content.height * root.contentScale - shape.height
                    visible: opacity > 0
                    opacity: Math.max(0, Math.min(1, edgeFade.over / 4))
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                    }
                    height: Math.min(parent.height, 32)
                    gradient: Gradient {
                        GradientStop {
                            position: 0
                            color: ColorUtils.applyAlpha(shape.fill, 0)
                        }
                        GradientStop {
                            position: 1
                            color: ColorUtils.applyAlpha(shape.fill, 1)
                        }
                    }
                }
            }

            // The pill's view as the bar draws it, less the picture that travels. Not while the panel is open: there
            // would be a second set of handlers and levels for nothing
            Item {
                objectName: "e4pcPillPicture"
                x: root.pillRect.x
                y: root.pillRect.y
                width: root.pillRect.width
                height: root.pillRect.height
                clip: true
                // Only while the shape is about the pill's size, whatever the fades say. Opening, its first frame on screen
                // may come some way into the motion, and the pill seen there through the card was a ghost. Closing, the
                // shape is still most of the card when the fade begins, and the pill's dots lay across the card's title
                opacity: Math.min(root.pillOpacity, Math.max(0, 1 - root.progress * (root.stage === "opening" ? 5 : 3)))
                Loader {
                    id: pillView
                    anchors.fill: parent
                    enabled: false
                    active: root.island !== null && root.stage !== "open"
                    sourceComponent: root.island?.viewFor(root.island.activeContentId) ?? null
                    onLoaded: {
                        if (root.stage === "waiting")
                            root.takeLead();
                        if ("leadHidden" in pillView.item)
                            pillView.item.leadHidden = Qt.binding(() => root.lead === pillView.item?.leadKind);
                    }
                }
            }

            DiCover {
                id: cover
                readonly property bool travels: root.lead === "cover" && !root.leadLost
                readonly property rect slot: root.inContent(content.coverSlot)
                readonly property rect at: travels ? root.travel(content.coverSlot) : slot
                x: at.x
                y: at.y
                width: at.width
                height: at.height
                visible: width > 0
                opacity: travels ? 1 : root.contentOpacity
                source: content.coverSource
                pillSize: root.lead === "cover" ? root.leadRect.width : Appearance.scaled(24)
                progress: travels ? root.progress : 1
                radius: travels ? root.mix(root.leadRadius, content.coverRadius) : content.coverRadius
            }

            // At one size and scaled, not resized: UserAvatar loads its picture again for every new size
            UserAvatar {
                id: avatar
                readonly property bool settled: status === Image.Ready || status === Image.Error
                readonly property bool travels: root.lead === "avatar" && !root.leadLost
                readonly property rect slot: root.inContent(content.avatarSlot)
                readonly property rect at: travels ? root.travel(content.avatarSlot) : slot
                x: at.x
                y: at.y
                width: Appearance.scaled(32)
                height: Appearance.scaled(32)
                transformOrigin: Item.TopLeft
                scale: at.width / width
                iconSize: Appearance.font.pixelSize.larger
                opacity: travels ? 1 : root.contentOpacity
            }

            // Closing: nothing in the card takes input any more. A click turns the shape round instead. The same while
            // the card is not to be seen yet: a second click on the pill must not press a button nobody saw. Both fades
            // count: turned round late in a close, the top is still half there while the rest (recording, timers,
            // notifications, session) is clear and waits out its pause. A press begun here ends here (`pressed`), or a
            // slow click would be lost when the card comes in under it
            MouseArea {
                anchors.fill: parent
                enabled: !root.open || Math.min(root.contentOpacity, root.lateOpacity) < 0.5 || pressed
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                onWheel: event => event.accepted = true
                onClicked: End4PcState.setIslandExpanded(root.screenName, !root.open)
            }
        }
    }
}
