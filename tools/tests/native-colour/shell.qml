// Throwaway shell for tools/tests/native-colour/run.sh: drives ColourSampler and prints one line per check.
// NATIVE_COLOUR_DIR is this test's directory (expected.json, fixtures/); NATIVE_COLOUR_TMP holds the copies run.sh
// made: conc.png (a copy of f1 for the concurrency case), rw.png (a copy of f1 that gets overwritten with f2) and
// tone.png (the same, for toneGrid). services/ beside this file has WallpaperTone.qml, the user of toneGrid.
// Lines: "PASS <name>", "FAIL <name>: <why>", and finally "RESULT PASS" or "RESULT FAIL".
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia4.Native
import qs.services

ShellRoot {
    id: root

    readonly property string dir: Quickshell.env("NATIVE_COLOUR_DIR")
    readonly property string tmp: Quickshell.env("NATIVE_COLOUR_TMP")
    property var expected: null
    property int pending: 0
    property bool failed: false
    property bool started: false

    function check(name, cond, why) {
        if (cond) {
            console.log("PASS " + name);
        } else {
            failed = true;
            console.log("FAIL " + name + ": " + why);
        }
    }

    function begin() { pending++; }
    function end() {
        pending--;
        if (pending === 0)
            console.log("RESULT " + (failed ? "FAIL" : "PASS"));
    }

    function fixture(file) {
        return expected.fixtures.find(f => f.file === file);
    }

    // expected.json writes NaN as the string "NaN"; Number() turns it back
    function rectsOf(fx) {
        return fx.rects.map(r => ({ x: Number(r.x), y: Number(r.y), width: Number(r.width), height: Number(r.height) }));
    }

    // "" when the results match the expected entries, else the first few differences
    function diff(fx, ok, results) {
        if (ok !== true)
            return "ok=" + ok;
        if (!Array.isArray(results) && !(results && results.length !== undefined))
            return "results is not an array";
        if (results.length !== fx.rects.length)
            return "length " + results.length + " != " + fx.rects.length;
        let errs = [];
        for (let i = 0; i < fx.rects.length; i++) {
            const e = fx.rects[i];
            const r = results[i];
            if (r.valid !== e.valid || r.background !== e.background || r.text !== e.text)
                errs.push("#" + i + " (" + e.x + "," + e.y + "," + e.width + "," + e.height + ") got "
                          + JSON.stringify(r) + " want valid=" + e.valid + " " + e.background + "/" + e.text);
        }
        return errs.slice(0, 5).join("; ");
    }

    // sample() and check that the callback came later, exactly once
    function sampleChecked(name, path, rects, cb) {
        begin();
        let returned = false;
        let calls = 0;
        ColourSampler.sample(path, rects, function (ok, results) {
            calls++;
            if (calls > 1) {
                check(name + " called once", false, "callback ran " + calls + " times");
                return;
            }
            if (!returned)
                check(name + " async", false, "callback ran inside sample()");
            cb(ok, results);
            end();
        });
        returned = true;
    }

    function run() {
        if (started)
            return;
        started = true;
        expected = JSON.parse(expectedFile.text());
        begin();

        check("available", ColourSampler.available === true, "available=" + ColourSampler.available);

        // 1. 20 simultaneous calls on a file nobody decoded yet, before anything else runs: with other files in
        // flight the 2-image cache could evict it between calls and a late call would decode again (run.sh counts
        // the decodes)
        const f1 = fixture("f1-gradient.png");
        let concDone = 0;
        let concBad = [];
        for (let i = 0; i < 20; i++) {
            const n = i;
            sampleChecked("concurrent " + n, tmp + "/conc.png", rectsOf(f1), function (ok, results) {
                const d = diff(f1, ok, results);
                if (d !== "")
                    concBad.push(n + ": " + d);
                if (++concDone === 20) {
                    check("concurrent x20 same file", concBad.length === 0, concBad.slice(0, 3).join(" | "));
                    rest();
                }
            });
        }
        end();
    }

    function rest() {
        begin();
        const f1 = fixture("f1-gradient.png");

        // 2. every fixture, all its rects in one call
        for (const fx of expected.fixtures) {
            const f = fx;
            sampleChecked("fixture " + f.file, dir + "/fixtures/" + f.file, rectsOf(f), function (ok, results) {
                const d = diff(f, ok, results);
                check("fixture " + f.file + " (" + f.rects.length + " rects)", d === "", d);
            });
        }

        // 3. rewrite in place: same path, f2's bytes; the cache must not answer with f1's pixels
        sampleChecked("rewrite before", tmp + "/rw.png", rectsOf(f1), function (ok, results) {
            const d = diff(f1, ok, results);
            check("rewrite: first read is f1", d === "", d);
            begin();
            overwrite.running = true;
        });

        // 4. a missing file: ok=false, one invalid entry per rect
        sampleChecked("missing", tmp + "/missing.png", rectsOf(f1).slice(0, 3), function (ok, results) {
            const good = ok === false && results.length === 3
                && results.every(r => r.valid === false && r.background === "" && r.text === "");
            check("missing file", good, "ok=" + ok + " results=" + JSON.stringify(results));
        });

        // 5. no rects, and rects that are not rects
        sampleChecked("empty", dir + "/fixtures/f2-solid.png", [], function (ok, results) {
            check("no rects", ok === true && results.length === 0, "ok=" + ok + " results=" + JSON.stringify(results));
        });
        sampleChecked("garbage", dir + "/fixtures/f2-solid.png",
                      [{ x: 1 }, 5, { x: "a", y: 0, width: 4, height: 4 }, { x: 0, y: 0, width: Infinity, height: 4 },
                       { x: 2, y: 2, width: 3, height: 3 }],
                      function (ok, results) {
            const good = ok === true && results.length === 5 && results.slice(0, 4).every(r => r.valid === false)
                && results[4].valid === true && results[4].background === "#f4efe6";
            check("malformed rects are invalid", good, "ok=" + ok + " results=" + JSON.stringify(results));
        });

        // 6. the brightness maps
        for (const t of expected.tones) {
            const e = t;
            toneChecked("tones " + e.file, dir + "/fixtures/" + e.file, function (ok, grid) {
                const d = toneDiff(e, ok, grid);
                check("tones " + e.file + " (" + e.cells.length + " cells)", d === "", d);
            });
        }
        toneChecked("tones missing", tmp + "/missing.png", function (ok, grid) {
            check("tones of a missing file", ok === false && JSON.stringify(grid) === "{}", "ok=" + ok + " grid=" + JSON.stringify(grid));
        });
        // asked for twice, one after the other (run.sh: read once), then rewritten in place
        const tone1 = expected.tones.find(t => t.file === "f1-gradient.png");
        toneChecked("tones first", tmp + "/tone.png", function (ok, grid) {
            toneChecked("tones again", tmp + "/tone.png", function (ok, grid) {
                const d = toneDiff(tone1, ok, grid);
                check("tones: the same file again", d === "", d);
                begin();
                overwriteTone.running = true;
            });
        });

        service();
        end();
    }

    // toneGrid() and check that the callback came later
    function toneChecked(name, path, cb) {
        begin();
        let returned = false;
        ColourSampler.toneGrid(path, function (ok, grid) {
            check(name + " async", returned, "callback ran inside toneGrid()");
            cb(ok, grid);
            end();
        });
        returned = true;
    }

    // Image decoders differ a little, so not to the last digit
    function toneDiff(e, ok, grid) {
        if (ok !== true)
            return "ok=" + ok;
        for (const k of ["width", "height", "cols", "rows"])
            if (grid[k] !== e[k])
                return k + "=" + grid[k] + " want " + e[k];
        for (const k of ["mean", "low", "high"])
            if (grid[k].length !== e.cols * e.rows)
                return k + " has " + grid[k].length + " values";
        const errs = [];
        for (const c of e.cells)
            for (const k of ["mean", "low", "high"]) {
                const got = grid[k][c.row * e.cols + c.col];
                if (!(Math.abs(got - c[k]) <= 0.01))
                    errs.push(k + " of cell " + c.col + "," + c.row + " is " + got + " want " + c[k]);
            }
        return errs.slice(0, 5).join("; ");
    }

    // 7. WallpaperTone.qml with the real module: the map of a picture by its path, once it has answered
    property var serviceStep: null
    function service() {
        begin();
        const block = dir + "/fixtures/t1-block.png";
        check("service available", WallpaperTone.available === true, "available=" + WallpaperTone.available);
        check("service: nothing before asking", !WallpaperTone.known(block) && WallpaperTone.patch(block, 1280, 720, 0, 0, 10, 10) === null, "known");
        // the second one while the first is on its way: one answer
        WallpaperTone.ask(block);
        WallpaperTone.ask(block);
        serviceStep = function () {
            const at = (x, y) => WallpaperTone.patch(block, 640, 360, x, y, 60, 60);
            check("service: the part under a widget", at(450, 100)?.low > 0.99 && at(100, 100)?.high < 0.01,
                  JSON.stringify([at(450, 100), at(100, 100)]));
            const onBlock = WallpaperTone.ink("#8080ff", { light: 0.8, dark: 0.12 }, at(450, 100), "");
            const beside = WallpaperTone.ink("#8080ff", { light: 0.8, dark: 0.12 }, at(100, 100), "");
            check("service: dark ink on the block, light ink beside it", onBlock.side === "dark" && beside.side === "light" && !onBlock.halo && !beside.halo,
                  JSON.stringify([onBlock, beside]));
            const kept = WallpaperTone.keepOrInk("#c0c0ff", at(100, 100));
            const changed = WallpaperTone.keepOrInk("#c0c0ff", WallpaperTone.over(at(100, 100), "#ffffff", 0.9));
            check("service: a colour that reads is kept, not on a white card", kept.keep === true && changed.keep === false && changed.side === "dark",
                  JSON.stringify([kept, changed]));
            serviceStep = function () {
                check("service: a picture that can't be read", WallpaperTone.known(tmp + "/missing.png") && WallpaperTone.unreadable(tmp + "/missing.png"), "not unreadable");
                // eight more push the first ones out
                let left = 8;
                serviceStep = function () {
                    if (--left > 0)
                        return;
                    serviceStep = null;
                    check("service: keeps the last 8", Object.keys(WallpaperTone.grids).length === 8 && !WallpaperTone.known(block), Object.keys(WallpaperTone.grids).join(" "));
                    end();
                };
                for (let i = 0; i < 8; i++)
                    WallpaperTone.ask(tmp + "/none" + i + ".png");
            };
            WallpaperTone.ask(tmp + "/missing.png");
        };
    }

    Connections {
        target: WallpaperTone
        function onRevisionChanged() {
            if (root.serviceStep)
                root.serviceStep();
        }
    }

    Process {
        id: overwriteTone
        command: ["cp", root.dir + "/fixtures/f2-solid.png", root.tmp + "/tone.png"]
        onExited: (code, status) => {
            root.check("tones rewrite: cp", code === 0, "exit " + code);
            root.toneChecked("tones rewritten", root.tmp + "/tone.png", function (ok, grid) {
                const d = root.toneDiff(root.expected.tones.find(t => t.file === "f2-solid.png"), ok, grid);
                root.check("tones: rewritten in place", d === "", d);
            });
            root.end();
        }
    }

    Process {
        id: overwrite
        // cp writes into the existing file (same inode, same path), as a screenshot tool rewriting it does
        command: ["cp", root.dir + "/fixtures/f2-solid.png", root.tmp + "/rw.png"]
        onExited: (code, status) => {
            root.check("rewrite: cp", code === 0, "exit " + code);
            const f2 = root.fixture("f2-solid.png");
            root.sampleChecked("rewrite after", root.tmp + "/rw.png", root.rectsOf(f2), function (ok, results) {
                const d = root.diff(f2, ok, results);
                root.check("rewrite: second read is f2", d === "", d);
            });
            root.end();
        }
    }

    FileView {
        id: expectedFile
        path: root.dir + "/expected.json"
        blockLoading: true
    }

    Timer {
        interval: 1
        running: true
        onTriggered: root.run()
    }
}
