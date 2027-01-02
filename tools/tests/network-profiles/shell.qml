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
    // NETWORK_PROFILES_ONLY: only the cases with this in their name (for working on one; the run does not pass then)
    readonly property string part: Quickshell.env("NETWORK_PROFILES_ONLY") ?? ""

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
    // One of two access points with one name: "AA" (ap() above) and "BB"
    function ap2(ssid: string, psk: string, bssid: string, signal: int): var {
        return { ssid: ssid, bssid: "02:00:00:00:00:" + bssid, psk: psk, signal: signal };
    }
    // The network's other access point is the stronger one now, and the one in use if the network is connected; the list
    // of networks is read again, as after a scan. `more` goes into the world with it
    function moveToOtherAp(more: var): void {
        const w = world();
        w.aps[0].signal = 20;
        w.bssid = w.aps[1].bssid;
        setWorld(Object.assign(w, more));
        Nmcli.getNetworks(() => {});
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
    // The commands that connect or end a connection, with their exit codes
    function connects(): var {
        return log().filter(l => l.args.some(a => ["up", "down", "connect", "disconnect"].includes(a))).map(l => `${l.args.join(" ")} = ${l.rc}`);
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

        // A saved profile can be bound to one access point (every profile the bar made was) or to one adapter. The copy that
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
        // (the answer comes when the page is gone: the warning that made is looked for in the log, by run.sh)
        ["IPv4, the page left while it is applied", Object.assign(campus(), { slow: 1 }), [...fromSaved("Campus"),
            [() => true, () => field("DNS servers").text = "192.0.2.99"],
            [() => page.hasChanges, () => {
                page.saveIpConfig();
                nexus.closeSubPage();
            }],
            [() => quiet() && !world().trying, () => onlyChanged("IPv4 settings are applied also when the page is left meanwhile", school, { "ipv4.dns": "192.0.2.99" })]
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
            [() => {
                mark.sawError = mark.sawError || passwordButton.hasError;
                return root.forSsid("Home").some(p => p["connection.uuid"] === world().active.wl0) && quiet();
            }, () => {
                check("a connection slower than the popout's patience is not deleted", forSsid("Home").length === 1, forSsid("Home"));
                check("and is not called failed while it still connects", !mark.sawError);
            }, "a network that takes 6 s connects"]
        ]],
        // (the usual way on a real router: a wrong password takes longer to be refused than a right one
        // to be taken)
        ["popout, slow and wrong", atHome("new-password"), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => asked() && quiet(), () => {
                setWorld(Object.assign(world(), { slow: 6 }));
                typePassword("wrong-password");
            }, "the popout asks for the password"],
            [() => log().some(l => l.args.includes("up") && l.args.includes("uuid") && l.rc !== 0) && quiet(), () => {
                unchanged("a wrong password that is refused only after 6 s keeps the saved profile");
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
                check("a refused password ends the wait for its connection", !Nmcli.pendingConnection, Nmcli.pendingConnection);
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
            [() => world().active.wl0 && quiet(), () => {
                check("the right one is saved, once", forSsid("NewNet").length === 1
                    && forSsid("NewNet")[0]["802-11-wireless-security.psk"] === "new-password", forSsid("NewNet"));
                check("in a profile that is bound to no access point", !forSsid("NewNet")[0]?.["802-11-wireless.bssid"], forSsid("NewNet"));
            }, "the right password connects"]
        ]],
        // A password is asked for before anything else happens: the connection there is stays until one is tried
        ["popout, new network while connected", {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24")],
            aps: [ap("Home", "home-password"), ap("NewNet", "new-password")],
            active: { wl0: home }
        }, [
            [() => quiet() && Nmcli.active?.ssid === "Home" && seen("NewNet"), () => popout.connectTo(seen("NewNet"))],
            [() => asked() && quiet(), () => check("the popout asks for a new network's password without ending the current connection",
                world().active.wl0 === home && !log().some(l => l.args.includes("down") || l.args.includes("disconnect")), log().map(l => l.args.join(" "))),
                "the popout asks for the password"]
        ]],

        // ---- a network with several access points under one name
        // Every profile a password typed in the bar made was bound to the access point that was clicked. nmcli's connect
        // by name takes the strongest access point first and then wants a profile that fits that one
        ["popout, saved for the weaker access point", {
            profiles: [Object.assign(wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), { "802-11-wireless.bssid": "02:00:00:00:00:AA" })],
            aps: [ap2("Home", "home-password", "AA", 40), ap2("Home", "home-password", "BB", 80)],
            active: {}
        }, [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => (world().active.wl0 || asked()) && quiet(), () => {
                check("a saved network connects with its own profile when another of its access points is the stronger one", world().active.wl0 === home && !asked(),
                    log().filter(l => l.args.includes("up") || l.args.includes("connect")).map(l => `${l.args.join(" ")} = ${l.rc}`));
                unchanged("and no second profile is made for it");
            }, "the click ends"]
        ]],
        // The access point (or the adapter) it is bound to can be gone: the router was replaced, or this is a room where
        // only the other one is seen. The popout has no place to type a password for a saved network unasked
        ...[["802-11-wireless.bssid", "02:00:00:00:00:AA", "an access point"], ["connection.interface-name", "wl9", "an adapter"]].map(([key, value, what]) => [`popout, saved for ${what} that is gone`, {
            profiles: [Object.assign(wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), { [key]: value })],
            aps: [ap2("Home", "home-password", "BB", 80)],
            active: {}
        }, [
            [() => quiet() && seen("Home") && Nmcli.wirelessInterfaces.length > 0, () => popout.connectTo(seen("Home"))],
            [() => (world().active.wl0 || asked()) && quiet(), () => {
                check(`a saved network bound to ${what} that is gone connects`, world().active.wl0 === home, connects());
                onlyChanged("and is bound to none after it", home, { [key]: "" });
            }, "the click ends in a connection or a question"]
        ]]),
        ["popout, saved for an access point that is gone, and out of reach", {
            profiles: [Object.assign(wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), { "802-11-wireless.bssid": "02:00:00:00:00:AA" })],
            aps: [],
            active: {}
        }, [
            [() => quiet(), () => popout.connectTo({ ssid: "Home", bssid: "", security: "WPA2", isSecure: true })],
            [() => log().filter(l => l.args.includes("up")).length > 0 && !popout.connectingToSsid && quiet(), () => unchanged("a saved network that can't be reached at all keeps what it is bound to"), "the click ends"]
        ]],
        ["popout, two profiles, one for an access point that is gone", {
            profiles: [Object.assign(wifi(home, "Home", "Home", "old-password", "192.0.2.1/24"), { "802-11-wireless.bssid": "02:00:00:00:00:AA" }), wifi(other, "Home 1", "Home", "home-password", "192.0.2.3/24")],
            aps: [ap2("Home", "home-password", "BB", 80)],
            active: {}
        }, [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => (world().active.wl0 || asked()) && quiet(), () => {
                check("of two profiles for a network, the one that can connect does when the other is bound to what is gone", world().active.wl0 === other, connects());
                unchanged("and the bound one stays as it is");
            }, "the click ends in a connection or a question"]
        ]],
        // The saved list isn't read again by itself when a profile goes elsewhere (nmtui, nmcli)
        ["popout, the profile was deleted elsewhere", {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), wifi(other, "OtherNet", "OtherNet", "other-password", "192.0.2.3/24")],
            aps: [ap("Home", "home-password"), ap("OtherNet", "other-password")],
            active: { wl0: other }
        }, [
            [() => quiet() && seen("Home") && Nmcli.hasSavedProfile("Home") && Nmcli.active?.ssid === "OtherNet", () => {
                setWorld(Object.assign(world(), { profiles: world().profiles.filter(p => p["connection.uuid"] !== home) }));
                popout.connectTo(seen("Home"));
            }],
            [() => asked() && quiet(), () => {
                check("a network whose profile was deleted outside the shell is asked for its password, and the current connection stays", world().active.wl0 === other, connects());
                check("and no profile without a password is made for it", forSsid("Home").length === 0, forSsid("Home"));
            }, "the popout asks for the password"]
        ]],
        // Nothing but nmcli's own end is an answer: with many profiles to read and several tries, a check of the shell's own
        // after 4 s said "timeout" in between, and dropped the tries that were left
        ["a saved network out of reach, many profiles", {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"),
                ...Array.from({ length: 40 }, (_, i) => wifi(`00000000-0000-4000-8000-0000000001${String(i).padStart(2, "0")}`, `Net ${i}`, `Net ${i}`, "some-password", "192.0.2.9/24"))],
            aps: [],
            active: {},
            slow: 1
        }, [
            [() => quiet(), () => {
                mark.answers = [];
                NetworkConnection.handleConnect({ ssid: "Home", bssid: "", security: "WPA2", isSecure: true }, null, () => mark.answers.push("asked"), r => mark.answers.push(r.error));
                mark.at = Date.now();
            }],
            [() => Date.now() - mark.at > 7500 && quiet(), () => check("a connect that fails is answered once, by nmcli, after every try", mark.answers.length === 1
                && mark.answers[0].includes("could not be found") && log().filter(l => l.args.includes("up")).length === 3, { answers: mark.answers, connects: connects() }), "the tries end"]
        ]],
        // The popout gives up 10 s after the start if the list doesn't show the network as connected. It may have connected
        // just then, and the list be a moment behind
        ["popout, connected after more than 10 s", Object.assign(atHome("new-password"), { slow: 0, lag: 3 }), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => asked() && quiet(), () => {
                setWorld(Object.assign(world(), { slow: 11.3 }));
                typePassword("new-password");
                mark.at = Date.now();
            }, "the popout asks for the password"],
            [() => Date.now() - mark.at > 9000, () => {}],
            [() => {
                mark.sawError = mark.sawError || passwordButton.hasError;
                return Nmcli.active?.ssid === "Home" && quiet();
            }, () => check("a network that took more than 10 s is not called failed while the list is a moment behind", !mark.sawError), "the list shows the network as connected"]
        ]],
        // The list keeps one object for a network, for its strongest access point, and destroys it when another one
        // takes that place. That happens while an attempt runs
        ["popout, the list moves to another access point meanwhile", Object.assign(atHome("new-password"), {
            aps: [ap2("Home", "new-password", "AA", 80), ap2("Home", "new-password", "BB", 40)],
            slow: 3
        }), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => world().trying, () => moveToOtherAp({})],
            [() => asked(), () => {
                check("and names the network", texts(password).includes("Network: Home"), texts(password));
                setWorld(Object.assign(world(), { slow: 0 }));
                typePassword("new-password");
            }, "the popout asks for the password when the saved one is refused, also when the list has moved to another access point by then"],
            [() => world().active.wl0 && quiet(), () => check("and its Connect connects", forSsid("Home").length === 1 && forSsid("Home")[0]["connection.uuid"] === world().active.wl0, forSsid("Home")),
                "the right password connects"]
        ]],
        ["a network's page while the list moves to another access point", {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24")],
            aps: [ap2("Home", "home-password", "AA", 80), ap2("Home", "home-password", "BB", 40)],
            active: { wl0: home }
        }, [...fromActive("Home"),
            [() => true, () => {
                moveToOtherAp({});
                mark.at = Date.now();
            }],
            [() => Date.now() - mark.at > 1000 && quiet(), () => {
                check("the page of the connected network stays open when the list moves to another of its access points", page?.ssid === "Home" && nexus.subPageIdxStack.length === 2,
                    nexus.subPageIdxStack.length);
                field("DNS servers").text = "192.0.2.99";
            }],
            [() => page.hasChanges, () => page.saveIpConfig()],
            [() => quiet() && !page.savingIp && !world().trying, () => onlyChanged("and its IPv4 settings are applied", home, { "ipv4.dns": "192.0.2.99" })]
        ]],

        // ---- NetworkManager starts the saved profile again by itself (the stand-in's `auto`)
        // The profile with the outdated password is kept until another has worked, so NetworkManager tries it again after
        // each failure. A typed password started into that
        ["popout, the old profile starts again between two passwords", Object.assign(atHome("new-password"), { auto: 30 }), [
            [() => quiet() && seen("Home"), () => popout.connectTo(seen("Home"))],
            [() => asked() && quiet() && world().trying === home, () => typePassword("wrong-password"), "the popout asks for the password, and the old profile is started again"],
            [() => passwordButton.hasError && quiet() && world().trying === home, () => {
                unchanged("a wrong password keeps the saved profile, also while NetworkManager is starting it");
                typePassword("new-password");
            }, "the popout says that the password is wrong, and the old profile is started again"],
            [() => world().active.wl0 && quiet(), () => {
                const now = forSsid("Home");
                check("the right password, typed while the old profile is being started again, connects", now.length === 1
                    && now[0]["802-11-wireless-security.psk"] === "new-password" && world().active.wl0 === now[0]["connection.uuid"], now);
            }, "the right password connects"]
        ]],

        // And the saved password can be the right one: the start that was taken down for a mistyped one has to come back
        ...[["wrong", "a mistyped password"], ["left", "leaving the page"]].map(([how, what]) => [`Add network, ${how} while NetworkManager starts the good profile`, Object.assign(atHome("home-password"), { auto: 3 }), [
            [() => world().trying === home, () => open("add")],
            [() => field("Password") && world().trying === home, () => {
                if (how === "left")
                    setWorld(Object.assign(world(), { slow: 2 }));
                fillAdd("Home", "wrong-password");
                page.submit();
            }, "the page opens while the saved profile is being started"],
            [() => how === "left" ? world().trying && world().trying !== home : page.failed, () => nexus.closeSubPage(), "the attempt is that far"],
            [() => world().active.wl0 && quiet(), () => {
                check(`the saved network whose start was ended comes back after ${what}`, world().active.wl0 === home, connects());
                unchanged("and nothing else is left");
            }, "the saved network is connected again"]
        ]]),

        // ---- the list of networks in Nexus
        ["Nexus, a network that isn't saved", {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24")],
            aps: [ap("Home", "home-password"), ap("Later", "later-password")],
            active: { wl0: home }
        }, [
            [() => quiet() && Nmcli.active?.ssid === "Home" && seen("Later"), () => open("all")],
            [() => row("Later"), () => row("Later").clicked(null), "\"Later\" is in the networks"],
            [() => field("Password") && quiet(), () => {
                check("with the name filled in, and not as a hidden network", field("Network name (SSID)").text === "Later"
                    && find(page, i => i.keyToggle && i.text === "Hidden network")?.checked === false, field("Network name (SSID)").text);
                check("and the current connection is kept until a password is tried", world().active.wl0 === home
                    && !log().some(l => l.args.includes("down") || l.args.includes("disconnect")), log().map(l => l.args.join(" ")));
                field("Password").text = "wrong-password";
                page.submit();
            }, "a click on a network that isn't saved asks for its password"],
            [() => page.failed && quiet(), () => {
                unchanged("a wrong password there leaves no profile behind");
                field("Password").text = "later-password";
                page.submit();
            }, "the page says that it failed"],
            [() => nexus.subPageIdxStack.length === 1 && quiet(), () => {
                const made = forSsid("Later");
                check("the right one connects, and is saved once", made.length === 1 && world().active.wl0 === made[0]["connection.uuid"]
                    && made[0]["802-11-wireless-security.psk"] === "later-password" && made[0]["802-11-wireless.hidden"] === "no", made);
            }, "the page closes once connected"]
        ]],
        ["Nexus, a saved hidden network with an outdated password", {
            profiles: [Object.assign(wifi(home, "Home", "Home", "home-password", "192.0.2.1/24"), { "802-11-wireless.hidden": "yes" })],
            aps: [ap("Home", "new-password")],
            active: {}
        }, [
            [() => quiet() && seen("Home"), () => open("all")],
            [() => row("Home"), () => row("Home").clicked(null), "\"Home\" is in the networks"],
            [() => field("Password") && quiet(), () => {
                field("Password").text = "new-password";
                page.submit();
            }, "a click on a saved network whose password is refused asks for another"],
            [() => world().active.wl0 && quiet(), () => check("a saved hidden network stays a hidden one when it gets a new password", forSsid("Home").length === 1
                && forSsid("Home")[0]["802-11-wireless.hidden"] === "yes" && forSsid("Home")[0]["802-11-wireless-security.psk"] === "new-password", forSsid("Home")), "the right password connects"]
        ]],
        // The refusal takes a few seconds, and the person can be on another page by then
        ["Nexus, a saved password refused while another page is open", {
            profiles: [wifi(home, "Home", "Home", "home-password", "192.0.2.1/24")],
            aps: [ap("Home", "new-password")],
            active: {},
            slow: 2
        }, [
            [() => quiet() && seen("Home"), () => open("all")],
            [() => row("Home"), () => row("Home").clicked(null), "\"Home\" is in the networks"],
            [() => world().trying === home, () => open("add"), "its saved password is tried"],
            [() => field("Network name (SSID)"), () => field("Network name (SSID)").text = "Mine", "Add network opens by its own button"],
            [() => !world().trying && log().some(l => l.args.includes("up") && l.rc !== 0) && quiet(), () => check("the question for it doesn't open over the page that is open by then",
                nexus.subPageIdxStack.length === 2 && field("Network name (SSID)")?.text === "Mine" && nexus.addNetworkSsid === "",
                { stack: nexus.subPageIdxStack, name: field("Network name (SSID)")?.text, asks: nexus.addNetworkSsid }), "the saved password is refused"]
        ]],
        ["Nexus, a name with a space at its end", { profiles: [], aps: [ap("Cafe ", "cafe-password")], active: {} }, [
            [() => quiet() && seen("Cafe "), () => open("all")],
            [() => row("Cafe "), () => row("Cafe ").clicked(null), "\"Cafe \" is in the networks"],
            [() => field("Password") && quiet(), () => {
                field("Password").text = "cafe-password";
                page.submit();
            }, "a click asks for its password"],
            [() => (page?.failed || world().active.wl0) && quiet(), () => check("a network's name from the list is used as it is, a space at its end too", forSsid("Cafe ").length === 1
                && world().active.wl0 === forSsid("Cafe ")[0]["connection.uuid"], { profiles: world().profiles, connects: connects() }), "Connect ends"]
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
                console.log((root.part ? "PROFILES PART fails=" : "PROFILES DONE fails=") + root.fails);
                Qt.quit();
                return;
            }
            const [name, made, steps] = root.cases[root.caseAt];
            if (root.part && !name.includes(root.part)) {
                root.caseAt++;
                return;
            }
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
