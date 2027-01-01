pragma ComponentBehavior: Bound

// caelestia4: see run.sh. The real Nmcli, NetworkConnection, Nexus pages (in the real StackPage) and bar popouts over the
// stand-in nmcli, pressed as a person would. Each case starts from a made-up set of saved profiles, and what is checked is
// what the set is after it. A wait that isn't met in time fails its case, and the next one starts
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.caelestia.adapters
import qs.modules.caelestia.bar.popouts as Popouts
import qs.modules.caelestia.nexus
import qs.modules.caelestia.nexus.common
import qs.modules.caelestia.nexus.pages.network
import qs.modules.caelestia.utils

ShellRoot {
    id: root

    property int fails: 0
    property int caseAt: -1
    property int stepAt: 0
    property real since: Date.now()
    property real busyAt: Date.now()
    property var before: []
    property var mark: ({})
    readonly property var page: stack.currentItem

    // ---- made-up profiles
    readonly property string home: "00000000-0000-4000-8000-000000000001"
    readonly property string school: "00000000-0000-4000-8000-000000000002"
    readonly property string other: "00000000-0000-4000-8000-000000000003"
    readonly property string vpn: "00000000-0000-4000-8000-000000000004"
    readonly property string wired: "00000000-0000-4000-8000-000000000005"

    function profile(uuid: string, name: string, type: string, address: string, more: var): var {
        return Object.assign({
            "connection.uuid": uuid,
            "connection.id": name,
            "connection.type": type,
            "connection.autoconnect": "yes",
            "ipv4.method": "manual",
            "ipv4.addresses": address,
            "ipv4.gateway": "",
            "ipv4.dns": "192.0.2.53",
            "ipv4.ignore-auto-dns": "yes"
        }, more);
    }
    function wifi(uuid: string, name: string, ssid: string, psk: string, address: string): var {
        return profile(uuid, name, "802-11-wireless", address, {
            "802-11-wireless.ssid": ssid,
            "802-11-wireless-security.key-mgmt": "wpa-psk",
            "802-11-wireless-security.psk": psk,
            "802-11-wireless-security.psk-flags": "0"
        });
    }
    function ap(ssid: string, psk: string): var {
        return { ssid: ssid, bssid: "02:00:00:00:00:AA", psk: psk };
    }
    // The network "Campus" is saved as "School"; three other profiles are named "Campus", and come first
    function campus(): var {
        return {
            profiles: [
                profile(vpn, "Campus", "vpn", "192.0.2.4/32", {}),
                profile(wired, "Campus", "802-3-ethernet", "192.0.2.5/24", {}),
                wifi(other, "Campus", "OtherNet", "other-password", "192.0.2.3/24"),
                wifi(school, "School", "Campus", "campus-password", "192.0.2.2/24")
            ],
            aps: [ap("Campus", "campus-password")],
            active: { wl0: school, tun0: vpn }
        };
    }
    // "Home" is saved with the password "home-password"; `psk` is the one the router wants now
    function atHome(psk: string): var {
        return {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), profile(vpn, "Work VPN", "vpn", "192.0.2.4/32", {})],
            aps: [ap("Home", psk)],
            active: {}
        };
    }

    // ---- the stand-in's files
    FileView {
        id: worldFile

        path: Quickshell.env("C4_NM") + "/world.json"
        blockLoading: true
        blockWrites: true
    }
    FileView {
        id: logFile

        path: Quickshell.env("C4_NM") + "/log"
        blockLoading: true
        blockWrites: true
    }
    function world(): var {
        worldFile.reload();
        worldFile.waitForJob();
        return JSON.parse(worldFile.text());
    }
    function setWorld(w: var): void {
        worldFile.setText(JSON.stringify(Object.assign({ trying: "", slow: 0 }, w)));
    }
    function log(): var {
        logFile.reload();
        logFile.waitForJob();
        return logFile.text().split("\n").filter(l => l).map(l => JSON.parse(l));
    }
    // A set of profiles as text, the same for the same profiles in any order
    function told(profiles: var): string {
        return JSON.stringify(profiles.map(p => Object.keys(p).sort().map(k => `${k}=${p[k]}`)).map(p => p.join(" ")).sort());
    }
    function names(profiles: var): string {
        return profiles.map(p => `${p["connection.id"]}/${p["connection.type"]}`).join(", ") || "nothing";
    }
    function unchanged(what: string): void {
        const now = world().profiles;
        check(what, told(now) === told(before), { was: names(before), now: names(now), all: now });
    }
    // Every profile is as it was but those in `gone`, which aren't there
    function onlyGone(what: string, gone: var): void {
        const now = world().profiles;
        check(what, told(now) === told(before.filter(p => !gone.includes(p["connection.uuid"]))), { was: names(before), now: names(now) });
    }
    // Every profile is as it was but `uuid`, which differs in `props` only
    function onlyChanged(what: string, uuid: string, props: var): void {
        const now = world().profiles;
        check(what, told(now) === told(before.map(p => p["connection.uuid"] === uuid ? Object.assign({}, p, props) : p)),
            now.filter(p => !told(before).includes(told([p]).slice(2, -2))));
    }
    function forSsid(ssid: string): var {
        return world().profiles.filter(p => p["802-11-wireless.ssid"] === ssid);
    }
    // "Home" was there, as it was, after every command up to the first `up` that worked
    function heldUntilUp(): bool {
        for (const line of log()) {
            if (line.args.includes("up") && line.rc === 0)
                return true;
            if (!line.uuids.includes(home))
                return false;
        }
        return true;
    }

    // ---- the pages
    function check(what: string, ok: bool, more: var): void {
        console.log(ok ? "ok:" : "FAIL:", what, ok ? "" : `(${JSON.stringify(more ?? null)})`);
        if (!ok)
            fails++;
    }
    function all(item: var, test: var): var {
        let out = test(item) ? [item] : [];
        for (const child of item?.children ?? [])
            out = out.concat(all(child, test));
        return out;
    }
    function find(item: var, test: var): var {
        return all(item, test)[0] ?? null;
    }
    function texts(item: var): var {
        return all(item, i => typeof i.text === "string" && i.text !== "").map(i => i.text);
    }
    function button(text: string): var {
        return find(page, i => i.isRound !== undefined && i.stateLayer && texts(i).includes(text));
    }
    function field(placeholder: string): var {
        return find(page, i => i.placeholderText === placeholder && i.supportingText !== undefined);
    }
    // A network's row in the list shown: the one with `text` in it, alone or with more after it
    function row(text: string): var {
        return find(page, i => i.modelData !== undefined && i.manualPressOverride !== undefined
            && texts(i).some(t => t === text || t.startsWith(text + " ") || t.includes(`(${text})`)));
    }
    function open(name: string): void {
        nexus.openSubPage(name);
    }
    function fillAdd(ssid: string, password: string): void {
        field("Network name (SSID)").text = ssid;
        field("Password").text = password;
    }
    readonly property var passwordBox: find(password, i => i.objectName === "passwordContainer")
    readonly property var passwordButton: find(password, i => i.connecting !== undefined && i.hasError !== undefined)
    function typePassword(text: string): void {
        passwordBox.passwordBuffer = text;
        passwordButton.clicked();
    }
    function asked(): bool {
        return popState.currentName === "wirelesspassword" && popout.passwordNetwork !== null;
    }
    function quiet(): bool {
        return Date.now() - busyAt > 700;
    }
    function seen(ssid: string): var {
        return Nmcli.networks.find(n => n.ssid === ssid);
    }

    NexusState {
        id: nexus

        Component.onCompleted: currentPageIdx = PageRegistry.indexOf("network")
    }
    Popouts.PopoutState {
        id: popState

        currentName: "network"
        hasCurrent: true
    }

    component Blank: Item {
        property var nState
    }

    FloatingWindow {
        implicitWidth: 1400
        implicitHeight: 1400
        visible: true

        StackPage {
            id: stack

            width: 800
            height: 1400
            nState: nexus

            Component { Blank {} }
            Component { Blank {} }
            Component { AddNetworkPage {} }
            Component { NetworkDetailPage {} }
            Component { Blank {} }
            Component { AllNetworksPage {} }
            Component { SavedNetworksPage {} }
        }
        Popouts.Network {
            id: popout

            x: 800
            popouts: popState
        }
        Popouts.WirelessPassword {
            id: password

            x: 800
            y: 700
            popouts: popState
            network: popout.passwordNetwork
        }
    }

    // Opens the page of a saved network from "Saved networks", as far as its settings are read
    function fromSaved(text: string): var {
        return [
            [() => quiet(), () => open("saved")],
            [() => row(text), () => row(text).clicked(null), `"${text}" is in the saved networks`],
            [() => page.ipLoaded && quiet(), () => {}, `the page of "${text}" reads its profile`]
        ];
    }
    // And the connected one's from the list of networks
    function fromActive(ssid: string): var {
        return [
            [() => quiet() && Nmcli.active?.ssid === ssid, () => open("all")],
            [() => row(ssid), () => row(ssid).clicked(null), `"${ssid}" is in the networks`],
            [() => page.ipLoaded && quiet(), () => {}, `the page of "${ssid}" reads its profile`]
        ];
    }

    // [world, [[until, then, what is waited for]...]]
    readonly property var cases: [
        // ---- Add network
        ...["Home", "home", "Work VPN"].map(typed => [`typed "${typed}", nothing pressed`, atHome("home-password"), [
            [() => quiet(), () => open("add")],
            [() => field("Network name (SSID)"), () => {
                fillAdd(typed, "");
                nexus.closeSubPage();
            }],
            [() => quiet(), () => unchanged(`typing "${typed}" in Add network and leaving changes nothing`)]
        ]]),
        ["a new network, wrong password", {
            profiles: [profile(vpn, "Cafe", "vpn", "192.0.2.4/32", {})],
            aps: [ap("Cafe", "cafe-password")],
            active: {}
        }, [
            [() => quiet(), () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Cafe", "wrong-password");
                page.submit();
            }],
            [() => page.failed && quiet(), () => unchanged("a failed Connect in Add network leaves no profile of its own, and the VPN with the network's name")],
            [() => true, () => nexus.closeSubPage()],
            [() => quiet(), () => unchanged("nor does leaving the page after it delete that VPN")]
        ]],
        ["a new network, right password", {
            profiles: [profile(vpn, "Cafe", "vpn", "192.0.2.4/32", {})],
            aps: [ap("Cafe", "cafe-password")],
            active: {}
        }, [
            [() => quiet(), () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Cafe", "cafe-password");
                page.submit();
            }],
            [() => nexus.subPageIdxStack.length === 0 && quiet(), () => {
                const made = forSsid("Cafe");
                check("a new network is saved with its password and connected, and the VPN with its name stays", made.length === 1
                    && made[0]["802-11-wireless-security.psk"] === "cafe-password" && world().active.wl0 === made[0]["connection.uuid"]
                    && world().profiles.some(p => p["connection.uuid"] === vpn), world());
            }, "the page closes once connected"]
        ]],
        ["a saved network again, wrong password", atHome("home-password"), [
            [() => quiet(), () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Home", "wrong-password");
                page.submit();
            }],
            [() => page.failed && quiet(), () => {
                unchanged("a saved network added again with a wrong password keeps its working profile");
                check("which was there all the time", heldUntilUp(), log().map(l => l.args.join(" ")));
            }],
            [() => true, () => nexus.closeSubPage()],
            [() => quiet(), () => unchanged("also after the page is left")]
        ]],
        ["a saved network again, right password", atHome("new-password"), [
            [() => quiet(), () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Home", "new-password");
                page.submit();
            }],
            [() => nexus.subPageIdxStack.length === 0 && quiet(), () => {
                const now = forSsid("Home");
                check("a saved network added again with its new password is saved once, with that password", now.length === 1
                    && now[0]["802-11-wireless-security.psk"] === "new-password" && world().active.wl0 === now[0]["connection.uuid"], now);
                check("the old profile went only once the new one worked", heldUntilUp(), log().map(l => l.args.join(" ")));
                check("its own address is kept", now[0]?.["ipv4.addresses"] === "192.0.2.1/24" && now[0]?.["ipv4.method"] === "manual", now);
            }, "the page closes once connected"]
        ]],
        ["left while it connects", Object.assign(atHome("home-password"), { slow: 3 }), [
            [() => quiet(), () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Home", "home-password");
                page.submit();
            }],
            [() => world().trying, () => nexus.closeSubPage()],
            [() => quiet() && !world().trying, () => unchanged("leaving while it connects removes that attempt's profile only")]
        ]],

        // A saved profile can be bound to one access point (every profile the bar made is) or to one adapter. The copy that
        // Add network tries must not inherit a binding to what is gone, or the right password fails for ever
        ...[["802-11-wireless.bssid", "02:00:00:00:00:AA", "to a router that was replaced"], ["connection.interface-name", "wl9", "to an adapter that is gone"]].map(([key, value, what]) => [`a saved network bound ${what}`, {
            profiles: [Object.assign(wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), { [key]: value })],
            aps: [{ ssid: "Home", bssid: "02:00:00:00:00:BB", psk: "home-password" }],
            active: {}
        }, [
            [() => quiet() && Nmcli.wirelessInterfaces.length > 0, () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Home", "home-password");
                page.submit();
            }],
            [() => (page?.failed || nexus.subPageIdxStack.length === 0) && quiet(), () => {
                const now = forSsid("Home");
                check(`Add network connects to a saved network whose profile was bound ${what}`, now.length === 1 && world().active.wl0 === now[0]["connection.uuid"]
                    && !now[0][key] && now[0]["ipv4.addresses"] === "192.0.2.1/24", { now: now, failed: log().filter(l => l.rc).map(l => `${l.args.join(" ")} = ${l.rc}`) });
            }, "Connect ends"]
        ]]),
        ["a saved network bound to the adapter there is", {
            profiles: [Object.assign(wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), { "connection.interface-name": "wl0" })],
            aps: [ap("Home", "new-password")],
            active: {}
        }, [
            [() => quiet() && Nmcli.wirelessInterfaces.length > 0, () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Home", "new-password");
                page.submit();
            }],
            [() => nexus.subPageIdxStack.length === 0 && quiet(), () => check("a binding to an adapter that is there is kept", forSsid("Home").length === 1
                && forSsid("Home")[0]["connection.interface-name"] === "wl0" && forSsid("Home")[0]["802-11-wireless-security.psk"] === "new-password", forSsid("Home")), "the page closes once connected"]
        ]],
        // Enter in the password field starts Connect as the button does. A second Enter must not start a second attempt:
        // the page knows one, and the other would go on after the page is left
        ["Enter twice, then left while it connects", Object.assign(atHome("home-password"), { slow: 3 }), [
            [() => quiet(), () => open("add")],
            [() => field("Password"), () => {
                fillAdd("Home", "home-password");
                field("Password").accepted();
                field("Password").accepted();
                mark.at = Date.now();
            }],
            [() => world().trying && Date.now() - mark.at > 1000, () => nexus.closeSubPage(), "it connects"],
            [() => quiet() && !world().trying, () => unchanged("Enter twice starts one attempt, and leaving removes it")]
        ]],

        // ---- a saved network whose profile has another name
        ["forget", campus(), [...fromSaved("Campus"),
            [() => button("Forget"), () => button("Forget").clicked()],
            [() => quiet(), () => onlyGone("Forget on \"Campus\" removes its own profile, \"School\", and none named \"Campus\"", [school])]
        ]],
        ["forget, from the connected network", campus(), [...fromActive("Campus"),
            [() => button("Forget"), () => button("Forget").clicked()],
            [() => quiet(), () => onlyGone("and the same from the connected network's row", [school])]
        ]],
        ["disconnect", campus(), [...fromActive("Campus"),
            [() => button("Disconnect"), () => button("Disconnect").clicked()],
            [() => quiet(), () => {
                check("Disconnect ends the Wi-Fi connection, not the VPN with its name", !world().active.wl0 && world().active.tun0 === vpn, world().active);
                unchanged("and changes no profile");
            }]
        ]],
        ["IPv4", campus(), [...fromSaved("Campus"),
            [() => true, () => {
                check("the page shows that profile's own address", field("Address (CIDR)").text === "192.0.2.2/24", field("Address (CIDR)").text);
                field("DNS servers").text = "192.0.2.99";
            }],
            [() => page.hasChanges, () => page.saveIpConfig()],
            [() => quiet() && !page.savingIp, () => onlyChanged("IPv4 settings go to that profile only", school, { "ipv4.dns": "192.0.2.99" })]
        ]],
        ["connect automatically", campus(), [...fromSaved("Campus"),
            [() => find(page, i => i.keyToggle && i.text === "Connect automatically")?.enabled, () => {
                mark.toggle = find(page, i => i.keyToggle && i.text === "Connect automatically");
                mark.toggle.keyToggle();
            }],
            [() => quiet(), () => {
                onlyChanged("\"Connect automatically\" off changes that and nothing else: the password stays", school, { "connection.autoconnect": "no" });
                mark.toggle.keyToggle();
            }],
            [() => quiet(), () => unchanged("and on again, all is as before")]
        ]],
        // A password typed in the bar replaces the profile (a copy that worked, then the old one goes). A page that is open
        // on the old one has to follow, or its Forget deletes nothing and the switches write to nothing
        ["replaced while its page is open", atHome("new-password"), [...fromSaved("Home"),
            [() => true, () => NetworkConnection.connectWithPassword({ ssid: "Home", bssid: "" }, "new-password", () => {})],
            [() => world().active.wl0 && !world().profiles.some(p => p["connection.uuid"] === home) && quiet(), () => {
                check("the page follows the profile that replaced its own", page.uuid === world().active.wl0, page.uuid);
                button("Forget").clicked();
            }, "the new password replaces the profile"],
            [() => quiet(), () => onlyGone("and Forget removes the network, whose profile is another by now", [home])]
        ]],
        // The list of networks can be ahead of the device's state for a moment after a switch: a page opened from the
        // new network's row then finds the last network's profile connected
        ["a row newer than the device's state", {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), wifi(other, "Elsewhere", "OtherNet", "other-password", "192.0.2.3/24"),
                profile(vpn, "OtherNet", "vpn", "192.0.2.4/32", {})],
            aps: [ap("Home", "home-password"), ap("OtherNet", "other-password")],
            active: { wl0: home }
        }, [
            [() => quiet() && Nmcli.active?.ssid === "Home" && world().active.wl0 === home, () => {
                nexus.selectedNetworkSsid = "OtherNet";
                nexus.networkDetailsFromSaved = false;
                open("detail");
            }],
            [() => page.ssid === "OtherNet" && quiet(), () => {
                check("a network's page shows no Forget while another network's profile is the connected one", button("Forget")?.visible === false, button("Forget")?.visible);
                button("Forget").clicked();
            }, "the page of \"OtherNet\" opens"],
            [() => quiet(), () => unchanged("and forgets nothing: not the connected profile, not a VPN with the network's name")]
        ]],
        ["two profiles for one network", {
            profiles: [wifi(other, "Campus", "Campus", "campus-password", "192.0.2.3/24"), wifi(school, "School", "Campus", "campus-password", "192.0.2.2/24")],
            aps: [],
            active: {}
        }, [...fromSaved("School"),
            [() => button("Forget"), () => button("Forget").clicked()],
            [() => quiet(), () => onlyGone("of two profiles for one network, Forget removes the one that was picked", [school])]
        ]],
        ["only a name", {
            profiles: [profile(vpn, "Campus", "vpn", "192.0.2.4/32", {})],
            aps: [ap("Campus", "campus-password")],
            active: {}
        }, [
            [() => quiet() && seen("Campus"), () => check("a VPN's name doesn't make a network a saved one", !Nmcli.hasSavedProfile("Campus"))]
        ]],
        ["colons and backslashes", {
            profiles: [wifi(other, "Lounge", "Lounge", "lounge-password", "192.0.2.3/24"), wifi(school, "Lounge: A\\B", "Cafe: Bar\\1", "cafe-password", "192.0.2.2/24")],
            aps: [ap("Cafe: Bar\\1", "cafe-password"), ap("ends in \\", "")],
            active: {}
        }, [
            [() => quiet() && Nmcli.networks.length === 2, () => check("a network's name with a colon or a backslash is read as it is", seen("Cafe: Bar\\1") && seen("ends in \\"), Nmcli.networks.map(n => n.ssid))],
            ...fromSaved("Cafe: Bar\\1"),
            [() => button("Forget"), () => button("Forget").clicked()],
            [() => quiet(), () => onlyGone("and its profile, with such a name too, is the one forgotten", [school])]
        ]],

        // ---- the bar's password popout
        ["popout, saved network", atHome("new-password"), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => asked() && quiet(), () => {
                unchanged("a saved password the router refuses stays saved while another is asked for");
                typePassword("wrong-password");
            }, "the popout asks for the password"],
            [() => passwordButton.hasError && quiet(), () => {
                unchanged("a wrong password typed in the bar keeps the saved profile");
                check("which was there all the time", heldUntilUp(), log().map(l => l.args.join(" ")));
                typePassword("new-password");
            }, "the popout says that the password is wrong"],
            [() => world().active.wl0 && quiet(), () => {
                const now = forSsid("Home");
                check("the right one is saved in its place, with the network's own address", now.length === 1 && now[0]["802-11-wireless-security.psk"] === "new-password"
                    && now[0]["ipv4.addresses"] === "192.0.2.1/24" && world().active.wl0 === now[0]["connection.uuid"], now);
            }, "the right password connects"]
        ]],
        ["popout, slow network", atHome("new-password"), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => asked() && quiet(), () => {
                setWorld(Object.assign(world(), { slow: 6 }));
                typePassword("new-password");
            }, "the popout asks for the password"],
            [() => root.forSsid("Home").some(p => p["connection.uuid"] === world().active.wl0) && quiet(), () => {
                check("a connection slower than the popout's patience is not deleted", forSsid("Home").length === 1, forSsid("Home"));
            }, "a network that takes 6 s connects"]
        ]],
        // (the usual way on a real router: a wrong password takes longer to be refused than the 4 s the popout waits, so
        // the popout hears of a timeout first, by connectionFailed)
        ["popout, slow and wrong", atHome("new-password"), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => asked() && quiet(), () => {
                setWorld(Object.assign(world(), { slow: 6 }));
                typePassword("wrong-password");
            }, "the popout asks for the password"],
            [() => log().some(l => l.args.includes("up") && l.args.includes("uuid") && l.rc !== 0) && quiet(), () => {
                unchanged("a wrong password that is refused only after the popout gave up keeps the saved profile");
            }, "the slow attempt fails"]
        ]],
        // A password NetworkManager refuses at once (under 8 characters) never gets as far as connecting. The attempt is
        // over then, and nothing may answer for it again 4 s later and empty what is typed by then
        ["popout, a password that is too short", atHome("new-password"), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => asked() && quiet(), () => {
                typePassword("short");
                mark.at = Date.now();
            }, "the popout asks for the password"],
            [() => passwordButton.hasError && !passwordButton.connecting, () => {
                check("a refused password ends the wait for its connection", !Nmcli.pendingConnection && !Nmcli.connectionCheckTimer.running, Nmcli.pendingConnection);
                passwordBox.passwordBuffer = "new-pass";
            }, "the popout says that the password is wrong"],
            [() => Date.now() - mark.at > 5000, () => {
                check("what is typed after a refused password stays", passwordBox.passwordBuffer === "new-pass", passwordBox.passwordBuffer);
                unchanged("and the saved profile too");
            }]
        ]],
        ["popout, new network", { profiles: [], aps: [ap("NewNet", "new-password")], active: {} }, [
            [() => quiet() && seen("NewNet"), () => popout.connectTo(seen("NewNet"))],
            [() => asked() && quiet(), () => {
                unchanged("nothing is saved for a new network before its password is known");
                typePassword("wrong-password");
            }, "the popout asks for the password"],
            [() => passwordButton.hasError && quiet(), () => {
                unchanged("nor after a wrong one");
                typePassword("new-password");
            }, "the popout says that the password is wrong"],
            [() => world().active.wl0 && quiet(), () => check("the right one is saved, once", forSsid("NewNet").length === 1
                && forSsid("NewNet")[0]["802-11-wireless-security.psk"] === "new-password", forSsid("NewNet")), "the right password connects"]
        ]],
        ["a password without the access point's address", atHome("home-password"), [
            [() => quiet(), () => {
                mark.result = null;
                NetworkConnection.connectWithPassword({ ssid: "Home", bssid: "" }, "wrong-password", r => mark.result = r);
            }],
            [() => mark.result && quiet(), () => unchanged("a wrong password isn't written over the saved one")]
        ]]
    ]

    function next(): void {
        // (the stand-in says so when it is asked for something it doesn't know: its answer is worth nothing then)
        const strange = caseAt < 0 ? [] : log().filter(l => l.UNKNOWN);
        if (strange.length > 0)
            check("the stand-in nmcli knows every command", false, strange);
        caseAt++;
        stepAt = -1;
        since = Date.now();
    }
    function start(made: var): void {
        nexus.subPageIdxStack = [];
        nexus.subPagesReset();
        popState.currentName = "network";
        popout.passwordNetwork = null;
        popout.showPasswordDialog = false;
        popout.connectingToSsid = "";
        mark = {};
        setWorld(made);
        logFile.setText("");
        before = made.profiles;
        Nmcli.loadSavedConnections(() => {});
        Nmcli.refreshOnConnectionChange();
        busyAt = Date.now();
    }

    Timer {
        interval: 30
        repeat: true
        running: true
        onTriggered: {
            if (Nmcli.activeProcesses.length > 0 || Nmcli.scanning)
                root.busyAt = Date.now();
            if (root.caseAt < 0) {
                root.next();
                return;
            }
            if (root.caseAt >= root.cases.length) {
                stop();
                console.log("PROFILES DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            const [name, made, steps] = root.cases[root.caseAt];
            if (root.stepAt < 0) {
                // Once the last case's commands are over, and the pending check that outlives them
                if ((root.quiet() && !Nmcli.pendingConnection) || Date.now() - root.since > 15000) {
                    root.start(made);
                    root.stepAt = 0;
                    root.since = Date.now();
                }
                return;
            }
            if (root.stepAt >= steps.length) {
                root.next();
                return;
            }
            const [until, then, what] = steps[root.stepAt];
            try {
                if (!until()) {
                    if (Date.now() - root.since > 12000) {
                        const w = root.world();
                        root.check(`${name}: ${what ?? "step " + root.stepAt}`, false, { profiles: root.names(w.profiles), active: w.active, commands: root.log().filter(l => l.args.some(a => ["add", "clone", "modify", "delete", "up", "down", "connect"].includes(a))).map(l => `${l.args.join(" ")} = ${l.rc}`) });
                        root.next();
                    }
                    return;
                }
                then();
            } catch (e) {
                root.check(`${name}: step ${root.stepAt}`, false, String(e));
                root.next();
                return;
            }
            root.stepAt++;
            root.since = Date.now();
            root.busyAt = Date.now(); // (a command starts in the next turn of the event loop)
        }
    }
}
