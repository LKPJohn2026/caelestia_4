pragma Singleton
pragma ComponentBehavior: Bound
// caelestia4: Caelestia's own network service (upstream services/Nmcli.qml, vendored 21a75375), replacing the adapter
// over end-4's Network (2026-10-22). It runs the only `nmcli monitor`: end-4's Network must not be instantiated
// (LauncherSearch reads the SSID from here).

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n

Singleton {
    id: root

    property var deviceStatus: null
    property var wirelessInterfaces: []
    property var ethernetInterfaces: []
    property bool isConnected: false
    readonly property bool connecting: wirelessInterfaces.some(i => isConnectingState(i.state))
    property string activeInterface: ""
    property string activeConnection: ""
    property bool wifiEnabled: true
    readonly property bool scanning: rescanProc.running
    readonly property list<AccessPoint> networks: []
    readonly property AccessPoint active: networks.find(n => n.active) ?? null
    // caelestia4: the saved Wi-Fi profiles, [{uuid, name, ssid, keyMgmt, ifname, bssid, hidden}]. A network's name (SSID)
    // is not a profile: a profile can have another name, two can be for one network, and a VPN or a wired profile can be
    // named as a network is. So every change to a profile names it by its UUID. Set in one go at the end of a load
    // (loadSavedConnections), without the profiles of an attempt that is still running (tryProfile)
    property var savedProfiles: []
    property int savedLoads: 0
    property var attempts: []
    // The profile whose start by NetworkManager an attempt took down (tryProfile), until the attempts are over
    property string interrupted: ""
    // The profile the Wi-Fi device is connected with, as of the last `device status`
    readonly property string activeProfileUuid: wirelessInterfaces.find(i => isConnectedState(i.state))?.uuid ?? ""
    property var pendingConnection: null
    property var wirelessDeviceDetails: null
    property var ethernetDeviceDetails: null
    property string ethernetDataUsage: ""
    // Link speed of the active ethernet interface (from sysfs), e.g. "1 Gbps".
    property string ethernetSpeed: ""
    readonly property list<EthernetDevice> ethernetDevices: []
    readonly property EthernetDevice activeEthernet: ethernetDevices.find(d => d.connected) ?? null
    // True when at least one wired device has a carrier (cable plugged in).
    // nmcli reports "unavailable" for ethernet NICs with no link, so we treat
    // anything other than that as a usable connection.
    readonly property bool hasAvailableEthernet: ethernetDevices.some(d => d.state !== "unavailable")
    property list<var> activeProcesses: []

    readonly property alias immediateCheckTimer: immediateCheckTimer

    // Constants
    readonly property string deviceTypeWifi: "wifi"
    readonly property string deviceTypeEthernet: "ethernet"
    readonly property string connectionTypeWireless: "802-11-wireless"
    readonly property string nmcliCommandDevice: "device"
    readonly property string nmcliCommandConnection: "connection"
    readonly property string nmcliCommandWifi: "wifi"
    readonly property string nmcliCommandRadio: "radio"
    readonly property string deviceStatusFields: "DEVICE,TYPE,STATE,CONNECTION,CON-UUID"
    readonly property string connectionListFields: "UUID,TYPE,NAME"
    readonly property string wirelessSsidField: "802-11-wireless.ssid"
    readonly property string interfaceNameField: "connection.interface-name"
    readonly property string networkListFields: "SSID,SIGNAL,SECURITY"
    readonly property string networkDetailFields: "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY"
    readonly property string securityKeyMgmt: "802-11-wireless-security.key-mgmt"
    readonly property string securityPsk: "802-11-wireless-security.psk"
    readonly property string securityPskFlags: "802-11-wireless-security.psk-flags"
    readonly property string keyMgmtWpaPsk: "wpa-psk"
    readonly property string connectionParamType: "type"
    readonly property string connectionParamConName: "con-name"
    readonly property string connectionParamIfname: "ifname"
    readonly property string connectionParamSsid: "ssid"
    readonly property string connectionParamPassword: "password"
    readonly property string connectionParamBssid: "802-11-wireless.bssid"
    readonly property string connectionParamHidden: "802-11-wireless.hidden"

    signal connectionFailed(string ssid)

    function detectPasswordRequired(error: string): bool {
        if (!error || error.length === 0) {
            return false;
        }

        return (error.includes("Secrets were required") || error.includes("Secrets were required, but not provided") || error.includes("No secrets provided") || error.includes("802-11-wireless-security.psk") || error.includes("password for") || (error.includes("password") && !error.includes("Connection activated") && !error.includes("successfully")) || (error.includes("Secrets") && !error.includes("Connection activated") && !error.includes("successfully")) || (error.includes("802.11") && !error.includes("Connection activated") && !error.includes("successfully"))) && !error.includes("Connection activated") && !error.includes("successfully");
    }

    // caelestia4: one row of a terse table (-t or -g with several fields in a row). nmcli writes "\:" for a colon and "\\"
    // for a backslash inside a field; a plain split cut a name with a colon in two and left the backslashes doubled. Not
    // for the output of one profile (`connection show PROFILE`: a field per line, nothing escaped)
    function splitTerse(line: string): var {
        const fields = [""];
        for (let i = 0; i < line.length; i++) {
            if (line[i] === "\\" && i + 1 < line.length)
                fields[fields.length - 1] += line[++i];
            else if (line[i] === ":")
                fields.push("");
            else
                fields[fields.length - 1] += line[i];
        }
        return fields;
    }

    function parseNetworkOutput(output: string): list<var> {
        if (!output || output.length === 0) {
            return [];
        }

        const allNetworks = output.trim().split("\n").filter(line => line && line.length > 0).map(n => {
            const net = splitTerse(n);
            return {
                active: net[0] === "yes",
                strength: parseInt(net[1] || "0", 10) || 0,
                frequency: parseInt(net[2] || "0", 10) || 0,
                // (as it is, not trimmed: a saved profile is found by this very name)
                ssid: net[3] ?? "",
                bssid: (net[4] ?? "").trim(),
                security: (net[5] ?? "").trim()
            };
        }).filter(n => n.ssid && n.ssid.length > 0);

        return allNetworks;
    }

    function deduplicateNetworks(networks: list<var>): list<var> {
        if (!networks || networks.length === 0) {
            return [];
        }

        const networkMap = new Map();
        for (const network of networks) {
            const existing = networkMap.get(network.ssid);
            if (!existing) {
                networkMap.set(network.ssid, network);
            } else {
                if (network.active && !existing.active) {
                    networkMap.set(network.ssid, network);
                } else if (!network.active && !existing.active) {
                    if (network.strength > existing.strength) {
                        networkMap.set(network.ssid, network);
                    }
                }
            }
        }

        return Array.from(networkMap.values());
    }

    // caelestia4: only a command that connects, `connection up` and `device wifi connect`. Every command with "connection"
    // or "wifi" in it counted before, so a `connection show` that found nothing was taken for the failure of the connect
    // that was pending, and the password popout said that the password was wrong
    function startsConnection(command: list<string>): bool {
        if (!command || command.length < 3) {
            return false;
        }

        return (command[1] === root.nmcliCommandConnection && command[2] === "up") || (command[1] === root.nmcliCommandDevice && command[2] === root.nmcliCommandWifi && command[3] === "connect");
    }

    function parseDeviceStatusOutput(output: string, filterType: string): list<var> {
        if (!output || output.length === 0) {
            return [];
        }

        const interfaces = [];
        const lines = output.trim().split("\n");

        for (const line of lines) {
            const parts = splitTerse(line);
            if (parts.length >= 2) {
                const deviceType = parts[1];
                let shouldInclude = false;

                if (filterType === root.deviceTypeWifi && deviceType === root.deviceTypeWifi) {
                    shouldInclude = true;
                } else if (filterType === root.deviceTypeEthernet && deviceType === root.deviceTypeEthernet) {
                    shouldInclude = true;
                } else if (filterType === "both" && (deviceType === root.deviceTypeWifi || deviceType === root.deviceTypeEthernet)) {
                    shouldInclude = true;
                }

                if (shouldInclude) {
                    interfaces.push({
                        device: parts[0] || "",
                        type: parts[1] || "",
                        state: parts[2] || "",
                        connection: parts[3] || "",
                        uuid: parts[4] || ""
                    });
                }
            }
        }

        return interfaces;
    }

    function isConnectedState(state: string): bool {
        if (!state || state.length === 0) {
            return false;
        }

        return state === "100 (connected)" || state === "connected" || state.startsWith("connected");
    }

    function isConnectingState(state: string): bool {
        return !!state && state.startsWith("connecting");
    }

    function connectingSsid(): string {
        const iface = root.wirelessInterfaces.find(i => isConnectingState(i.state));
        return iface ? iface.connection : "";
    }

    function executeCommand(args: list<string>, callback: var): void {
        const proc = commandProc.createObject(root);
        proc.cmdArgs = ["nmcli", ...args];
        proc.callback = callback;

        activeProcesses.push(proc);

        proc.processFinished.connect(() => {
            const index = activeProcesses.indexOf(proc);
            if (index >= 0) {
                activeProcesses.splice(index, 1);
            }
        });

        Qt.callLater(() => {
            proc.exec(proc.cmdArgs);
        });
    }

    function getDeviceStatus(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            if (callback)
                callback(result.output);
        });
    }

    function getWirelessInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, root.deviceTypeWifi);
            root.wirelessInterfaces = interfaces;
            if (callback)
                callback(interfaces);
        });
    }

    function getEthernetInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, root.deviceTypeEthernet);
            const applyInterfaces = filtered => {
                const devices = filtered.map(iface => ({
                            interface: iface.device,
                            type: iface.type,
                            state: iface.state,
                            connection: iface.connection,
                            connected: isConnectedState(iface.state),
                            ipAddress: "",
                            gateway: "",
                            dns: [],
                            subnet: "",
                            macAddress: "",
                            speed: ""
                        }));

                root.ethernetInterfaces = filtered;
                syncEthernetDevices(devices);
                if (callback)
                    callback(filtered);
            };

            if (interfaces.length === 0) {
                applyInterfaces([]);
                return;
            }

            // NetworkManager reports container/VM veth pairs (Docker, Podman,
            // etc.) as type "ethernet" too, so they'd show up here like real
            // connections. A physical NIC always has
            // /sys/class/net/<iface>/device; veth/bridge/tun interfaces
            // never do, so that's how we tell them apart.
            const proc = physicalCheckProc.createObject(root);
            proc.callback = result => {
                if (!result.success) {
                    console.warn(lc, `Failed to classify ethernet interfaces (exited: ${result.exitCode}); keeping the unfiltered list.`);
                    applyInterfaces(interfaces);
                    return;
                }

                const physicalSet = result.output.trim().split("\n").filter(l => l.length > 0);
                const filtered = interfaces.filter(iface => physicalSet.includes(iface.device));

                applyInterfaces(filtered);
            };

            proc.exec(["sh", "-c", 'test -d /sys/class/net || exit 1; for i do [ -e "/sys/class/net/$i/device" ] && printf "%s\\n" "$i"; done; exit 0', "sh", ...interfaces.map(iface => iface.device)]);
        });
    }

    // Sync a list of ethernet devices to the existing device list. Same logic as getNetworks
    function syncEthernetDevices(devices: list<var>): void {
        const rDevices = root.ethernetDevices;

        const newMap = new Map();
        for (const d of devices)
            newMap.set(d.interface, d);

        for (let i = rDevices.length - 1; i >= 0; i--) {
            if (!newMap.has(rDevices[i].iface)) {
                const removed = rDevices.splice(i, 1)[0];
                removed.destroy();
            }
        }

        const existingMap = new Map();
        for (const rd of rDevices)
            existingMap.set(rd.iface, rd);

        for (const [iface, data] of newMap) {
            const match = existingMap.get(iface);
            if (match)
                match.lastIpcObject = data;
            else
                rDevices.push(ethComp.createObject(root, {
                    lastIpcObject: data
                }));
        }
    }

    function connectEthernet(connectionName: string, interfaceName: string, callback: var): void {
        if (connectionName && connectionName.length > 0) {
            executeCommand([root.nmcliCommandConnection, "up", connectionName], result => {
                if (result.success) {
                    Qt.callLater(() => {
                        getEthernetInterfaces(() => {});
                        if (interfaceName && interfaceName.length > 0) {
                            Qt.callLater(() => {
                                getEthernetDeviceDetails(interfaceName, () => {});
                            }, 1000);
                        }
                    }, 500);
                }
                if (callback)
                    callback(result);
            });
        } else if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "connect", interfaceName], result => {
                if (result.success) {
                    Qt.callLater(() => {
                        getEthernetInterfaces(() => {});
                        Qt.callLater(() => {
                            getEthernetDeviceDetails(interfaceName, () => {});
                        }, 1000);
                    }, 500);
                }
                if (callback)
                    callback(result);
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection name or interface specified",
                    exitCode: -1
                });
        }
    }

    function disconnectEthernet(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection name specified",
                    exitCode: -1
                });
            return;
        }

        executeCommand([root.nmcliCommandConnection, "down", connectionName], result => {
            if (result.success) {
                root.ethernetDeviceDetails = null;
                Qt.callLater(() => {
                    getEthernetInterfaces(() => {});
                }, 500);
            }
            if (callback)
                callback(result);
        });
    }

    function getAllInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, "both");
            if (callback)
                callback(interfaces);
        });
    }

    function isInterfaceConnected(interfaceName: string, callback: var): void {
        executeCommand([root.nmcliCommandDevice, "status"], result => {
            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const parts = line.split(/\s+/);
                if (parts.length >= 3 && parts[0] === interfaceName) {
                    const connected = isConnectedState(parts[2]);
                    if (callback)
                        callback(connected);
                    return;
                }
            }
            if (callback)
                callback(false);
        });
    }

    function connectToNetworkWithPasswordCheck(ssid: string, isSecure: bool, callback: var, bssid: string): void {
        if (isSecure) {
            connectWireless(ssid, "", bssid, result => {
                if (result.success) {
                    if (callback)
                        callback({
                            success: true,
                            usedSavedPassword: true,
                            output: result.output,
                            error: "",
                            exitCode: 0
                        });
                } else if (result.needsPassword) {
                    if (callback)
                        callback({
                            success: false,
                            needsPassword: true,
                            output: result.output,
                            error: result.error,
                            exitCode: result.exitCode
                        });
                } else {
                    if (callback)
                        callback(result);
                }
            });
        } else {
            connectWireless(ssid, "", bssid, callback);
        }
    }

    function connectToNetwork(ssid: string, password: string, bssid: string, callback: var): void {
        connectWireless(ssid, password, bssid, callback);
    }

    // caelestia4: what can keep a profile from connecting although its network is there, as nmcli's
    // `modify` takes it, [property, value, ...]: the one access point it is bound to (every profile a password typed in
    // the bar made was), and an adapter that is gone
    function bindings(profile: var): var {
        const out = profile.bssid ? [root.connectionParamBssid, profile.bssid] : [];
        if (profile.ifname && root.wirelessInterfaces.length > 0 && !root.wirelessInterfaces.some(i => i.device === profile.ifname))
            out.push(root.interfaceNameField, profile.ifname);
        return out;
    }

    // The same properties, emptied
    function freeing(bindings: var): var {
        return bindings.map((part, i) => i % 2 ? "" : part);
    }

    // caelestia4: `bssid` is what the list showed at the click, and is not used any more: nothing here binds a profile
    // to one access point, or picks one. A network can have several under one name, and NetworkManager takes the
    // best of them. nmcli's own end is the answer to `callback`, for a success too. A check of the shell's own 4 s after
    // the start answered before that, with a "timeout", whatever nmcli was still doing: the popout said that the
    // password was wrong and emptied its field, and the network connected a few seconds later
    function connectWireless(ssid: string, password: string, bssid: string, callback: var): void {
        if (callback) {
            root.pendingConnection = {
                ssid: ssid,
                callback: callback
            };
            immediateCheckTimer.checkCount = 0;
            immediateCheckTimer.start();
        }

        // caelestia4: a typed password is tried in a profile of its own (tryProfile). `device wifi connect SSID password
        // X` wrote X into the saved profile before trying it: a mistyped password cost the working one
        if (password && password.length > 0) {
            tryProfile(ssid, password, [], callback);
            return;
        }

        const con = root.nmcliCommandConnection;
        const mine = () => callback && root.pendingConnection && root.pendingConnection.callback === callback;
        // The answer to `callback`, and the end of the wait for it if that wait is still this attempt's
        const answer = result => {
            if (mine()) {
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
                root.pendingConnection = null;
            }
            if (callback)
                callback(result);
        };
        // caelestia4: a saved network connects by its profile, named by UUID. `device wifi connect SSID` picks the
        // strongest access point first and then looks for a profile that fits that one. A profile bound to another
        // access point of the same name didn't fit: nmcli made a second profile without a password, failed with it
        // and left it behind, and the saved, right password was asked for again. Only a network without a profile
        // still goes by its name (an open one).
        // A profile that fails for another reason than its password can be bound to what isn't there (bindings): then
        // another profile of the network has its turn, or without one the same profile, freed. It stays freed if it
        // connects like that, and gets its binding back if it doesn't. `freed` is that binding
        const go = (profile, left, freed) => executeCommand(profile ? [con, "up", "uuid", profile.uuid] : [root.nmcliCommandDevice, root.nmcliCommandWifi, "connect", ssid], result => {
            if (!result.success && !result.needsPassword && mine() && left > 0) {
                console.warn(lc, `Connection failed, retrying... (${left} left)`);
                const bound = profile && freed.length === 0 ? bindings(profile) : [];
                const other = bound.length > 0 ? root.savedProfiles.find(p => p.ssid === ssid && p.uuid !== profile.uuid && bindings(p).length === 0) : null;
                if (other)
                    go(other, left - 1, []);
                else if (bound.length > 0)
                    executeCommand([con, "modify", "uuid", profile.uuid, ...freeing(bound)], () => go(profile, left - 1, bound));
                else
                    Qt.callLater(() => go(profile, left - 1, freed));
                return;
            }
            if (!result.success && freed.length > 0)
                executeCommand([con, "modify", "uuid", profile.uuid, ...freed], () => answer(result));
            else
                answer(result);
        });
        go(profileFor(ssid), 2, []);
    }

    // caelestia4: one attempt to connect with what was typed (a password in the bar, Add network). The attempt is a
    // profile of its own, known by the UUID nmcli prints for it, so that a complete working profile exists at every
    // moment:
    //   - a saved profile for the same network with the same kind of security is copied (its address, DNS and the rest
    //     are kept) and the copy gets what was typed; without one, a new profile is added. One with another kind of
    //     security (enterprise, WPA3 only) is never copied or replaced: the new profile stays beside it
    //   - the copy is not bound to what the old one was bound to (bindings): a profile made for one router failed for ever
    //     after the router was replaced, with the right password, and never moved to a stronger access point of the
    //     same network
    //   - NetworkManager may be starting a profile of this network by itself at that moment: the saved one with the
    //     outdated password, which is kept and which it tries again after each failure, or the copy as it was before
    //     it got what was typed. That start is taken down first, which also keeps the saved one from starting again
    //     until it is asked to: if the attempt fails, it is (the saved password can be the right one, and the typed one
    //     a mistake).
    //     Starting the copy into such a handshake failed now and then: the right password, typed soon after a
    //     mistyped one, ended with "network could not be found"
    //   - the copy connects: the profile it was copied from is deleted, by its UUID
    //   - it fails, or the attempt was cancelled: the copy is deleted, by its UUID, and nothing else
    // Nothing is deleted by name, and nothing before the new profile has connected (that cost the working profile after
    // one mistyped password, and a VPN or wired profile that had the network's name). If the shell ends half way, one
    // profile too many is left, never one too few.
    // `settings` are further nmcli properties for the profile. Returns the attempt, for cancelAttempt
    function tryProfile(ssid: string, password: string, settings: var, callback: var): var {
        const attempt = {
            uuid: "",
            cancelled: false,
            over: false,
            callback: callback
        };
        const con = root.nmcliCommandConnection;
        const keyMgmt = password ? root.keyMgmtWpaPsk : "";
        // (psk-flags 0: the password is saved. An older version set 2, "ask each time", with auto-connect off)
        const typed = password ? [...settings, root.securityKeyMgmt, keyMgmt, root.securityPsk, password, root.securityPskFlags, "0"] : [...settings];
        const refused = result => Object.assign({}, result, {
                success: false
            });

        // The answer first, then the one profile that has to go (if any). The attempt counts as running until that is
        // done, so that no list in between shows its profile as a saved one
        const end = (result, dropUuid) => {
            attempt.over = true;
            // The wait for this attempt's connection (connectWireless) ends with it. An attempt that never got as far as
            // connecting (a password NetworkManager refuses at once) left it running: it answered a second time 4 s
            // later, and for the next attempt in its place
            if (callback && root.pendingConnection && root.pendingConnection.callback === callback) {
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
                root.pendingConnection = null;
            }
            try {
                if (attempt.callback)
                    attempt.callback(result);
            } catch (e) {
                // (its page may be gone by now; what follows has to be done all the same)
                console.warn(lc, "The caller of a connection attempt threw:", e);
            }
            const listAgain = () => {
                root.attempts = root.attempts.filter(a => a !== attempt);
                if (root.attempts.length === 0) {
                    // (not while something else connects, which this would end. Without waiting for it: nobody asked for
                    // this connection, and its failure is not the next attempt's)
                    if (!result.success && root.interrupted && !root.pendingConnection)
                        executeCommand(["-w", "0", con, "up", "uuid", root.interrupted], () => {});
                    root.interrupted = "";
                }
                loadSavedConnections(() => {});
            };
            if (dropUuid)
                executeCommand([con, "delete", "uuid", dropUuid], listAgain);
            else
                listAgain();
        };
        // The profiles for this network, as of the list the attempt started from
        let forNetwork = [];
        const activate = replacedUuid => getWirelessInterfaces(interfaces => {
                const inTheWay = interfaces.find(i => isConnectingState(i.state) && (i.uuid === attempt.uuid || forNetwork.includes(i.uuid)));
                const up = () => {
                    if (attempt.cancelled) {
                        end({
                            success: false,
                            output: "",
                            error: "Cancelled",
                            exitCode: -1
                        }, attempt.uuid);
                        return;
                    }
                    executeCommand([con, "up", "uuid", attempt.uuid], result => {
                        if (result.success && !attempt.cancelled)
                            end(result, replacedUuid);
                        else
                            end(refused(result), attempt.uuid);
                    });
                };
                if (inTheWay && inTheWay.uuid !== attempt.uuid)
                    root.interrupted = inTheWay.uuid;
                if (inTheWay)
                    executeCommand([con, "down", "uuid", inTheWay.uuid], up);
                else
                    up();
            });
        // nmcli's answer to `add` and to `clone` ends with the new profile's UUID in brackets
        const made = (result, next) => {
            const uuid = /\(([0-9a-f-]{36})\)[^()]*$/.exec((result.output || "").trim());
            attempt.uuid = result.success && uuid ? uuid[1] : "";
            if (result.success && !uuid)
                console.warn(lc, "No UUID in nmcli's answer; the profile it made is left as it is");
            if (attempt.uuid && !attempt.cancelled)
                next();
            else
                end(refused(result), attempt.uuid);
        };
        const start = secondTry => loadSavedConnections(profiles => {
                if (attempt.cancelled) {
                    end({
                        success: false,
                        output: "",
                        error: "Cancelled",
                        exitCode: -1
                    }, "");
                    return;
                }
                forNetwork = profiles.filter(p => p.ssid === ssid).map(p => p.uuid);
                const same = profiles.filter(p => p.ssid === ssid && p.keyMgmt === keyMgmt);
                const old = same.find(p => p.uuid === root.activeProfileUuid) ?? same.find(p => p.name === ssid) ?? same[0];
                if (!old) {
                    executeCommand([con, "add", root.connectionParamType, root.deviceTypeWifi, root.connectionParamConName, ssid, root.connectionParamIfname, "*", root.connectionParamSsid, ssid, ...typed], result => made(result, () => activate("")));
                    return;
                }
                const unbound = freeing(bindings(old));
                executeCommand([con, "clone", "uuid", old.uuid, old.name], result => {
                    // The profile went since the list was read (another attempt replaced it): once more, from the list
                    if (!result.success && !secondTry && !attempt.cancelled) {
                        start(true);
                        return;
                    }
                    made(result, () => executeCommand([con, "modify", "uuid", attempt.uuid, ...unbound, ...typed], modified => {
                            if (modified.success && !attempt.cancelled)
                                activate(old.uuid);
                            else
                                end(refused(modified), attempt.uuid);
                        }));
                });
            });

        root.attempts = [...root.attempts, attempt];
        start(false);
        return attempt;
    }

    // caelestia4: gives an attempt up (the page it was started on is left). Its own profile goes, and a connection on
    // its way ends with it; the caller hears nothing more
    function cancelAttempt(attempt: var): void {
        if (!attempt || attempt.over || attempt.cancelled)
            return;
        attempt.cancelled = true;
        attempt.callback = null;
        if (attempt.uuid)
            executeCommand([root.nmcliCommandConnection, "delete", "uuid", attempt.uuid], () => {});
    }

    // caelestia4: reads the saved Wi-Fi profiles into savedProfiles. Each load collects into a list of its own and sets
    // the property once, at its end (two loads at a time shared one queue and one half-filled list before), and only
    // the load that was started last sets it
    function loadSavedConnections(callback: var): void {
        const load = ++root.savedLoads;
        executeCommand(["-t", "-f", root.connectionListFields, root.nmcliCommandConnection, "show"], result => {
            const wifi = (result.success ? result.output : "").split("\n").filter(line => line.length > 0).map(line => splitTerse(line)).filter(fields => fields[1] === root.connectionTypeWireless);
            const found = [];
            const next = i => {
                if (i >= wifi.length) {
                    const saved = found.filter(p => !root.attempts.some(a => a.uuid === p.uuid));
                    if (load === root.savedLoads)
                        root.savedProfiles = saved;
                    if (callback)
                        callback(saved);
                    return;
                }
                executeCommand(["-t", "-f", `${root.wirelessSsidField},${root.securityKeyMgmt},${root.interfaceNameField},${root.connectionParamBssid},${root.connectionParamHidden}`, root.nmcliCommandConnection, "show", "uuid", wifi[i][0]], shown => {
                    // (a field per line, "name:value", the value as it is)
                    const value = key => (shown.output.split("\n").find(line => line.startsWith(key + ":")) ?? "").slice(key.length + 1);
                    const ssid = shown.success ? value(root.wirelessSsidField) : "";
                    if (ssid)
                        found.push({
                            uuid: wifi[i][0],
                            name: wifi[i][2] ?? "",
                            ssid: ssid,
                            keyMgmt: value(root.securityKeyMgmt).trim(),
                            ifname: value(root.interfaceNameField).trim(),
                            bssid: value(root.connectionParamBssid).trim(),
                            hidden: value(root.connectionParamHidden).trim() === "yes"
                        });
                    next(i + 1);
                });
            };
            next(0);
        });
    }

    function securityLabel(keyMgmt: string): string {
        switch ((keyMgmt || "").trim().toLowerCase()) {
        case "":
        case "none":
            return Tr.trCtx("Open", "wifi security type");
        case "sae":
            return "WPA3";
        case "wpa-psk":
            return "WPA2";
        case "wpa-eap":
        case "wpa-eap-suite-b-192":
            return Tr.tr("Enterprise");
        case "owe":
            return Tr.tr("Enhanced Open");
        case "ieee8021x":
            return "802.1X";
        default:
            return keyMgmt.trim();
        }
    }

    // caelestia4: the saved profile for a network: the connected one, else the one named as the network, else the first.
    // The name is compared as it is: "Home" is not "home", and a profile that is only named so is not for it
    function profileFor(ssid: string): var {
        if (!ssid || ssid.length === 0)
            return null;
        const same = root.savedProfiles.filter(p => p.ssid === ssid);
        return same.find(p => p.uuid === root.activeProfileUuid) ?? same.find(p => p.name === ssid) ?? same[0] ?? null;
    }

    // caelestia4: the UUID of the connected profile if it is for this network, else "". The list of networks can be
    // newer than `device status` for a moment after a switch: then the connected profile is still the last network's,
    // and must not be taken for this one's
    function activeProfileFor(ssid: string): string {
        const connected = root.savedProfiles.find(p => p.uuid === root.activeProfileUuid);
        return connected && connected.ssid === ssid ? connected.uuid : "";
    }

    // key-mgmt of the saved profile for a network, or "" if there is none (or none loaded yet)
    function savedSecurityFor(ssid: string): string {
        return profileFor(ssid)?.keyMgmt ?? "";
    }

    function hasSavedProfile(ssid: string): bool {
        if (!ssid || ssid.length === 0) {
            return false;
        }

        return root.active?.ssid === ssid || profileFor(ssid) !== null;
    }

    // Adds and connects to an SSID by name. When hidden is true the profile is
    // created with 802-11-wireless.hidden=yes so NetworkManager actively probes
    // for it. caelestia4: as an attempt of its own (tryProfile), which is returned
    function addHiddenNetwork(ssid: string, password: string, security: string, hidden: bool, callback: var): var {
        if (!ssid || ssid.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No SSID specified",
                    exitCode: -1
                });
            return null;
        }

        const isSecure = security && security !== "none";
        return tryProfile(ssid, isSecure ? password : "", [root.connectionParamHidden, hidden ? "yes" : "no"], callback);
    }

    // caelestia4: how nmcli is told which profile is meant: by its UUID (the Wi-Fi pages) or, for a text that is none, by
    // its name (the wired pages). Never the bare text, which nmcli takes for a UUID, a path or a name, whichever fits
    function profileRef(profile: string): var {
        return [/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(profile) ? "uuid" : "id", profile];
    }

    // Reads whether a saved connection auto-connects.
    function getAutoconnect(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback(true);
            return;
        }
        executeCommand(["-t", "-f", "connection.autoconnect", root.nmcliCommandConnection, "show", ...profileRef(connectionName)], result => {
            let auto = true;
            if (result.success) {
                const line = result.output.trim();
                const idx = line.indexOf(":");
                if (idx >= 0)
                    auto = line.slice(idx + 1).trim() !== "no";
            }
            if (callback)
                callback(auto);
        });
    }

    // Toggles auto-connect for a saved profile (a UUID, or a name). caelestia4: that and nothing else. Off used to empty
    // the saved password as well (psk "" with psk-flags 2, "ask each time"), which nothing gave back
    function setAutoconnect(connectionName: string, enabled: bool, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection specified",
                    exitCode: -1
                });
            return;
        }

        executeCommand([root.nmcliCommandConnection, "modify", ...profileRef(connectionName), "connection.autoconnect", enabled ? "yes" : "no"], result => {
            if (callback)
                callback(result);
        });
    }

    // caelestia4: deletes one saved profile, by its UUID. There is no forgetting by a network's name any more: that
    // deleted whatever had the name, whatever its letters' case, a VPN or a wired profile too, and left the network's
    // own profile when it was named otherwise
    function forgetProfile(uuid: string, callback: var): void {
        if (!uuid || uuid.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No profile specified",
                    exitCode: -1
                });
            return;
        }

        executeCommand([root.nmcliCommandConnection, "delete", "uuid", uuid], result => {
            loadSavedConnections(() => {});
            if (callback)
                callback(result);
        });
    }

    function disconnect(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "disconnect", interfaceName], result => {
                if (callback)
                    callback(result.success ? result.output : "");
            });
        } else {
            executeCommand([root.nmcliCommandDevice, "disconnect", root.deviceTypeWifi], result => {
                if (callback)
                    callback(result.success ? result.output : "");
            });
        }
    }

    function disconnectFromNetwork(): void {
        // caelestia4: the connected profile by its UUID. By the network's name it could end a VPN named so, or nothing
        if (root.activeProfileUuid) {
            executeCommand([root.nmcliCommandConnection, "down", "uuid", root.activeProfileUuid], result => {
                if (result.success) {
                    getNetworks(() => {});
                }
            });
        } else {
            executeCommand([root.nmcliCommandDevice, "disconnect", root.deviceTypeWifi], result => {
                if (result.success) {
                    getNetworks(() => {});
                }
            });
        }
    }

    function getDeviceDetails(interfaceName: string, callback: var): void {
        executeCommand([root.nmcliCommandDevice, "show", interfaceName], result => {
            if (callback)
                callback(result.output);
        });
    }

    function refreshStatus(callback: var): void {
        getDeviceStatus(output => {
            const lines = output.trim().split("\n");
            let connected = false;
            let activeIf = "";
            let activeConn = "";

            for (const line of lines) {
                const parts = splitTerse(line);
                if (parts.length >= 4) {
                    const state = parts[2] || "";
                    if (isConnectedState(state)) {
                        connected = true;
                        activeIf = parts[0] || "";
                        activeConn = parts[3] || "";
                        break;
                    }
                }
            }

            root.isConnected = connected;
            root.activeInterface = activeIf;
            root.activeConnection = activeConn;

            if (callback)
                callback({
                    connected,
                    interface: activeIf,
                    connection: activeConn
                });
        });
    }

    function bringInterfaceUp(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "connect", interfaceName], result => {
                if (callback) {
                    callback(result);
                }
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No interface specified",
                    exitCode: -1
                });
        }
    }

    function bringInterfaceDown(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "disconnect", interfaceName], result => {
                if (callback) {
                    callback(result);
                }
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No interface specified",
                    exitCode: -1
                });
        }
    }

    function scanWirelessNetworks(interfaceName: string, callback: var): void {
        let cmd = [root.nmcliCommandDevice, root.nmcliCommandWifi, "rescan"];
        if (interfaceName && interfaceName.length > 0) {
            cmd.push(root.connectionParamIfname, interfaceName);
        }
        executeCommand(cmd, result => {
            if (callback) {
                callback(result);
            }
        });
    }

    function rescanWifi(): void {
        rescanProc.running = true;
    }

    function enableWifi(enabled: bool, callback: var): void {
        const cmd = enabled ? "on" : "off";
        executeCommand([root.nmcliCommandRadio, root.nmcliCommandWifi, cmd], result => {
            if (result.success) {
                getWifiStatus(status => {
                    root.wifiEnabled = status;
                    if (callback)
                        callback(result);
                });
            } else {
                if (callback)
                    callback(result);
            }
        });
    }

    function toggleWifi(callback: var): void {
        const newState = !root.wifiEnabled;
        enableWifi(newState, callback);
    }

    function getWifiStatus(callback: var): void {
        executeCommand([root.nmcliCommandRadio, root.nmcliCommandWifi], result => {
            if (result.success) {
                const enabled = result.output.trim() === "enabled";
                root.wifiEnabled = enabled;
                if (callback)
                    callback(enabled);
            } else {
                if (callback)
                    callback(root.wifiEnabled);
            }
        });
    }

    function findNetwork(ssid: string): var {
        return networks.find(n => n.ssid === ssid) ?? null;
    }

    function getNetworks(callback: var): void {
        executeCommand(["-g", root.networkDetailFields, "d", "w"], result => {
            if (!result.success) {
                if (callback)
                    callback([]);
                return;
            }

            const allNetworks = parseNetworkOutput(result.output);
            const networks = deduplicateNetworks(allNetworks);
            const rNetworks = root.networks;

            const newMap = new Map();
            for (const n of networks)
                newMap.set(`${n.frequency}:${n.ssid}:${n.bssid}`, n);

            for (let i = rNetworks.length - 1; i >= 0; i--) {
                const rn = rNetworks[i];
                const key = `${rn.frequency}:${rn.ssid}:${rn.bssid}`;
                if (!newMap.has(key)) {
                    rNetworks.splice(i, 1);
                    rn.destroy();
                }
            }

            const existingMap = new Map();
            for (const rn of rNetworks)
                existingMap.set(`${rn.frequency}:${rn.ssid}:${rn.bssid}`, rn);

            for (const [key, network] of newMap) {
                const match = existingMap.get(key);
                if (match) {
                    match.lastIpcObject = network;
                } else {
                    rNetworks.push(apComp.createObject(root, {
                        lastIpcObject: network
                    }));
                }
            }

            if (callback)
                callback(root.networks);
            checkPendingConnection();
        });
    }

    function getWirelessSSIDs(interfaceName: string, callback: var): void {
        let cmd = ["-t", "-f", root.networkListFields, root.nmcliCommandDevice, root.nmcliCommandWifi, "list"];
        if (interfaceName && interfaceName.length > 0) {
            cmd.push(root.connectionParamIfname, interfaceName);
        }
        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback([]);
                return;
            }

            const ssids = [];
            const lines = result.output.trim().split("\n");
            const seenSSIDs = new Set();

            for (const line of lines) {
                if (!line || line.length === 0)
                    continue;

                const parts = splitTerse(line);
                if (parts.length >= 1) {
                    const ssid = parts[0].trim();
                    if (ssid && ssid.length > 0 && !seenSSIDs.has(ssid)) {
                        seenSSIDs.add(ssid);
                        const signalStr = parts.length >= 2 ? parts[1].trim() : "";
                        const signal = signalStr ? parseInt(signalStr, 10) : 0;
                        const security = parts.length >= 3 ? parts[2].trim() : "";
                        ssids.push({
                            ssid: ssid,
                            signal: signalStr,
                            signalValue: isNaN(signal) ? 0 : signal,
                            security: security
                        });
                    }
                }
            }

            ssids.sort((a, b) => {
                return b.signalValue - a.signalValue;
            });

            if (callback)
                callback(ssids);
        });
    }

    function handlePasswordRequired(proc: var, error: string, output: string, exitCode: int): bool {
        if (!proc || !error || error.length === 0) {
            return false;
        }

        if (!startsConnection(proc.cmdArgs) || !root.pendingConnection || !root.pendingConnection.callback) {
            return false;
        }

        const needsPassword = detectPasswordRequired(error);

        if (needsPassword && !proc.callbackCalled && root.pendingConnection) {
            immediateCheckTimer.stop();
            immediateCheckTimer.checkCount = 0;
            const pending = root.pendingConnection;
            root.pendingConnection = null;
            proc.callbackCalled = true;
            const result = {
                success: false,
                output: output || "",
                error: error,
                exitCode: exitCode,
                needsPassword: true
            };
            if (pending.callback) {
                pending.callback(result);
            }
            if (proc.callback && proc.callback !== pending.callback) {
                proc.callback(result);
            }
            return true;
        }

        return false;
    }

    function checkPendingConnection(): void {
        if (root.pendingConnection) {
            Qt.callLater(() => {
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;
                if (connected) {
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                    if (root.pendingConnection.callback) {
                        root.pendingConnection.callback({
                            success: true,
                            output: "Connected",
                            error: "",
                            exitCode: 0
                        });
                    }
                    root.pendingConnection = null;
                } else {
                    if (!immediateCheckTimer.running) {
                        immediateCheckTimer.start();
                    }
                }
            });
        }
    }

    function cidrToSubnetMask(cidr: string): string {
        const cidrNum = parseInt(cidr, 10);
        if (isNaN(cidrNum) || cidrNum < 0 || cidrNum > 32) {
            return "";
        }

        const mask = (0xffffffff << (32 - cidrNum)) >>> 0;
        const octet1 = (mask >>> 24) & 0xff;
        const octet2 = (mask >>> 16) & 0xff;
        const octet3 = (mask >>> 8) & 0xff;
        const octet4 = mask & 0xff;

        return `${octet1}.${octet2}.${octet3}.${octet4}`;
    }

    function getWirelessDeviceDetails(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            const activeInterface = root.wirelessInterfaces.find(iface => {
                return isConnectedState(iface.state);
            });
            if (activeInterface && activeInterface.device) {
                interfaceName = activeInterface.device;
            } else {
                if (callback)
                    callback(null);
                return;
            }
        }

        executeCommand(["device", "show", interfaceName], result => {
            if (!result.success || !result.output) {
                root.wirelessDeviceDetails = null;
                if (callback)
                    callback(null);
                return;
            }

            const details = parseDeviceDetails(result.output, false);
            root.wirelessDeviceDetails = details;
            if (callback)
                callback(details);
        });
    }

    // Reads the IPv4 configuration (method, address, gateway, DNS, autoconnect)
    // of a connection profile (a UUID, or a name: profileRef) for the detail pages.
    function getIpv4Config(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback(null);
            return;
        }

        executeCommand(["-t", "-f", "ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns,connection.autoconnect", root.nmcliCommandConnection, "show", ...profileRef(connectionName)], result => {
            if (!result.success) {
                if (callback)
                    callback(null);
                return;
            }

            const cfg = {
                method: "auto",
                address: "",
                gateway: "",
                dns: "",
                ignoreAutoDns: false,
                autoconnect: true
            };

            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const idx = line.indexOf(":");
                if (idx < 0)
                    continue;
                const key = line.slice(0, idx).trim();
                const value = line.slice(idx + 1).trim();

                if (key === "ipv4.ignore-auto-dns")
                    cfg.ignoreAutoDns = value === "yes";
                else if (key === "connection.autoconnect")
                    cfg.autoconnect = value !== "no";

                if (value === "" || value === "--")
                    continue;

                if (key === "ipv4.method")
                    cfg.method = value;
                else if (key === "ipv4.addresses")
                    cfg.address = value.split(",")[0].trim();
                else if (key === "ipv4.gateway")
                    cfg.gateway = value;
                else if (key === "ipv4.dns")
                    cfg.dns = value.replace(/;\s*$/, "").split(/[;,]/).map(d => d.trim()).filter(d => d.length > 0).join(", ");
            }

            // Distinguish "automatic + custom DNS only" from plain DHCP.
            if (cfg.method === "auto" && cfg.ignoreAutoDns)
                cfg.method = "auto-dns";

            if (callback)
                callback(cfg);
        });
    }

    // Writes an IPv4 configuration to a connection profile and reactivates it so
    // the change takes effect immediately.
    function setIpv4Config(connectionName: string, config: var, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection specified",
                    exitCode: -1
                });
            return;
        }

        const dnsList = (config.dns ?? "").split(",").map(d => d.trim()).filter(d => d.length > 0).join(" ");
        let cmd = [root.nmcliCommandConnection, "modify", ...profileRef(connectionName)];

        if (config.method === "manual") {
            cmd.push("ipv4.method", "manual");
            cmd.push("ipv4.addresses", config.address ?? "");
            cmd.push("ipv4.gateway", config.gateway ?? "");
            cmd.push("ipv4.dns", dnsList);
            cmd.push("ipv4.ignore-auto-dns", "yes");
        } else if (config.method === "auto-dns") {
            // DHCP addressing, custom DNS only.
            cmd.push("ipv4.method", "auto");
            cmd.push("ipv4.addresses", "");
            cmd.push("ipv4.gateway", "");
            cmd.push("ipv4.dns", dnsList);
            cmd.push("ipv4.ignore-auto-dns", "yes");
        } else {
            // Full DHCP: clear manual fields and re-enable auto DNS.
            cmd.push("ipv4.method", "auto");
            cmd.push("ipv4.addresses", "");
            cmd.push("ipv4.gateway", "");
            cmd.push("ipv4.dns", "");
            cmd.push("ipv4.ignore-auto-dns", "no");
        }

        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback(result);
                return;
            }
            // Reactivate so changes take effect immediately.
            executeCommand([root.nmcliCommandConnection, "up", ...profileRef(connectionName)], upResult => {
                Qt.callLater(() => {
                    refreshOnConnectionChange();
                });
                if (callback)
                    callback(upResult);
            });
        });
    }

    // Reads cumulative since-boot byte counters from sysfs for an interface and
    // returns a human-readable total via the callback.
    // Reads the negotiated link speed (Mbit/s) from sysfs and stores a
    // human-readable form in ethernetSpeed. nmcli `device show` doesn't expose
    // link speed, so sysfs is the root-free source.
    function getEthernetSpeed(interfaceName: string): void {
        if (!interfaceName || interfaceName.length === 0) {
            root.ethernetSpeed = "";
            return;
        }
        speedProc.command = ["sh", "-c", `cat /sys/class/net/${interfaceName}/speed 2>/dev/null`];
        speedProc.running = true;
    }

    function getEthernetDataUsage(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            if (callback)
                callback("");
            return;
        }
        dataUsageProc.iface = interfaceName;
        dataUsageProc.cb = callback;
        dataUsageProc.command = ["sh", "-c", `cat /sys/class/net/${interfaceName}/statistics/rx_bytes /sys/class/net/${interfaceName}/statistics/tx_bytes 2>/dev/null`];
        dataUsageProc.running = true;
    }

    function getEthernetDeviceDetails(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            const activeInterface = root.ethernetInterfaces.find(iface => {
                return isConnectedState(iface.state);
            });
            if (activeInterface && activeInterface.device) {
                interfaceName = activeInterface.device;
            } else {
                if (callback)
                    callback(null);
                return;
            }
        }

        executeCommand(["device", "show", interfaceName], result => {
            if (!result.success || !result.output) {
                // Transient failure (e.g. nmcli busy during a toggle). Keep the
                // previous details so dependent UI (gateway, IP/DNS) doesn't
                // blink out and back.
                if (callback)
                    callback(root.ethernetDeviceDetails);
                return;
            }

            const details = parseDeviceDetails(result.output, true);
            root.ethernetDeviceDetails = details;
            if (callback)
                callback(details);
        });
    }

    function parseDeviceDetails(output: string, isEthernet: bool): var {
        const details = {
            ipAddress: "",
            gateway: "",
            dns: [],
            subnet: "",
            macAddress: "",
            speed: ""
        };

        if (!output || output.length === 0) {
            return details;
        }

        const lines = output.trim().split("\n");

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const parts = line.split(":");
            if (parts.length >= 2) {
                const key = parts[0].trim();
                const value = parts.slice(1).join(":").trim();

                if (key.startsWith("IP4.ADDRESS")) {
                    const ipParts = value.split("/");
                    details.ipAddress = ipParts[0] || "";
                    if (ipParts[1]) {
                        details.subnet = cidrToSubnetMask(ipParts[1]);
                    } else {
                        details.subnet = "";
                    }
                } else if (key === "IP4.GATEWAY") {
                    if (value !== "--") {
                        details.gateway = value;
                    }
                } else if (key.startsWith("IP4.DNS")) {
                    if (value !== "--" && value.length > 0) {
                        details.dns.push(value);
                    }
                } else if (key === "GENERAL.HWADDR") {
                    details.macAddress = value;
                }
            }
        }

        return details;
    }

    function refreshOnConnectionChange(): void {
        getNetworks(networks => {
            const newActive = root.active;

            if (newActive && newActive.active) {
                // Give NetworkManager ~500 ms to settle before reading device details.
                // (Qt.callLater ignores extra arguments, so it cannot delay; use a Timer.)
                connectionDetailsTimer.checkActiveInterfaces = true;
                connectionDetailsTimer.restart();
            } else {
                root.wirelessDeviceDetails = null;
                root.ethernetDeviceDetails = null;
            }

            getWirelessInterfaces(() => {});
            getEthernetInterfaces(() => {
                if (root.activeEthernet && root.activeEthernet.connected) {
                    connectionDetailsTimer.ethernetIface = root.activeEthernet.iface;
                    connectionDetailsTimer.restart();
                }
            });
        });
    }

    Component.onCompleted: {
        getWifiStatus(() => {});
        getNetworks(() => {});
        getWirelessInterfaces(() => {}); // caelestia4: activeProfileUuid, before the first change nmcli reports
        loadSavedConnections(() => {});
        getEthernetInterfaces(() => {});

        Qt.callLater(() => {
            if (root.wirelessInterfaces.length > 0) {
                const activeWireless = root.wirelessInterfaces.find(iface => {
                    return isConnectedState(iface.state);
                });
                if (activeWireless && activeWireless.device) {
                    getWirelessDeviceDetails(activeWireless.device, () => {});
                }
            }

            if (root.ethernetInterfaces.length > 0) {
                const activeEthernet = root.ethernetInterfaces.find(iface => {
                    return isConnectedState(iface.state);
                });
                if (activeEthernet && activeEthernet.device) {
                    getEthernetDeviceDetails(activeEthernet.device, () => {});
                }
            }
        }, 2000);
    }

    Component {
        id: commandProc

        CommandProcess {}
    }

    Component {
        id: apComp

        AccessPoint {}
    }

    Component {
        id: ethComp

        EthernetDevice {}
    }

    Component {
        id: physicalCheckProc

        Process {
            id: proc

            property var callback: null

            stdout: StdioCollector {
                id: stdoutCollector
            }

            stderr: StdioCollector {
                id: stderrCollector
            }

            onExited: code => { // qmllint disable signal-handler-parameters
                Qt.callLater(() => {
                    const callback = proc.callback;
                    const result = {
                        success: code === 0,
                        output: stdoutCollector.text ?? "",
                        error: stderrCollector.text ?? "",
                        exitCode: code
                    };

                    proc.destroy();
                    callback?.(result);
                });
            }
        }
    }

    // Debounce for refreshOnConnectionChange(): bursts of connection changes collapse
    // into one device-details read 500 ms after the last one.
    Timer {
        id: connectionDetailsTimer

        property bool checkActiveInterfaces: false
        property string ethernetIface: ""

        interval: 500
        onTriggered: {
            const ethernetIfaces = [];
            if (checkActiveInterfaces) {
                const activeWireless = root.wirelessInterfaces.find(iface => root.isConnectedState(iface.state));
                if (activeWireless && activeWireless.device)
                    root.getWirelessDeviceDetails(activeWireless.device, () => {});

                const activeEth = root.ethernetInterfaces.find(iface => root.isConnectedState(iface.state));
                if (activeEth && activeEth.device)
                    ethernetIfaces.push(activeEth.device);
            }
            if (ethernetIface.length > 0 && ethernetIfaces.indexOf(ethernetIface) < 0)
                ethernetIfaces.push(ethernetIface);

            checkActiveInterfaces = false;
            ethernetIface = "";
            for (const iface of ethernetIfaces)
                root.getEthernetDeviceDetails(iface, () => {});
        }
    }

    Timer {
        id: immediateCheckTimer

        property int checkCount: 0

        interval: 500
        repeat: true
        triggeredOnStart: false

        onTriggered: {
            if (root.pendingConnection) {
                checkCount++;
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;

                if (connected) {
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                    if (root.pendingConnection.callback) {
                        root.pendingConnection.callback({
                            success: true,
                            output: "Connected",
                            error: "",
                            exitCode: 0
                        });
                    }
                    root.pendingConnection = null;
                } else {
                    for (let i = 0; i < root.activeProcesses.length; i++) {
                        const proc = root.activeProcesses[i];
                        if (proc && proc.stderr && proc.stderr.text) {
                            const error = proc.stderr.text.trim();
                            if (error && error.length > 0) {
                                if (root.startsConnection(proc.cmdArgs)) {
                                    const needsPassword = root.detectPasswordRequired(error);

                                    if (needsPassword && !proc.callbackCalled && root.pendingConnection && root.pendingConnection.callback) {
                                        immediateCheckTimer.stop();
                                        immediateCheckTimer.checkCount = 0;
                                        const pending = root.pendingConnection;
                                        root.pendingConnection = null;
                                        proc.callbackCalled = true;
                                        const result = {
                                            success: false,
                                            output: (proc.stdout && proc.stdout.text) ? proc.stdout.text : "",
                                            error: error,
                                            exitCode: -1,
                                            needsPassword: true
                                        };
                                        if (pending.callback) {
                                            pending.callback(result);
                                        }
                                        if (proc.callback && proc.callback !== pending.callback) {
                                            proc.callback(result);
                                        }
                                        return;
                                    }
                                }
                            }
                        }
                    }

                    if (checkCount >= 6) {
                        immediateCheckTimer.stop();
                        immediateCheckTimer.checkCount = 0;
                    }
                }
            } else {
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
            }
        }
    }

    Process {
        id: dataUsageProc

        property string iface
        property var cb

        stdout: StdioCollector {
            onStreamFinished: {
                const nums = text.trim().split("\n").map(n => parseInt(n.trim(), 10)).filter(n => !isNaN(n));
                if (nums.length < 2) {
                    if (dataUsageProc.cb)
                        dataUsageProc.cb("");
                    return;
                }
                const human = Units.formatBytes(nums[0] + nums[1]);
                root.ethernetDataUsage = human;
                if (dataUsageProc.cb)
                    dataUsageProc.cb(human);
            }
        }
    }

    Process {
        id: speedProc

        stdout: StdioCollector {
            onStreamFinished: {
                const mbit = parseInt(text.trim(), 10);
                // Disconnected/virtual interfaces report -1 or nothing.
                if (isNaN(mbit) || mbit <= 0) {
                    root.ethernetSpeed = "";
                } else if (mbit >= 1000) {
                    const gbps = mbit / 1000;
                    // TRANSLATORS: %1 = a number
                    root.ethernetSpeed = Tr.tr("%1 Gbps").arg(Number.isInteger(gbps) ? gbps : gbps.toFixed(1));
                } else {
                    // TRANSLATORS: %1 = a number
                    root.ethernetSpeed = Tr.tr("%1 Mbps").arg(mbit);
                }
            }
        }
    }

    Process {
        id: rescanProc

        command: ["nmcli", "dev", root.nmcliCommandWifi, "list", "--rescan", "yes"]
        onExited: root.getNetworks() // qmllint disable signal-handler-parameters
    }

    Process {
        id: monitorProc

        running: true
        command: ["nmcli", "monitor"]
        environment: ({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8",
                LANGUAGE: "C.UTF-8"
            })
        stdout: SplitParser {
            // caelestia4: one connection change prints several monitor lines within a second, and each refresh
            // runs about four nmcli/sh processes; refresh on the first line, then at most once per 400 ms
            onRead: {
                if (monitorThrottle.running) {
                    monitorThrottle.pending = true;
                } else {
                    root.refreshOnConnectionChange();
                    monitorThrottle.start();
                }
            }
        }
        onExited: monitorRestartTimer.start() // qmllint disable signal-handler-parameters
    }

    Timer {
        id: monitorThrottle

        property bool pending: false

        interval: 400
        onTriggered: {
            if (!pending)
                return;
            pending = false;
            root.refreshOnConnectionChange();
            start();
        }
    }

    Timer {
        id: monitorRestartTimer

        interval: 2000
        onTriggered: {
            monitorProc.running = true;
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.nmcli"
        defaultLogLevel: LoggingCategory.Info
    }

    component CommandProcess: Process {
        id: proc

        property var callback: null
        property list<string> cmdArgs: []
        property bool callbackCalled: false
        property int exitCode: 0

        signal processFinished

        environment: ({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8",
                LANGUAGE: "C.UTF-8"
            })

        stdout: StdioCollector {
            id: stdoutCollector
        }

        stderr: StdioCollector {
            id: stderrCollector

            onStreamFinished: {
                const error = text.trim();
                if (error && error.length > 0) {
                    const output = (stdoutCollector && stdoutCollector.text) ? stdoutCollector.text : "";
                    root.handlePasswordRequired(proc, error, output, -1);
                }
            }
        }

        onExited: code => { // qmllint disable signal-handler-parameters
            exitCode = code;

            Qt.callLater(() => {
                // caelestia4: parented to this singleton, so it lives until destroyed. Clean up
                // before the callback, so a throwing callback cannot leak it (upstream 6e6577dd)
                processFinished();
                proc.destroy();

                if (callbackCalled || !proc.callback)
                    return;

                const output = (stdoutCollector && stdoutCollector.text) ? stdoutCollector.text : "";
                const error = (stderrCollector && stderrCollector.text) ? stderrCollector.text : "";
                const success = exitCode === 0;
                const cmdIsConnection = startsConnection(proc.cmdArgs);

                if (root.handlePasswordRequired(proc, error, output, exitCode))
                    return;

                const needsPassword = cmdIsConnection && root.detectPasswordRequired(error);

                if (!success && cmdIsConnection && root.pendingConnection) {
                    const failedSsid = root.pendingConnection.ssid;
                    root.connectionFailed(failedSsid);
                }

                callbackCalled = true;
                callback({
                    success: success,
                    output: output,
                    error: error,
                    exitCode: proc.exitCode,
                    needsPassword: needsPassword || false
                });
            });
        }
    }

    component AccessPoint: QtObject {
        required property var lastIpcObject
        readonly property string ssid: lastIpcObject.ssid
        readonly property string bssid: lastIpcObject.bssid
        readonly property int strength: lastIpcObject.strength
        readonly property int frequency: lastIpcObject.frequency
        readonly property bool active: lastIpcObject.active
        readonly property string security: lastIpcObject.security
        readonly property bool isSecure: security.length > 0
    }

    component EthernetDevice: QtObject {
        required property var lastIpcObject
        readonly property string iface: lastIpcObject.interface
        readonly property string type: lastIpcObject.type
        readonly property string state: lastIpcObject.state
        readonly property string connection: lastIpcObject.connection
        readonly property bool connected: lastIpcObject.connected
        readonly property string ipAddress: lastIpcObject.ipAddress ?? ""
        readonly property string gateway: lastIpcObject.gateway ?? ""
        readonly property var dns: lastIpcObject.dns ?? []
        readonly property string subnet: lastIpcObject.subnet ?? ""
        readonly property string macAddress: lastIpcObject.macAddress ?? ""
        readonly property string speed: lastIpcObject.speed ?? ""
    }
}
