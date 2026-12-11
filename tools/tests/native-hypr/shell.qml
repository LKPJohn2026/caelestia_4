// Throwaway shell for tools/tests/native-hypr/run.sh: drives HyprIpc and prints one line per check.
// NATIVE_HYPR_MODE=fake talks to fake_hypr.py; NATIVE_HYPR_MODE=real does read-only requests to the host Hyprland.
// Lines: "PASS <name>", "FAIL <name>: <why>", "REAL ...", and finally "RESULT PASS" or "RESULT FAIL".
import QtQuick
import Quickshell
import Caelestia4.Native

ShellRoot {
    id: root

    property int pending: 0
    property bool failed: false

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

    function fakeTests() {
        check("available", HyprIpc.available, "socket not seen");

        begin();
        HyprIpc.requestJson("big", function (ok, data, raw) {
            check("chunked json", ok && Array.isArray(data) && data.length === 1200
                  && data[1199].namespace === "layer-1199",
                  "ok=" + ok + " len=" + (data ? data.length : "undefined") + " raw=" + raw.length);
            end();
        });

        begin();
        HyprIpc.request("j/big", function (ok, reply) {
            let parsed = null;
            try { parsed = JSON.parse(reply); } catch (e) {}
            check("chunked raw", ok && parsed !== null && parsed.length === 1200, "ok=" + ok + " len=" + reply.length);
            end();
        });

        begin();
        HyprIpc.requestJson("getoption nope:nope", function (ok, data, raw) {
            check("non-json reply", ok === false && data === undefined && raw === "no such option",
                  "ok=" + ok + " data=" + data + " raw=" + raw);
            end();
        });

        begin();
        HyprIpc.requestBatch(["j/getoption a:b", "getoption c:d", "j/getoption nope:nope"], function (ok, replies) {
            check("batch split", ok && replies.length === 3 && JSON.parse(replies[0]).int === 5
                  && replies[1] === "option c:d\nint: 7" && replies[2] === "no such option",
                  "ok=" + ok + " replies=" + JSON.stringify(replies));
            end();
        });

        begin();
        HyprIpc.request("j/empty", function (ok, reply) {
            check("peer closed without data", ok === false && reply === "", "ok=" + ok + " reply=" + reply);
            end();
        });

        begin();
        const started = Date.now();
        HyprIpc.requestJson("hang", function (ok, data, raw) {
            const took = Date.now() - started;
            check("timeout", ok === false && data === undefined && took >= 2800 && took < 4500,
                  "ok=" + ok + " took=" + took);
            end();
        });

        // Identical reads are not merged: each one reaches the server (hits 1, 2 and 3)
        let counts = [];
        for (let i = 0; i < 3; i++) {
            begin();
            HyprIpc.requestJson("clients", function (ok, data) {
                counts.push(ok ? data.hits : -1);
                if (counts.length === 3)
                    check("reads not merged", counts.slice().sort().join(",") === "1,2,3", "hits=" + JSON.stringify(counts));
                end();
            });
        }

        // Identical writes are never merged: both reach the server (hits 1 and 2)
        let writes = [];
        for (let i = 0; i < 2; i++) {
            begin();
            HyprIpc.request("j/dispatch noop", function (ok, reply) {
                let hits = -1;
                try { hits = JSON.parse(reply).hits; } catch (e) {}
                writes.push(ok ? hits : -1);
                if (writes.length === 2)
                    check("writes not coalesced", writes.slice().sort().join(",") === "1,2", "hits=" + JSON.stringify(writes));
                end();
            });
        }

        // A callback that throws must not stop the others
        begin();
        HyprIpc.requestJson("echo", function () { throw new Error("deliberate"); });
        HyprIpc.requestJson("echo", function (ok, data) {
            check("callback throws", ok && data.echo === true, "ok=" + ok);
            end();
        });
    }

    // The socket file is left behind but nothing listens (ConnectionRefused at connect time): every
    // callback must still run, later, with ok=false, including two identical ones in flight together
    function staleTests() {
        check("available", HyprIpc.available, "socket file not seen");
        let sync = true;
        let calls = 0;
        const started = Date.now();
        function done(name) {
            return function (ok) {
                check(name, ok === false && !sync && Date.now() - started < 2000, "ok=" + ok + " sync=" + sync);
                calls++;
                if (calls === 3) {
                    // a second round after the first failure must not hang on a stale in-flight entry
                    begin();
                    HyprIpc.requestJson("clients", function (ok2) {
                        check("stale retry", ok2 === false, "ok=" + ok2);
                        end();
                    });
                }
                end();
            };
        }
        begin(); HyprIpc.requestJson("clients", done("stale json"));
        begin(); HyprIpc.requestJson("clients", done("stale json twice"));
        begin(); HyprIpc.requestBatch(["j/a", "j/b"], done("stale batch"));
        sync = false;
    }

    function realTests() {
        check("available", HyprIpc.available, "no Hyprland socket");
        begin();
        HyprIpc.request("j/layers", function (ok, reply) {
            console.log("REAL layers ok=" + ok + " len=" + reply.length + " md5=" + Qt.md5(reply));
            begin();
            HyprIpc.request("j/getoption general:gaps_in", function (ok2, reply2) {
                console.log("REAL gaps ok=" + ok2 + " len=" + reply2.length + " md5=" + Qt.md5(reply2));
                HyprIpc.requestJson("getoption general:gaps_in", function (ok3, data3) {
                    check("real getoption json", ok3 && typeof data3 === "object" && data3 !== null, "ok=" + ok3);
                    timeLoop(0, Date.now());
                });
            });
            end();
        });
    }

    // 100 sequential j/layers requests (sequential, so none are coalesced)
    property int loopBytes: 0
    function timeLoop(i, started) {
        if (i === 100) {
            console.log("REAL time100 ms=" + (Date.now() - started) + " chars=" + loopBytes);
            end();
            return;
        }
        HyprIpc.request("j/layers", function (ok, reply) {
            loopBytes += reply.length;
            if (!ok) check("real loop", false, "request " + i + " failed");
            timeLoop(i + 1, started);
        });
    }

    Component.onCompleted: {
        begin();
        if (Quickshell.env("NATIVE_HYPR_MODE") === "real")
            realTests();
        else if (Quickshell.env("NATIVE_HYPR_MODE") === "stale")
            staleTests();
        else
            fakeTests();
        end();
    }
}
