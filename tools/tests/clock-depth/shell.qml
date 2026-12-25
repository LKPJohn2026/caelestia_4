pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config as CC
import qs
import qs.services
import qs.modules.common
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.background as CB
import qs.modules.caelestia.nexus as Nexus
import qs.modules.caelestia.nexus.common
import qs.modules.caelestia.nexus.pages.wallandstyle.widgets as Pages

// caelestia4: see run.sh. Each step does something, then waits until what it should lead to is there; no step depends on
// how long that takes. One that never gets there ends the run at run.sh's time limit, with its name as the last line.
ShellRoot {
    id: root

    readonly property string dir: Quickshell.env("DEPTH_DIR")
    property int fails: 0
    property int step: -1
    property var shots: []
    property bool grabbing: false

    readonly property var win: background.instances[0] ?? null
    readonly property var wall: find(win?.contentItem, i => i.wallpaperPath !== undefined && i.sliding !== undefined)
    readonly property var mask: wall?.subjectMask ?? null
    readonly property var wallLayer: mask?.parent ?? null
    property Item canvas: null // all that is on it
    property var clock: null // the DesktopClock or the ClockWidget
    property var depth: null // its ClockBehindSubject

    // The clock behind something while the wallpaper is on its way to another would be a flash of the wrong shape. (From
    // the transition itself, not from what the code under test makes of it)
    readonly property var player: find(wall, i => i.progress !== undefined && i.prepare !== undefined)
    readonly property bool tooEarly: (depth?.behind ?? false) && (player?.progress ?? 1) < 1
    onTooEarlyChanged: if (tooEarly) check("the clock is whole while the wallpaper changes", false, wall.wallpaperPath)

    function check(what: string, ok: bool, got: var): void {
        console.log(ok ? "PASS" : "FAIL", what, ok ? "" : JSON.stringify(got ?? null));
        if (!ok)
            fails++;
    }

    function find(item: var, test: var): var {
        for (const k of [...(item?.children ?? [])]) {
            const hit = test(k) ? k : root.find(k, test);
            if (hit)
                return hit;
        }
        return null;
    }

    function calls(kind: string): var {
        log.reload();
        return log.text().split("\n").filter(l => l.startsWith(kind + "|")).map(l => l.slice(kind.length + 1));
    }

    function pic(name: string): string {
        return `${dir}/pics/${name}.png`;
    }

    // as Wallpapers.setWallpaper() does, without the script that makes the colours
    function show(name: string): void {
        CA.Wallpapers.actualCurrent = pic(name);
        Config.options.background.wallpaperPath = pic(name);
    }

    // The wallpaper is there, at rest
    function shown(name: string): bool {
        return wall.wallpaperPath === pic(name) && mask.settled;
    }

    // and the clock behind its subject, with the mask all there
    function behind(name: string): bool {
        return shown(name) && depth.behind && mask.strength === 1;
    }

    function lookUp(): bool {
        depth = find(win.contentItem, i => i.verdict !== undefined && i.picture !== undefined && i.width > 0);
        clock = depth;
        while (clock && clock.toneInputs === undefined)
            clock = clock.parent;
        return !!clock;
    }

    // Column `x` of a picture (400 wide, as high as its 180 rows fill) on the screen
    function column(x: real): real {
        return mask.mapToItem(win.contentItem, mask.width / 2 + (x - 200) * Math.max(mask.width / 400, mask.height / 180), 0).x;
    }

    // The widget, with this share of it left of the mask's end
    function place(share: real): void {
        const left = depth.mapToItem(win.contentItem, 0, 0).x, right = depth.mapToItem(win.contentItem, depth.width, 0).x;
        widget.x = clock.x + column(175) - share * (right - left) - left;
        widget.y = 300;
    }

    // and it has got there
    function placed(): bool {
        return Math.abs(clock.x - Math.round(widget.x)) < 0.01 && Math.abs(clock.y - Math.round(widget.y)) < 0.01;
    }

    // Saves the screen; cut and soft are columns of the wallpaper, right: the mask is on that side (check.py)
    function shoot(name: string, bare: string, cut: real, soft: real, right: bool): void {
        const at = depth && bare ? depth.mapToItem(win.contentItem, 0, 0) : null;
        const to = at ? depth.mapToItem(win.contentItem, depth.width, depth.height) : null;
        if (at)
            shots.push({ name: name, bare: bare, clock: [at.x, at.y, to.x - at.x, to.y - at.y], cut: cut < 0 ? -1 : column(cut),
                soft: soft < 0 ? -1 : column(soft), right: right === true, card: clock.bgEnabled === true });
        grabbing = true;
        canvas.grabToImage(result => {
            root.check(`the picture ${name} is saved`, result.saveToFile(`${root.dir}/out/${name}.png`), null);
            root.grabbing = false;
        });
    }

    function row(sid: string): var {
        return find(page, i => i.setting === sid);
    }

    function button(text: string): var {
        return find(page, i => i.text === text && typeof i.clicked === "function" && i.visible);
    }

    // Nexus' question
    function ask(): var {
        return find(win2.contentItem, i => i.opened !== undefined && i.title === "Download the model?");
    }

    function flip(sid: string): void {
        const r = row(sid);
        r.toggle();
        r.toggled();
    }

    readonly property Item page: pageLoader.item?.page ?? null
    readonly property var options: Config.options.background.depth

    // [what, do, until, then more checks]
    readonly property var steps: [
        ["the desktop is drawn", () => {}, () => win && wall && mask && shown("none"), () => {
            // The window's own item can't be made a picture of (it isn't QML's), so all in it goes into one that can
            const all = [...win.contentItem.children];
            canvas = canvasComp.createObject(win.contentItem);
            for (const item of all)
                item.parent = canvas;
            root.check("off: nothing has run", root.calls("cut").length === 0 && root.calls("model").length === 0, null);
            root.shoot("none", "", -1, -1);
        }],

        // Nexus: turned on without the model
        ["Nexus' page looks whether the model is there", () => pageLoader.active = true, () => page && SubjectCut.model === "none" && row("e4:background.depth.enable"), () => {
            root.check("by asking the script, once", JSON.stringify(root.calls("model")) === '["--check-model"]', root.calls("model"));
        }],
        ["turned on: it asks", () => {
            root.flip("e4:background.depth.enable");
        }, () => ask()?.opened, () => {
            root.check("and stays off meanwhile, with nothing to undo", !options.enable && NexusActions.steps.length === 0, [options.enable, NexusActions.steps.length]);
            ask().reject();
        }],
        ["refused: it stays off", () => {}, () => !ask().opened && !row("e4:background.depth.enable").checked, () => {
            root.check("and nothing was downloaded or run", root.calls("model").length === 1 && root.calls("cut").length === 0, root.calls("model"));
            modelExit.setText("3");
        }],
        ["accepted, and another file came than expected: it says so", () => {
            root.flip("e4:background.depth.enable");
            ask().accept();
        }, () => SubjectCut.downloadError === "wrong" && !SubjectCut.downloading, () => {
            root.check("and stays off", !options.enable && root.page.depthText.startsWith("The downloaded file is not"), root.page.depthText);
            root.check("it was asked for once", root.calls("model").filter(c => c === "--get-model").length === 1, root.calls("model"));
        }],

        ["the page is closed and opened again: that was read", () => pageLoader.active = false, () => !page, () => {
            root.check("nothing is said of it any more", SubjectCut.downloadError === "", SubjectCut.downloadError);
            SubjectCut.downloadError = "failed"; // one that failed while it was closed
            modelExit.setText("0");
            pageLoader.active = true;
        }],
        ["the model came by hand after a failed download: it is found, and the failure is over", () => {}, () => page && SubjectCut.model === "there" && row("e4:background.depth.enable"), () => {
            root.check("the page doesn't say it failed", SubjectCut.downloadError === "" && root.page.depthText === "", [SubjectCut.downloadError, root.page.depthText]);
            modelExit.setText("3");
        }],

        // Set by anything else than that switch: nothing is downloaded
        ["the option set elsewhere, without the model: the script says there is none", () => {
            SubjectCut.model = "";
            options.enable = true;
        }, () => SubjectCut.model === "none" && page.depthState === "no-model", () => {
            root.check("nothing was downloaded for it", root.calls("model").filter(c => c === "--get-model").length === 1, root.calls("model"));
            root.check("it was given what the screen shows", JSON.stringify(root.calls("cut")) === JSON.stringify([root.pic("none")]), root.calls("cut"));
            root.check("a button offers the download", root.button("Download") !== null, null);
            options.enable = false;
            modelExit.setText("0");
            cutExit.setText("0");
        }],
        ["accepted, and it came: on, and the script runs", () => {
            root.flip("e4:background.depth.enable");
            ask().accept();
        }, () => options.enable && SubjectCut.stateOf(pic("none")) === "refused", () => {
            root.check("the page says that there is no subject", root.page.depthText === "No clear subject in this wallpaper", root.page.depthText);
            root.check("and offers to delete the model, not to download it", root.button("Delete the model") !== null && root.button("Download") === null, null);
        }],

        // The Classic clock, on its solid card
        ["a wallpaper with a subject, no clock yet", () => show("half"), () => shown("half") && mask.strength === 1, () => root.shoot("half", "", -1, -1)],
        // (its first digit and more of the hour would be gone, though that is far less than 60 % of the clock)
        ["a subject that would hide a digit of the time: whole in front", () => CC.GlobalConfig.background.desktopClock.enabled = true, () => lookUp() && clock.bgEnabled && depth.verdict === "front", () => {
            root.check("Nexus says why", root.page.depthText.startsWith("The subject would hide the clock"), root.page.depthText);
            root.shoot("classic-digit", "half", -1, -1);
        }],
        ["the clock is behind one that takes the date", () => show("right"), () => behind("right"), () => {
            root.check("Nexus says so", root.page.depthText === "The subject is in front of the clock", root.page.depthText);
            root.shoot("classic", "half", 225, -1, true);
        }],
        ["locked: whole at once", () => GlobalStates.screenLocked = true, () => !depth.behind, () => root.shoot("classic-locked", "half", -1, -1)],
        ["unlocked: behind again", () => GlobalStates.screenLocked = false, () => behind("right"), () => {}],
        ["zoomed, and slid by the parallax", () => {
            Config.options.background.parallax.workspaceZoom = 1.1;
            Config.options.background.parallax.vertical = false;
            Config.options.background.parallax.enableWorkspace = true;
        }, () => wallLayer.width > win.width * 1.05 && !wall.sliding && behind("right") && Math.abs(depth.area.x - depth.mapToItem(mask, -depth.room, 0).x) < 0.01, () => root.shoot("classic-parallax", "half", 225, -1, true)],
        ["back", () => Config.options.background.parallax.enableWorkspace = false, () => !wall.sliding && wallLayer.width === win.width && behind("right"), () => {}],
        ["a soft edge in the mask", () => show("soft"), () => behind("soft"), () => root.shoot("classic-soft", "half", 235, 220, true)],
        ["a subject that would hide most of it: whole in front", () => {
            show("most");
            root.check("whole at once when the wallpaper changes", !depth.behind && player.progress === 1, [depth.behind, player.progress]);
        }, () => shown("most") && mask.strength === 1 && depth.verdict === "front", () => {
            root.check("Nexus says why", root.page.depthText.startsWith("The subject would hide the clock"), root.page.depthText);
            root.shoot("classic-front", "half", -1, -1);
        }],
        ["one that doesn't reach it", () => show("least"), () => shown("least") && mask.strength === 1 && depth.verdict === "apart", () => {
            root.check("nothing is cut then", !depth.behind, null);
        }],
        ["a wallpaper left out in Nexus", () => show("right"), () => behind("right"), () => {
            const leave = root.find(root.page, i => i.text === "Leave this wallpaper out" && i.visible);
            leave.toggle();
            leave.toggled();
        }],
        ["the clock is whole", () => {}, () => !depth.behind && page.depthState === "left-out", () => {
            root.check("it is remembered by its path", JSON.stringify([...options.skip]) === JSON.stringify([root.pic("right")]), options.skip);
            root.shoot("classic-left-out", "half", -1, -1);
        }],
        ["and back in", () => SubjectCut.leaveOut(pic("right"), false), () => behind("right"), () => {
            root.check("off the list", options.skip.length === 0, options.skip);
        }],
        ["a video: whole", () => {
            Config.options.background.wallpaperPath = root.dir + "/pics/film.mp4";
            Config.options.background.thumbnailPath = root.dir + "/pics/film.mp4.jpg";
        }, () => wall.moving && !depth.behind, () => {
            root.check("Nexus says so", root.page.depthState === "video", root.page.depthState);
            root.check("the script got no video", !root.calls("cut").some(c => c.includes("film")), root.calls("cut"));
        }],

        // A game, then the widget with text alone
        ["a wallpaper picked during a game", () => {
            CA.GameMode.enabled = true;
            show("two");
        }, () => shown("two") && mask.strength === 1, () => {
            root.check("the script waits", !root.calls("cut").includes(root.pic("two")) && SubjectCut.work === "", root.calls("cut"));
            CA.GameMode.enabled = false;
        }],
        ["the game is over: the script runs", () => CC.GlobalConfig.background.desktopClock.enabled = false, () => calls("cut").includes(pic("two")), () => {}],
        ["without a clock", () => {}, () => !lookUp(), () => root.shoot("two", "", -1, -1)],
        ["the digital clock, across black and white", () => {
            const w = Config.options.background.widgets.clock;
            w.style = "digital";
            w.digital.font.size = 90;
            // a line of its text, wider than the time: the subject takes the beginning of it
            w.quote.text = "The quick brown fox jumps over the lazy dog, and the dog does not mind it at all";
            w.quote.enable = true;
            w.enable = true;
        }, () => lookUp() && clock.drawnWidth > 100 && clock.toneInk, () => {
            root.place(0.25);
        }],
        ["it is behind the black part, and dark for the white one", () => {}, () => placed() && behind("two") && clock.toneInk.side === "dark" && !clock.textHalo && Math.abs(clock.colText.hslLightness - clock.toneInk.lightness) < 0.01, () => root.shoot("digital", "two", 175, -1)],
        ["the same when it is off: both parts count, so it needs a soft edge", () => options.enable = false, () => !depth.behind && clock.textHalo, () => root.shoot("digital-off", "two", -1, -1)],
        ["on a part that is mixed itself", () => {
            options.enable = true;
            show("stripes");
        }, () => placed() && behind("stripes") && clock.textHalo, () => root.shoot("digital-stripes", "stripes-bare", 175, -1)],
        ["held in the hand and moved off the subject: it is judged when it is let go", () => {
            clock.groupDragActive = true;
            root.place(-0.2);
        }, () => placed(), () => {
            root.check("still as it was", depth.verdict === "behind", depth.verdict);
            clock.groupDragActive = false;
        }],
        ["let go", () => {}, () => depth.verdict === "apart" && !depth.behind, () => {}],
        ["and back", () => root.place(0.2), () => placed() && behind("stripes"), () => root.shoot("digital-moved", "stripes-bare", 175, -1)],
        ["let go where a digit would be gone: whole in front", () => root.place(0.4), () => placed() && depth.verdict === "front", () => {}],
        // (now, not later: a wallpaper's second showing comes from the renderer's cache, a little different along edges)
        ["the same place without a clock", () => root.widget.enable = false, () => !lookUp(), () => root.shoot("stripes-bare", "", -1, -1)],
        ["with it again", () => root.widget.enable = true, () => lookUp() && depth.width > 50, () => {}],
        ["and without the quote, which is in front of the subject under the others", () => root.widget.quote.enable = false, () => lookUp() && depth.width > 50, () => {}],
        ...other("cookie", 0.3), ...other("daily", 0.3),
        ["a subject that takes the upper half and more, but not the time: whole in front all the same", () => {
            show("upper");
            root.widget.y = 360 - 0.72 * clock.drawnHeight;
        }, () => shown("upper") && mask.strength === 1 && placed() && depth.verdict !== "", () => {
            root.check("it is in front", depth.verdict === "front", depth.verdict);
        }],
        ...other("pixel", 0.2),
        // (a form whose digits ClockBehindSubject didn't know could lose them)
        ...form("pixel", () => root.widget.pixel.orientation = "horizontal"),
        ...form("daily", () => root.widget.daily.variant = "morning"),
        ...form("daily", () => root.widget.daily.variant = "script"),
        ...form("daily", () => root.widget.daily.variant = "bold"),
        ...form("digital", () => root.widget.digital.vertical = true),
        ["no clock any more", () => root.widget.enable = false, () => !lookUp(), () => {}],

        ["the script fails: that is said, and nothing is tried again by itself", () => {
            cutExit.setText("1");
            show("new");
        }, () => page.depthState === "failed", () => {
            root.check("one try", root.calls("cut").filter(c => c === root.pic("new")).length === 1, root.calls("cut"));
            cutExit.setText("4");
        }],
        ["the model is deleted: off, and the masks are forgotten", () => root.button("Delete the model").clicked(null), () => SubjectCut.model === "none" && !options.enable, () => {
            root.check("by the script", root.calls("model").includes("--remove-model") && Object.keys(SubjectCut.entries).length === 0, root.calls("model"));
            root.check("one download in all that was asked for and went well", root.calls("model").filter(c => c === "--get-model").length === 2, root.calls("model"));
        }]
    ]

    // All digits of the time are among those that have to stay
    function knowsDigits(): bool {
        const digits = text => text.replace(/\D/g, "").replace(/^0/, "");
        return digits([...depth.times].map(t => t?.text ?? "").join("")) === digits(DateTime.time);
    }

    function form(style: string, set: var): var {
        return [[`another form of the ${style} clock: its digits are known too`, () => {
            root.widget.style = style;
            set();
        }, () => lookUp() && knowsDigits(), () => {}]];
    }

    // the widget in another style: moved once it has its size
    function other(style: string, share: real): var {
        let old = null;
        return [
            [`the ${style} clock`, () => {
                old = [depth.width, depth.height].join();
                root.widget.style = style;
                show("half");
            }, () => [depth.width, depth.height].join() !== old && depth.width > 50 && shown("half"), () => root.place(share)],
            [`the ${style} clock is behind it too`, () => {}, () => placed() && behind("half") && knowsDigits(), () => root.shoot(style, "half", 175, -1)]
        ];
    }

    readonly property var widget: Config.options.background.widgets.clock

    function next(): void {
        step++;
        if (step >= steps.length) {
            list.setText(JSON.stringify(shots));
            list.waitForJob();
            console.log(`DEPTH DONE fails=${fails}`);
            Qt.quit();
            return;
        }
        console.log("step:", steps[step][0]);
        steps[step][1]();
        poll.start();
    }

    Timer {
        id: poll

        // what a step does may let other events in, this timer's too: never a step inside a step
        property bool inStep: false
        property bool passed: false // the step is over once its picture is saved

        interval: 20
        repeat: true
        onTriggered: {
            if (inStep || root.grabbing)
                return;
            inStep = true;
            try {
                if (passed) {
                    passed = false;
                    stop();
                    root.next();
                } else if (root.steps[root.step][2]()) {
                    passed = true;
                    root.check(root.steps[root.step][0], true, null);
                    root.steps[root.step][3]();
                }
            } finally {
                inStep = false;
            }
        }
    }

    Timer {
        running: Config.ready
        interval: 1
        onTriggered: {
            SubjectCut.delay = 0;
            root.next();
        }
    }

    FileView {
        id: log

        path: root.dir + "/calls"
        blockLoading: true
        blockAllReads: true
    }

    FileView {
        id: list

        path: root.dir + "/out/shots.json"
        printErrors: false
    }

    FileView {
        id: modelExit

        path: root.dir + "/model.exit"
        blockWrites: true
    }

    FileView {
        id: cutExit

        path: root.dir + "/cut.exit"
        blockWrites: true
    }

    Component {
        id: canvasComp

        Rectangle {
            anchors.fill: parent
            color: "black"
        }
    }

    CB.Background {
        id: background
    }

    FloatingWindow {
        id: win2

        implicitWidth: 700
        implicitHeight: 500

        Loader {
            id: pageLoader

            anchors.fill: parent
            active: false
            sourceComponent: Item {
                readonly property alias page: page

                objectName: "PageContainer" // where a question of the page goes

                Nexus.NexusState {
                    id: state

                    screen: win2.screen
                }

                Pages.ClockWidgetPage {
                    id: page

                    anchors.fill: parent
                    nState: state
                }
            }
        }
    }
}
