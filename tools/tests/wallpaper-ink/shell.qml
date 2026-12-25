import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config as CC
import qs
import qs.services
import qs.modules.common
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.background as CB
import qs.modules.caelestia.background.pcwidgets.clock
import qs.modules.caelestia.background.pcwidgets.customtext

// caelestia4: see run.sh. The picture is 1280 x 720 and shown at half that, so its white block is at 400,45 to 560,225
// and the rest is dark. Each step changes something and waits until the ink is what it should be: a step that never gets
// there ends the run at run.sh's time limit, with the step's name as the last line.
ShellRoot {
    id: root

    readonly property string dir: Quickshell.env("INK_DIR")
    readonly property string block: dir + "/block.png"
    readonly property var widgets: Config.options.background.widgets
    property int fails: 0
    property int step: -1

    function check(what: string, ok: bool, got: var): void {
        console.log(ok ? "PASS" : "FAIL", what, ok ? "" : JSON.stringify(got));
        if (!ok)
            fails++;
    }

    function runs(): var {
        scriptLog.reload();
        return scriptLog.text().split("\n").filter(l => l);
    }

    function put(w: var, x: real, y: real): void {
        w.x = x;
        w.y = y;
    }

    // every item under one that passes
    function under(item: Item, passes: var): var {
        let found = [];
        for (let i = 0; i < item.children.length; i++) {
            const child = item.children[i];
            if (passes(child))
                found.push(child);
            found = found.concat(under(child, passes));
        }
        return found;
    }

    // the soft edges that are drawn (TextHalo.qml): a layer's effect is an item beside the one it is made from
    function halos(item: Item): var {
        return under(item, i => i.halo !== undefined && i.spread !== undefined);
    }

    // the Classic clock's card, looked for under an item
    function cards(item: Item): var {
        return under(item, i => i.border !== undefined && i.width === classic.width && i.height === classic.height);
    }

    // the wallpaper as the workspace parallax leaves it; the widgets here stay, as the Classic clock does
    function slide(x: real): void {
        shown.sliding = true;
        shown.x = x;
        shown.sliding = false;
    }

    function near(a: real, b: real): bool {
        return Math.abs(a - b) < 0.01;
    }

    // [what, do, until, then more checks]
    readonly property var steps: [
        ["on the dark part: light ink, as light as it always was", () => {}, () => text.toneInk?.side === "light" && !text.colAnimating, () => {
            root.check("its lightness is 0.8 and it has no halo", root.near(text.colText.hslLightness, 0.8) && !text.textHalo, [text.colText, text.toneInk]);
            root.check("the digital clock too", clock.toneInk?.side === "light" && !clock.textHalo, clock.toneInk);
            root.check("the Classic clock keeps the theme's colours", classic.tonePatch !== null && String(classic.safePrimary) === String(classic.themePrimary)
                && String(classic.safeSecondary) === String(classic.themeSecondary) && String(classic.safeTertiary) === String(classic.themeTertiary) && !classic.halo,
                [classic.safePrimary, classic.themePrimary, classic.tonePatch]);
            root.check("no script was started for a colour", root.runs().length === 0, root.runs());
        }],
        ["moved onto the white block: dark ink, no halo", () => {
            root.put(root.widgets.customText, 450, 100);
            root.put(root.widgets.clock, 420, 60);
        }, () => text.toneInk?.side === "dark" && clock.toneInk?.side === "dark" && !text.textHalo && !clock.textHalo && root.near(text.colText.hslLightness, 0.12), () => {
            // made while the desktop's map is there: the colour is right from the start
            const copy = copyComp.createObject(holder);
            root.check("the lock screen's copy has its ink at once", copy.toneInk?.side === "dark" && root.near(copy.colText.hslLightness, 0.12), [copy.toneInk, copy.colText]);
            copy.destroy();
        }],
        ["half on the block: a halo", () => {
            root.check("none was drawn until now", root.halos(holder).length === 0, root.halos(holder).length);
            root.put(root.widgets.customText, 370, 100);
            root.put(root.widgets.clock, 400 - clock.drawnWidth / 2, 60);
        }, () => text.textHalo && clock.textHalo, () => {
            root.check("the halo is of the opposite brightness", String(text.haloColor) === (text.toneInk.side === "dark" ? "#ffffff" : "#000000"), [text.haloColor, text.toneInk]);
            for (const w of [text, clock])
                root.check("and is drawn around " + w.configEntryName, root.halos(w).length === 1 && String(root.halos(w)[0].halo) === String(w.haloColor), root.halos(w).length);
            root.widgets.customText.shadow = true;
            root.check("also in place of the text's own shadow", root.halos(text).length === 1, root.halos(text).length);
        }],
        ["a colour picked by hand stays, without a halo", () => root.widgets.customText.color = "primary",
            () => String(text.textColor) === String(Appearance.colors.colPrimary) && !text.textHalo, () => {
            root.check("none is drawn around it", root.halos(text).length === 0, root.halos(text).length);
        }],
        ["back on the dark part", () => {
            root.widgets.customText.color = "";
            root.put(root.widgets.clock, 20, 20);
            root.put(root.widgets.customText, 20, 280);
        }, () => text.toneInk?.side === "light" && !text.textHalo, () => {}],
        ["a video: always a halo", () => shown.moving = true, () => text.textHalo && classic.halo, () => {
            root.check("dark, around light text", String(text.haloColor) === "#000000", text.haloColor);
        }],
        ["the video ends", () => shown.moving = false, () => !text.textHalo && !classic.halo, () => {}],

        ["the Classic clock on white", () => root.place(400, 45, 160, 180), () => classic.tonePatch?.low > 0.9, () => {
            const l = c => 0.2126 * root.lin(c.r) + 0.7152 * root.lin(c.g) + 0.0722 * root.lin(c.b);
            for (const c of ["safePrimary", "safeSecondary", "safeTertiary"])
                root.check(c + " has 4.5 on white", 1.05 / (l(classic[c]) + 0.05) >= 4.4, classic[c]);
            root.check("and keeps its hue", root.near(classic.safePrimary.hslHue, classic.themePrimary.hslHue), [classic.safePrimary, classic.themePrimary]);
        }],
        ["with its card on: the theme's colours read on that", () => {
            CC.GlobalConfig.background.desktopClock.background.opacity = 1;
            CC.GlobalConfig.background.desktopClock.background.enabled = true;
        }, () => classic.bgEnabled && String(classic.safePrimary) === String(classic.themePrimary), () => {}],
        ["half on the block without the card: a halo", () => {
            CC.GlobalConfig.background.desktopClock.background.enabled = false;
            root.place(320, 45, 160, 180);
        }, () => !classic.bgEnabled && classic.halo, () => {
            root.check("it is drawn, in place of the shadow", root.halos(classic).length === 1 && !root.cards(classic)[0].parent.layer.enabled, root.halos(classic).length);
        }],
        ["the same with a card that hides little", () => {
            CC.GlobalConfig.background.desktopClock.background.opacity = 0.3;
            CC.GlobalConfig.background.desktopClock.background.enabled = true;
        }, () => classic.bgEnabled && classic.halo && root.near(root.cards(classic)[0].opacity, 0.3), () => {
            const halos = root.halos(classic);
            root.check("the halo is around the text, not around the card", halos.length === 1 && root.under(halos[0].source.sourceItem, i => i.text !== undefined).length > 0
                && root.cards(halos[0].source.sourceItem).length === 0, halos.length);
            root.check("the card keeps its shadow", root.cards(classic)[0].parent.layer.enabled === CC.GlobalConfig.background.desktopClock.shadow.enabled, null);
        }],

        ["on white, before the parallax moves it", () => {
            CC.GlobalConfig.background.desktopClock.background.enabled = false;
            root.place(400, 45, 160, 180);
            root.put(root.widgets.customText, 450, 100);
        }, () => !classic.bgEnabled && classic.tonePatch?.low > 0.9 && text.toneInk?.side === "dark" && root.near(text.x, 450) && root.near(text.y, 100), () => {}],
        ["the parallax slides the dark part under them: the ink follows", () => root.slide(-200),
            () => classic.tonePatch?.high < 0.1 && text.toneInk?.side === "light", () => {}],
        ["and back", () => root.slide(0), () => classic.tonePatch?.low > 0.9 && text.toneInk?.side === "dark", () => {}],
        ["off the block again", () => root.put(root.widgets.customText, 20, 280), () => text.toneInk?.side === "light", () => {}],

        ["a video looked at in the launcher changes nothing", () => {
            CA.Wallpapers.showPreview = true;
            shown.wallpaperPath = root.dir + "/film.mp4";
        }, () => WallpaperTone.unreadable(root.dir + "/film.mp4"), () => {
            text.updateTone();
            root.check("the ink stays", text.toneInk?.side === "light", text.toneInk);
            shown.wallpaperPath = root.block;
            CA.Wallpapers.showPreview = false;
            root.check("still no script", root.runs().length === 0, root.runs());
        }],
        ["a picture Qt can't read: the script chooses, as before", () => {
            root.put(root.widgets.customText, 450, 100);
            shown.wallpaperPath = root.dir + "/broken.png";
        }, () => text.toneInk === null && String(text.dominantColor) === "#ffffff", () => {
            root.check("it was given that picture", root.runs().length > 0 && root.runs().every(l => l === root.dir + "/broken.png"), root.runs());
            root.check("the Classic clock has the theme's colours", String(classic.safePrimary) === String(classic.themePrimary) && !classic.halo, classic.safePrimary);
        }],
        ["back to the first picture, while the other one's file is put right", () => {
            shown.wallpaperPath = root.block;
            repair.running = true;
        }, () => text.toneInk?.side === "dark" && repair.done, () => {}],
        // (without the Classic clock, which asks for a picture's map on its own)
        ["the other one again: it can be read now", () => {
            classic.picture = nothing;
            shown.wallpaperPath = root.dir + "/broken.png";
        }, () => text.usesTone && text.toneInk?.side === "dark" && !WallpaperTone.unreadable(text.shownPath), () => {
            classic.picture = shown;
            shown.wallpaperPath = root.block;
        }],
        ["the switch off: the script chooses, as before", () => {
            text.dominantColor = "#000000";
            Config.options.background.readableText = false;
        }, () => text.toneInk === null && String(text.dominantColor) === "#ffffff", () => {
            root.check("with the picture this screen shows", root.runs()[root.runs().length - 1] === root.block, root.runs());
            root.check("the Classic clock has the theme's colours", classic.tonePatch === null && String(classic.safePrimary) === String(classic.themePrimary) && !classic.halo, classic.safePrimary);
        }],
        ["on again, and placed on the calmest spot: the script for the place, the ink from there", () => {
            Config.options.background.readableText = true;
            root.widgets.customText.placementStrategy = "leastBusy";
        }, () => text.toneInk?.side === "light" && text.x > 0 && Math.abs(text.x + text.drawnWidth / 2 - 300) < 2, () => {}]
    ]

    function lin(v: real): real {
        return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    }

    // the Classic clock with its text over that part
    function place(x: real, y: real, w: real, h: real): void {
        classic.absX = x + w / 2 - classic.width / 2;
        classic.absY = y + h / 2 - classic.height / 2;
    }

    function next(): void {
        step++;
        if (step >= steps.length) {
            console.log(`INK DONE fails=${fails}`);
            Qt.quit();
            return;
        }
        console.log("step:", steps[step][0]);
        steps[step][1]();
        poll.start();
    }

    // looks again until the step is there; no step depends on how long that takes
    Timer {
        id: poll

        interval: 20
        repeat: true
        onTriggered: {
            if (!root.steps[root.step][2]())
                return;
            stop();
            root.check(root.steps[root.step][0], true, null);
            root.steps[root.step][3]();
            root.next();
        }
    }

    Process {
        id: repair

        property bool done: false

        command: ["cp", root.block, root.dir + "/broken.png"]
        onExited: code => done = code === 0
    }

    FileView {
        id: scriptLog
        path: root.dir + "/script.log"
        blockLoading: true
        blockAllReads: true
    }

    Timer {
        running: Config.ready
        interval: 1
        onTriggered: {
            if (!WallpaperTone.available) {
                root.check("the native module can make a brightness map (else it is too old: build it again)", false, null);
                console.log("INK DONE fails=1");
                Qt.quit();
                return;
            }
            root.put(root.widgets.customText, 20, 280);
            root.put(root.widgets.clock, 20, 20);
            root.widgets.customText.fontSize = 24;
            root.widgets.customText.content = "Hi";
            root.widgets.customText.shadow = false;
            Config.options.caelestia.desktopWeather = false;
            root.widgets.clock.placementStrategy = "free";
            root.widgets.clock.style = "digital";
            root.widgets.clock.digital.font.size = 24;
            root.widgets.clock.digital.showDate = false;
            loaded.active = true;
            root.place(40, 100, 160, 100);
            root.next();
        }
    }

    readonly property CustomTextWidget text: loaded.item?.text ?? null
    readonly property ClockWidget clock: loaded.item?.clock ?? null
    readonly property CB.DesktopClock classic: loaded.item?.classic ?? null

    FloatingWindow {
        implicitWidth: 640
        implicitHeight: 360

        // stands in for the wallpaper's Loader in Background.qml
        Item {
            id: shown

            property string wallpaperPath: root.block
            property bool moving: false
            property bool sliding: false

            width: 640
            height: 360
        }

        Item {
            id: nothing

            property string wallpaperPath
            property bool moving: false
            property bool sliding: false
        }

        Item {
            id: holder

            width: 640
            height: 360

            Loader {
                id: loaded

                active: false
                sourceComponent: Item {
                    readonly property alias text: text
                    readonly property alias clock: clock
                    readonly property alias classic: classic

                    width: 640
                    height: 360

                    CustomTextWidget {
                        id: text

                        readonly property bool colAnimating: !root.near(colText.hslLightness, toneInk?.lightness ?? -1)

                        screenWidth: 640
                        screenHeight: 360
                        scaledScreenWidth: 640
                        scaledScreenHeight: 360
                        wallpaperScale: 1
                        wallpaperItem: shown
                    }

                    ClockWidget {
                        id: clock

                        screenWidth: 640
                        screenHeight: 360
                        scaledScreenWidth: 640
                        scaledScreenHeight: 360
                        wallpaperScale: 1
                        wallpaperItem: shown
                    }

                    CB.DesktopClock {
                        id: classic

                        x: absX
                        y: absY
                        clockScale: 0.15
                        wallpaper: shown
                        picture: shown
                        absX: 0
                        absY: 0
                    }
                }
            }
        }
    }

    Component {
        id: copyComp

        CustomTextWidget {
            screenWidth: 640
            screenHeight: 360
            scaledScreenWidth: 640
            scaledScreenHeight: 360
            wallpaperScale: 1
            wallpaperItem: shown
        }
    }
}
