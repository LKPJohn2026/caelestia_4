// caelestia4: the bar's Network popout (bar/popouts/Network.qml) with the real NetworkConnection and CircularIndicator,
// offscreen, over a stub Nmcli (stubs/). The spinner of a network being connected stops on every way a connect can
// end: a success, a failure from nmcli, NM's connectionFailed, need-auth on a saved profile (which asks for the
// password, once, for a WPA-PSK profile only: never for an EAP one, which the password popout would delete) and, with no answer at all, the popout's own timeout; an answer after the popout is gone throws
// nothing. A CircularIndicator spins only while it and its window are visible. Prints PASS/FAIL lines and
// "SPIN DONE fails=N". Run by run.sh
import QtQuick
import Quickshell
import qs.modules.caelestia.adapters
import qs.modules.caelestia.bar.popouts as Popouts
import qs.modules.caelestia.components.controls

ShellRoot {
    id: root

    property int fails: 0
    property int at: 0
    property real since: Date.now()
    property var mark: ({})
    readonly property var saved: ({ ssid: "SavedNet", bssid: "", strength: 70, frequency: 2412, active: false,
            security: "WPA2", isSecure: true })
    readonly property var corp: ({ ssid: "CorpNet", bssid: "", strength: 65, frequency: 2412, active: false,
            security: "WPA2 802.1X", isSecure: true })
    readonly property var fresh: ({ ssid: "NewNet", bssid: "", strength: 60, frequency: 2412, active: false,
            security: "WPA2", isSecure: true })
    readonly property var open: ({ ssid: "OpenNet", bssid: "", strength: 50, frequency: 2412, active: false,
            security: "", isSecure: false })

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function all(item, test) {
        let out = test(item) ? [item] : [];
        for (const child of item.children)
            out = out.concat(all(child, test));
        return out;
    }
    // The popout's CircularIndicators that are spinning now
    function spinners() {
        return all(popout, x => x.spinning === true);
    }
    function lastCall() {
        return Nmcli.calls[Nmcli.calls.length - 1];
    }
    function answer(result) {
        lastCall().callback(result);
    }
    function failure(needsPassword) {
        return { success: false, output: "", error: needsPassword ? "Secrets were required, but not provided" : "boom",
            exitCode: 4, needsPassword: needsPassword };
    }
    function reset() {
        popState.currentName = "network";
        popout.passwordNetwork = null;
        popout.showPasswordDialog = false;
        root.mark = {};
    }
    function waited(ms) {
        return Date.now() - root.since > ms;
    }

    Popouts.PopoutState {
        id: popState

        currentName: "network"
        hasCurrent: true
        onCurrentNameChanged: if (currentName === "wirelesspassword") root.mark.asks = (root.mark.asks || 0) + 1
    }

    FloatingWindow {
        id: win

        implicitWidth: 500
        implicitHeight: 700
        visible: true

        Popouts.Network {
            id: popout

            popouts: popState
        }

        CircularIndicator {
            id: lone

            running: true
        }
    }

    Component {
        id: popoutComp

        Popouts.Network {
            popouts: popState
        }
    }

    readonly property var steps: [
        { name: "setup", wait: () => true, run: () => {
            Nmcli.savedSsids = ["SavedNet", "CorpNet"];
            Nmcli.savedSecurity = { SavedNet: "wpa-psk", CorpNet: "wpa-eap" };
            Nmcli.networks = [root.saved, root.corp, root.fresh, root.open];
        } },
        { name: "rows", wait: () => root.all(popout, x => x.modelData !== undefined && x.isConnecting !== undefined).length === 4,
            run: () => {
            root.check(root.spinners().length === 0, "nothing spins before a connect");
            root.check(lone.spinning, "a running indicator in a visible window spins");
        } },

        // A saved profile NM fails with need-auth (the host's case): a result callback, the spinner ends, the
        // password popout opens once although nmcli says so twice
        { name: "saved connect", wait: () => true, run: () => {
            root.reset();
            popout.connectTo(root.saved);
            root.check(popout.connectingToSsid === "SavedNet", "a connect marks the network as connecting");
            root.check(lastCall().kind === "connect" && lastCall().ssid === "SavedNet",
                "a saved secured profile connects straight away");
            root.check(typeof lastCall().callback === "function", "the saved-profile connect has a result callback");
        } },
        { name: "saved spinning", wait: () => root.spinners().length === 1, run: () => {
            root.check(true, "its spinner spins");
            root.answer(root.failure(true));
            root.answer(root.failure(true));
            root.check(popout.connectingToSsid === "", "need-auth on a saved profile ends the connecting state");
            root.check(popState.currentName === "wirelesspassword" && popout.passwordNetwork?.ssid === "SavedNet",
                "need-auth on a saved profile opens the password popout for it");
            root.check(root.mark.asks === 1, "the password is asked for once (asked " + root.mark.asks + ")");
        } },
        { name: "saved stopped", wait: () => root.spinners().length === 0 || root.waited(15000), run: () => {
            root.check(root.spinners().length === 0, "the spinner stops after need-auth");
        } },

        // A saved WPA-Enterprise profile with need-auth (its secrets are an agent's): the spinner ends, no password
        // popout (it would delete the profile and re-make it as WPA-PSK)
        { name: "saved eap", wait: () => true, run: () => {
            root.reset();
            popout.connectTo(root.corp);
            root.check(lastCall().kind === "connect" && lastCall().ssid === "CorpNet",
                "a saved enterprise profile connects straight away");
            root.answer(root.failure(true));
            root.check(popout.connectingToSsid === "", "need-auth on a saved EAP profile ends the connecting state");
            root.check(popState.currentName === "network" && !root.mark.asks,
                "need-auth on a saved EAP profile asks for no password");
        } },
        { name: "eap stopped", wait: () => root.spinners().length === 0 || root.waited(15000), run: () => {
            root.check(root.spinners().length === 0, "the spinner stops after need-auth on an EAP profile");
        } },

        // Any other failure from nmcli ends it, without asking for a password
        { name: "plain failure", wait: () => true, run: () => {
            root.reset();
            popout.connectTo(root.saved);
            root.answer(root.failure(false));
            root.check(popout.connectingToSsid === "", "a failed connect ends the connecting state");
            root.check(popState.currentName === "network", "a plain failure asks for no password");
        } },
        { name: "plain stopped", wait: () => root.spinners().length === 0 || root.waited(15000), run: () => {
            root.check(root.spinners().length === 0, "the spinner stops after a failure");
        } },

        // NM's own connectionFailed (a failed nmcli) ends it; another network's does not
        { name: "signal", wait: () => true, run: () => {
            root.reset();
            popout.connectTo(root.open);
            Nmcli.connectionFailed("SavedNet");
            root.check(popout.connectingToSsid === "OpenNet", "another network's failure leaves it connecting");
            Nmcli.connectionFailed("OpenNet");
            root.check(popout.connectingToSsid === "", "connectionFailed for it ends the connecting state");
        } },

        // A success ends it, as before
        { name: "success", wait: () => true, run: () => {
            root.reset();
            popout.connectTo(root.open);
            Nmcli.active = { ssid: "OpenNet" };
            root.check(popout.connectingToSsid === "", "a success ends the connecting state");
            Nmcli.active = null;
        } },

        // A WPA network without a saved profile: the password is asked for at once, and nothing is tried without it (the
        // trial connect left a profile without a password behind). That ends the spinner
        { name: "fresh", wait: () => true, run: () => {
            root.reset();
            const calls = Nmcli.calls.length;
            popout.connectTo(root.fresh);
            root.check(Nmcli.calls.length === calls, "a WPA network without a profile is not tried without a password");
            root.check(popout.connectingToSsid === "" && popState.currentName === "wirelesspassword"
                && popout.passwordNetwork?.ssid === "NewNet", "it asks for the password and ends the connecting state");
            root.check(root.mark.asks === 1, "once (asked " + root.mark.asks + ")");
        } },

        // An enterprise network without a profile is set up in another window: nothing connects, and nothing spins for it
        { name: "setup elsewhere", wait: () => true, run: () => {
            root.reset();
            Nmcli.savedSsids = ["SavedNet"];
            const calls = Nmcli.calls.length;
            popout.connectTo(root.corp);
            root.check(Nmcli.calls.length === calls && popout.connectingToSsid === "" && popState.currentName === "network",
                "an enterprise network that has to be set up first ends the connecting state, without a password question");
            Nmcli.savedSsids = ["SavedNet", "CorpNet"];
        } },

        // NM still connecting keeps the spinner after our own flag ended (a failure was reported); NM ending
        // the attempt stops it
        { name: "nm connecting", wait: () => true, run: () => {
            root.reset();
            popout.connectTo(root.saved);
            Nmcli.wirelessInterfaces = [{ device: "wl0", state: "connecting (configuring)", connection: "SavedNet" }];
            root.answer(root.failure(false));
            root.check(popout.connectingToSsid === "", "the flag ends on the failure");
        } },
        { name: "nm connecting spins", wait: () => root.spinners().length === 1 || root.waited(15000), run: () => {
            root.check(root.spinners().length === 1, "it spins on while NM says it is connecting");
            Nmcli.wirelessInterfaces = [{ device: "wl0", state: "disconnected", connection: "" }];
        } },
        { name: "nm gave up", wait: () => root.spinners().length === 0 || root.waited(15000), run: () => {
            root.check(root.spinners().length === 0, "it stops when NM stops connecting");
        } },

        // No answer at all: the popout's own timeout ends it
        { name: "timeout", wait: () => true, run: () => {
            root.reset();
            popout.connectTimeout = 300;
            popout.connectTo(root.saved);
        } },
        { name: "timed out", wait: () => popout.connectingToSsid === "" || root.waited(15000), run: () => {
            root.check(popout.connectingToSsid === "", "with no answer the timeout ends the connecting state");
            popout.connectTimeout = 30000;
        } },

        // An answer after the popout is gone (it unloads on close) throws nothing
        { name: "gone", wait: () => true, run: () => {
            root.mark.gone = popoutComp.createObject(win.contentItem);
            root.mark.gone.connectTo(root.saved);
            root.mark.call = root.lastCall();
            root.mark.gone.destroy();
        } },
        { name: "gone answered", wait: () => root.waited(200), run: () => {
            let threw = "";
            try {
                root.mark.call.callback(root.failure(true));
                root.mark.call.callback(root.failure(false));
            } catch (e) {
                threw = String(e);
            }
            root.check(threw === "", "an answer after the popout is gone throws nothing" + (threw ? ": " + threw : ""));
        } },

        // The spinner only while it can be seen
        { name: "hidden item", wait: () => true, run: () => {
            lone.visible = false;
            root.check(!lone.spinning, "a hidden indicator does not spin");
            lone.visible = true;
            root.check(lone.spinning, "it spins again when shown");
            win.visible = false;
            root.check(!lone.spinning, "an indicator in a hidden window does not spin");
            win.visible = true;
            root.check(lone.spinning, "it spins again when the window is shown");
        } }
    ]

    Timer {
        interval: 50
        repeat: true
        running: true
        onTriggered: {
            if (root.at >= root.steps.length) {
                stop();
                console.log("SPIN DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            const step = root.steps[root.at];
            if (Date.now() - root.since > 10000) {
                root.check(false, "step '" + step.name + "' never got ready");
                root.at = root.steps.length;
                return;
            }
            if (!step.wait())
                return;
            try {
                step.run();
            } catch (e) {
                root.check(false, "step '" + step.name + "' threw " + e);
            }
            root.at += 1;
            root.since = Date.now();
        }
    }
}
