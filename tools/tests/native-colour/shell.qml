// Throwaway shell for tools/tests/native-colour/run.sh: drives ColourSampler and prints one line per check.
// NATIVE_COLOUR_DIR is this test's directory (expected.json, fixtures/); NATIVE_COLOUR_TMP holds the copies run.sh
// made: conc.png (a copy of f1 for the concurrency case), rw.png (a copy of f1 that gets overwritten with f2).
// Lines: "PASS <name>", "FAIL <name>: <why>", and finally "RESULT PASS" or "RESULT FAIL".
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia4.Native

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

        end();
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
