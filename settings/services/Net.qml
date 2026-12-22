pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Network, through NetworkManager's nmcli: the Wi-Fi radio, the networks around (scanned while the
// section is open), the saved ones, the cable, the VPNs, this computer's address. Connecting to a new secured network takes
// its password from the app; a saved one connects with what NetworkManager keeps.
Singleton {
    id: root

    property bool wifiEnabled: true
    property var networks: []        // [{ ssid, signal, secure, enterprise, active, known }], strongest first, connected on top
    property var known: []           // saved Wi-Fi connection names
    property string wired: "—"       // the cable: "connected", "unplugged", ...
    property var vpns: []            // [{ name, uuid, active }]
    property var vpnFiles: []        // WireGuard files found in the home folder and Downloads
    property string address: "—"     // IPv4 on the local network
    property string publicAddress: "—"   // as the internet sees it: asked to api.ipify.org, only while the section is open
    property string busy: ""         // the SSID (or the VPN's uuid) being connected to
    property bool joiningHidden: false
    property string error: ""        // the last failure, said plainly
    property bool scanning: false    // true while the Network section is shown: scans every 12 s

    function set(key, value) {
        if (key === "wifiEnabled") {
            wifiEnabled = value;
            run(["nmcli", "radio", "wifi", value ? "on" : "off"]);
        }
    }

    // nmcli -t escapes ":" inside a value as "\:".
    function fields(line) {
        const out = [];
        let cur = "";
        for (let i = 0; i < line.length; i++) {
            if (line[i] === "\\" && i + 1 < line.length) {
                cur += line[++i];
            } else if (line[i] === ":") {
                out.push(cur);
                cur = "";
            } else {
                cur += line[i];
            }
        }
        out.push(cur);
        return out;
    }

    function refresh(rescan) {
        if (!radio.running)
            radio.running = true;
        if (!saved.running)
            saved.running = true;
        if (!list.running) {
            list.command = ["nmcli", "-t", "-f", "IN-USE,SIGNAL,SECURITY,SSID", "dev", "wifi", "list", "--rescan", rescan ? "yes" : "no"];
            list.running = true;
        }
        if (!devices.running)
            devices.running = true;
        if (!ip.running)
            ip.running = true;
    }

    function connect(net, password) {
        error = "";
        busy = net.ssid;
        if (net.known && password === "")
            run(["nmcli", "con", "up", "id", net.ssid]);
        else if (net.secure)
            run(["nmcli", "--ask", "dev", "wifi", "connect", net.ssid], password);   // the password goes in on stdin, not onto a command line anyone can read
        else
            run(["nmcli", "dev", "wifi", "connect", net.ssid]);
    }

    // A network that doesn't tell its name: it is only found by asking for it, at each connection too.
    function connectHidden(ssid, password) {
        joiningHidden = true;
        const props = ["802-11-wireless.hidden", "yes"];
        if (password !== "")
            join(ssid, props.concat("wifi-sec.key-mgmt", "wpa-psk"), "802-11-wireless-security.psk", password);
        else
            join(ssid, props, "", "");
    }

    // A network with accounts (802.1X: a school, a company). With the server's domain, the password is only given to a server
    // that proves it is that one.
    function connectEnterprise(net, account) {
        const props = ["wifi-sec.key-mgmt", "wpa-eap", "802-1x.eap", account.pap ? "ttls" : "peap",
            "802-1x.phase2-auth", account.pap ? "pap" : "mschapv2", "802-1x.identity", account.user];
        if (account.domain !== "")
            props.push("802-1x.domain-suffix-match", account.domain, "802-1x.system-ca-certs", "yes");
        join(net.ssid, props, "802-1x.password", account.password);
    }

    // A network whose profile is made here, not by "dev wifi connect". The password goes in on stdin, and a profile that doesn't
    // connect is not kept.
    function join(ssid, props, secretName, secret) {
        error = "";
        busy = ssid;
        run(["sh", "-c", `
            ssid=$1 secret=$2; shift 2
            [ -z "$secret" ] || IFS= read -r pass
            id=$(cat /proc/sys/kernel/random/uuid)
            nmcli con add type wifi con-name "$ssid" ssid "$ssid" connection.uuid "$id" connection.autoconnect no "$@" > /dev/null || exit
            [ -z "$secret" ] || printf 'set %s %s\nsave persistent\nquit\n' "$secret" "$pass" | nmcli con edit uuid "$id" > /dev/null 2>&1
            if nmcli con up uuid "$id" > /dev/null; then
                nmcli con mod uuid "$id" connection.autoconnect yes
            else
                rc=$?
                nmcli con delete uuid "$id" > /dev/null
                exit $rc
            fi`, "sh", ssid, secretName, ...props], secret);
    }

    function toggleVpn(vpn) {
        error = "";
        busy = vpn.uuid;
        run(["nmcli", "con", vpn.active ? "down" : "up", "uuid", vpn.uuid]);
    }

    function removeVpn(vpn) {
        run(["nmcli", "con", "delete", "uuid", vpn.uuid]);
    }

    function findVpnFiles() {
        if (!finder.running)
            finder.running = true;
    }

    // The interface takes the file's name, 15 plain characters at most: a copy with such a name is what is imported, and the
    // VPN then gets the file's own. NetworkManager would switch it on at once and at each start: it stays off until asked.
    function importVpn(path) {
        error = "";
        run(["sh", "-c", `
            name=$(basename "$1" .conf)
            dir=$(mktemp -d "$XDG_RUNTIME_DIR/the-line-vpn.XXXXXX") || exit
            trap 'rm -rf "$dir"' EXIT
            short=$(printf %s "$name" | tr -cd 'A-Za-z0-9_-' | tail -c 15 | sed 's/^-*//')
            cp "$1" "$dir/\${short:-wg}.conf" || exit
            id=$(LC_ALL=C nmcli con import type wireguard file "$dir/\${short:-wg}.conf" | grep -oE '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}' | head -n1)
            [ -n "$id" ] || exit 1
            nmcli con mod uuid "$id" connection.id "$name" connection.autoconnect no
            nmcli con down uuid "$id" > /dev/null 2>&1 || true`, "sh", path]);
    }

    function disconnect(net) {
        run(["nmcli", "con", "down", "id", net.ssid]);
    }

    function forget(net) {
        run(["nmcli", "con", "delete", "id", net.ssid]);
    }

    function run(cmd, secret) {
        action.command = cmd;
        action.secret = secret ?? "";
        action.stdinEnabled = action.secret !== "";
        action.running = true;
    }

    Process {
        id: action

        property string secret: ""

        onRunningChanged: {
            if (running && secret !== "") {
                write(secret + "\n");
                secret = "";
                stdinEnabled = false;
            }
        }
        stderr: StdioCollector {
            id: actionErr
        }
        onExited: code => {
            if (code !== 0) {
                const msg = actionErr.text.trim().split("\n").pop().replace(/^Error:\s*/, "");
                root.error = /secrets|password|802-1x|psk/i.test(msg) ? "Wrong password, or the network refused it" : msg;
            }
            root.busy = "";
            root.joiningHidden = false;
            root.refresh(false);
        }
    }

    Process {
        id: radio
        command: ["env", "LC_ALL=C", "nmcli", "radio", "wifi"]
        stdout: StdioCollector {
            onStreamFinished: root.wifiEnabled = text.trim() === "enabled"
        }
    }

    Process {
        id: saved
        command: ["env", "LC_ALL=C", "nmcli", "-t", "-f", "NAME,TYPE,UUID,ACTIVE", "con", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                const all = text.split("\n").map(l => root.fields(l));
                root.known = all.filter(f => f[1] === "802-11-wireless").map(f => f[0]);
                const next = all.filter(f => f[1] === "vpn" || f[1] === "wireguard").map(f => ({ name: f[0], uuid: f[2], active: f[3] === "yes" }))
                    .sort((a, b) => a.name.localeCompare(b.name));
                if (JSON.stringify(next) !== JSON.stringify(root.vpns))
                    root.vpns = next;
            }
        }
    }

    Process {
        id: finder
        command: ["sh", "-c", `for d in "$HOME" "$HOME/Downloads" "$(xdg-user-dir DOWNLOAD 2> /dev/null)"; do
                find "$d" -maxdepth 1 -type f -name '*.conf' -size -64k -exec grep -lE '^[[:space:]]*\\[Interface\\]' {} + 2> /dev/null
            done | sort -u`]
        stdout: StdioCollector {
            onStreamFinished: root.vpnFiles = text.split("\n").filter(l => l !== "")
        }
    }

    Process {
        id: list
        stdout: StdioCollector {
            onStreamFinished: {
                const best = {};
                for (const line of text.split("\n")) {
                    const f = root.fields(line);
                    if (f.length < 4 || f[3] === "")
                        continue;
                    const n = { ssid: f[3], signal: Number(f[1]) || 0, secure: f[2] !== "" && f[2] !== "--", enterprise: f[2].includes("802.1X"), active: f[0] === "*" };
                    const prev = best[n.ssid];
                    if (!prev || n.active || (!prev.active && n.signal > prev.signal))
                        best[n.ssid] = n;
                }
                const next = Object.values(best).map(n => Object.assign(n, { known: root.known.indexOf(n.ssid) >= 0 }))
                    .sort((a, b) => (b.active - a.active) || (b.known - a.known) || (b.signal - a.signal));
                if (JSON.stringify(next) !== JSON.stringify(root.networks))
                    root.networks = next;
            }
        }
    }

    Process {
        id: devices
        command: ["env", "LC_ALL=C", "nmcli", "-t", "-f", "TYPE,STATE,CONNECTION", "dev"]
        stdout: StdioCollector {
            onStreamFinished: {
                const eth = text.split("\n").map(l => root.fields(l)).find(f => f[0] === "ethernet");
                root.wired = !eth ? "no port" : eth[1].startsWith("connected") ? "connected" : eth[1] === "unavailable" ? "unplugged" : eth[1];
            }
        }
    }

    Process {
        id: ip
        command: ["sh", "-c", "ip -4 -o addr show scope global | awk '{ print $4 }' | cut -d/ -f1 | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: root.address = text.trim() || "—"
        }
    }

    // The public address: one HTTPS request to api.ipify.org when the Network section opens, then every 5 minutes
    // while it stays open and when a VPN changes. Nothing is sent but the request itself.
    onScanningChanged: askOutside()
    onVpnsChanged: askOutside()   // a VPN on or off changes it

    function askOutside() {
        if (scanning && !outside.running)
            outside.running = true;
    }

    Process {
        id: outside
        command: ["curl", "-s", "-4", "--max-time", "6", "https://api.ipify.org"]
        stdout: StdioCollector {
            onStreamFinished: {
                const ip = text.trim();
                root.publicAddress = /^\d{1,3}(\.\d{1,3}){3}$/.test(ip) ? ip : "offline";
            }
        }
    }

    Timer {
        running: root.scanning
        repeat: true
        interval: 300000
        onTriggered: root.askOutside()
    }

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: root.scanning ? 12000 : 30000
        onTriggered: root.refresh(root.scanning)
    }
}
