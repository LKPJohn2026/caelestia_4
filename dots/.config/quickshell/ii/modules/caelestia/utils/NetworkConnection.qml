pragma Singleton

import QtQuick
import Quickshell
import Caelestia.I18n
import qs.modules.caelestia.adapters

/**
 * NetworkConnection
 *
 * Centralized utility for network connection logic. Provides a single source of truth
 * for connecting to wireless networks, eliminating code duplication across
 * controlcenter components and bar popouts.
 *
 * Usage:
 * ```qml
 * import qs.utils
 *
 * // With Session object (controlcenter)
 * NetworkConnection.handleConnect(network, session);
 *
 * // Without Session object (bar popouts) - provide password dialog callback
 * NetworkConnection.handleConnect(network, null, (network) => {
 *     // Show password dialog
 *     root.passwordNetwork = network;
 *     root.showPasswordDialog = true;
 * });
 * ```
 */
QtObject {
    id: root

    /**
     * Handle network connection with automatic disconnection if needed.
     * If there's an active network different from the target, disconnects first,
     * then connects to the target network.
     *
     * @param network The network object to connect to (must have ssid property)
     * @param session Optional Session object (for controlcenter - must have network property with showPasswordDialog and pendingNetwork)
     * @param onPasswordNeeded Optional callback function(network) called when password is needed (for bar popouts)
     * @param onResult Optional callback function(result) with the outcome; may come more than once (the list shows the network as connected, then nmcli's own end)
     */
    function handleConnect(network, session, onPasswordNeeded, onResult): void {
        if (!network) {
            return;
        }
        network = root.held(network);

        // caelestia4: the saved list first. It isn't read again by itself when a profile is made or deleted elsewhere (the
        // editor, nmtui), and all that follows depends on it: one that was gone by now still counted as saved, so
        // that the current connection was ended for it and no password asked for
        Nmcli.loadSavedConnections(() => {
            // Before leaving the current network, which the setup may need. One made in the editor is what "connect again"
            // comes back with
            if (root.needsSetup(network)) {
                root.openEnterpriseSetup(network.ssid);
                if (onResult)
                    onResult(root.notTried(false));
                return;
            }

            // Not before a password that has yet to be asked for. The current connection was ended first, and then the
            // question came, or, where nobody could ask (the list in Nexus), nothing at all
            if (Nmcli.active && Nmcli.active.ssid !== network.ssid && !root.asksFirst(network)) {
                Nmcli.disconnectFromNetwork();
                Qt.callLater(() => {
                    root.connectToNetwork(network, session, onPasswordNeeded, onResult);
                });
            } else {
                root.connectToNetwork(network, session, onPasswordNeeded, onResult);
            }
        });
    }

    /**
     * Connect to a wireless network.
     * Handles both secured and open networks, checks for saved profiles,
     * and shows password dialog if needed. Goes by the saved list as it is: handleConnect reads it first.
     *
     * @param network The network object to connect to (must have ssid, isSecure, bssid properties)
     * @param session Optional Session object (for controlcenter - must have network property with showPasswordDialog and pendingNetwork)
     * @param onPasswordNeeded Optional callback function(network) called when password is needed (for bar popouts)
     * @param onResult Optional callback function(result) with the outcome, as in handleConnect
     */
    function connectToNetwork(network, session, onPasswordNeeded, onResult): void {
        if (!network) {
            return;
        }
        network = root.held(network);

        // caelestia4: nmcli can report the same need for a password twice (the pending check and the process's own end)
        let asked = false;
        const askPassword = () => {
            if (asked)
                return;
            asked = true;
            // Handle password dialog - use session if available, otherwise use callback
            if (session && session.network) {
                session.network.showPasswordDialog = true;
                session.network.pendingNetwork = network;
            } else if (onPasswordNeeded) {
                onPasswordNeeded(network);
            }
        };

        if (network.isSecure) {
            const hasSavedProfile = Nmcli.hasSavedProfile(network.ssid);

            if (hasSavedProfile) {
                // caelestia4: with a result callback, not null. A saved profile whose secret NM can't get (need-auth, then
                // failed (no-secrets): the shell is no secret agent) asks for the password, and the caller hears of a
                // failure, instead of nothing at all (the bar's spinner went on for hours)
                Nmcli.connectToNetwork(network.ssid, "", network.bssid, result => {
                    // caelestia4: only a WPA-PSK profile can be re-made from a password; for an EAP/SAE one (or one
                    // whose type isn't loaded yet) a second, WPA-PSK profile would be made, so those only hear of the
                    // failure
                    if (result && !result.success && result.needsPassword
                            && Nmcli.savedSecurityFor(network.ssid) === Nmcli.keyMgmtWpaPsk)
                        askPassword();
                    if (onResult)
                        onResult(result);
                });
            } else if (root.asksFirst(network)) {
                // caelestia4: a WPA network without a saved profile needs a password: ask at once. The trial connect
                // below leaves a profile without one behind, which then counted as saved
                askPassword();
                if (onResult)
                    onResult(root.notTried(true));
            } else {
                // Use password check with callback
                Nmcli.connectToNetworkWithPasswordCheck(network.ssid, network.isSecure, result => {
                    if (result.needsPassword) {
                        // Clear pending connection if exists
                        if (Nmcli.pendingConnection) {
                            Nmcli.immediateCheckTimer.stop();
                            Nmcli.immediateCheckTimer.checkCount = 0;
                            Nmcli.pendingConnection = null;
                        }

                        askPassword();
                    }
                    if (onResult)
                        onResult(result);
                }, network.bssid);
            }
        } else {
            Nmcli.connectToNetwork(network.ssid, "", network.bssid, onResult || null);
        }
    }

    // caelestia4: what is needed of a network, by value. The object in Nmcli's list is destroyed when the list moves to
    // another access point of the same name, which happens in the seconds an attempt takes: its name was undefined by
    // the time nmcli answered, so that the password was not asked for (the spinner stayed), or the question named an
    // "Unknown network" and its Connect did nothing
    function held(network): var {
        return {
            ssid: network.ssid ?? "",
            bssid: network.bssid ?? "",
            security: network.security ?? "",
            isSecure: !!network.isSecure
        };
    }

    // The result of a connect that wasn't tried
    function notTried(needsPassword: bool): var {
        return {
            success: false,
            needsPassword: needsPassword,
            output: "",
            error: "",
            exitCode: -1
        };
    }

    // A WPA network without a saved profile: its password is asked for before anything is tried
    function asksFirst(network): bool {
        return !!network.isSecure && (network.security ?? "").includes("WPA") && !Nmcli.hasSavedProfile(network.ssid);
    }

    // WPA-Enterprise (eduroam, a company's) needs a sign-in method and a user, which a password prompt can't ask for. Once
    // set up in the editor it has a saved profile and connects like any other
    function needsSetup(network): bool {
        const security = network?.security ?? "";
        return (security.includes("802.1X") || security.includes("WPA-EAP")) && !Nmcli.hasSavedProfile(network.ssid);
    }

    function openEnterpriseSetup(ssid: string): void {
        const script = 'if command -v nm-connection-editor >/dev/null; then notify-send -a Shell -- "$1" "$2"; exec uwsm-app -- nm-connection-editor --create --type=802-11-wireless; fi; notify-send -a Shell -- "$1" "$3"';
        Quickshell.execDetached(["bash", "-c", script, "_",
            Tr.tr("%1 needs a sign-in").arg(ssid),
            Tr.tr("Set it up in the window that opens, then connect again here"),
            Tr.tr("Set it up with nmtui in a terminal, or install nm-connection-editor, then connect again here")]);
    }

    /**
     * Connect to a wireless network with a provided password.
     * Used by password dialogs when the user has already entered a password.
     *
     * @param network The network object to connect to (must have ssid, bssid properties)
     * @param password The password to use for connection
     * @param onResult Optional callback function(result) called with connection result
     */
    function connectWithPassword(network, password, onResult): void {
        if (!network) {
            return;
        }

        network = root.held(network);
        Nmcli.connectToNetwork(network.ssid, password || "", network.bssid, onResult || null);
    }
}
