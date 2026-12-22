pragma Singleton

import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Io

// Settings > System, Sign-in and the battery limit. Reading needs no password (the files are readable);
// changing goes through session/the-line-settings-helper with pkexec: The Line's polkit dialog asks once,
// then polkit keeps it for a few minutes (session/org.kira.the-line.settings.policy). What opens the computer or decides who
// signs in goes through `admin`, the same script under a name that asks every time.
Singleton {
    id: root

    readonly property string helper: "/usr/libexec/the-line/the-line-settings-helper"   // root's own copy, named in the polkit policy
    readonly property string admin: "/usr/libexec/the-line/the-line-settings-admin"

    property string hostname: "—"
    property string timezone: "—"
    property bool ntp: true
    property var zones: []
    property string release: "—"
    property string kernel: "—"
    property string cpu: "—"
    property string memory: "—"
    property string uptime: "—"
    property string model: "—"
    property string gpu: "—"
    // About: what The Line runs on
    property string os: "—"
    property string hyprland: "—"
    property string quickshell: "—"
    property string line: "—"
    property string hyprsunset: "—"     // night light's tool: "installed" or "not installed"

    property var faces: []                 // [{ id, label, time }] from howdy's models/<user>.dat
    property bool faceGreetd: false        // ... for the login screen
    property string fingerprint: "—"

    // Closing the lid, the sleep key: "sleep" (lock and sleep), "lock", "nothing" (logind, through the helper)
    property string lidAction: "sleep"
    property string sleepKey: "sleep"
    // The login shell's name (zsh, fish, bash): what a new terminal runs
    property string shell: "—"

    property bool hasFirewall: false
    property bool firewall: false
    property bool hasRemoteLogin: false
    property bool remoteLogin: false

    property bool chargeSupported: false
    property int chargeLimit: 100

    property string busy: ""               // what the helper is doing, said plainly
    property string error: ""

    // Writes through the helper. `what` is shown while it runs ("Looking at you…").
    function run(args, what, as) {
        if (helperProc.running)
            return;
        error = "";
        busy = what ?? "Asking for your password…";
        helperProc.command = ["pkexec", as ?? helper].concat(args);
        helperProc.running = true;
    }

    function set(key, value) {
        if (key === "hostname")
            run(["hostname", String(value).trim()], "Renaming…");
        else if (key === "timezone")
            run(["timezone", value], "Moving the clock…");
        else if (key === "ntp")
            run(["ntp", value ? "on" : "off"]);
        else if (key === "time")
            run(["time", value], "Setting the clock…");
        else if (key === "faceGreetd")
            run(["face-pam", "greetd", value ? "on" : "off"], undefined, admin);
        else if (key === "firewall")
            run(["firewall", value ? "on" : "off"], undefined, admin);
        else if (key === "remoteLogin")
            run(["remote-login", value ? "on" : "off"], undefined, admin);
        else if (key === "chargeLimit")
            run(["charge-limit", String(value)]);
        else if (key === "lidAction")
            choose("lid", value);
        else if (key === "sleepKey")
            choose("sleep", value);
        else if (key === "shell")
            choose("shell", value);
    }

    // ← → on a choice steps through it: each step would ask for the password. The row shows the choice at once, and the helper
    // is asked once, for the one the steps stopped on (like the charge limit).
    property var chosen: ({})
    function choose(which, value) {
        if (which === "lid")
            lidAction = value;
        else if (which === "sleep")
            sleepKey = value;
        else
            shell = value;
        chosen[which] = value;
        choiceTimer.restart();
    }

    Timer {
        id: choiceTimer
        interval: 900
        onTriggered: root.runChosen()
    }

    function runChosen() {
        const which = Object.keys(chosen)[0];
        if (which === undefined)
            return;
        if (helperProc.running) {
            choiceTimer.restart();   // one at a time: the next one once this is done
            return;
        }
        const value = chosen[which];
        delete chosen[which];
        if (which === "shell")
            run(["shell", value], value === "fish" ? "Setting up fish…" : "Changing the shell…");
        else
            run(["power-keys", which, value]);
        if (Object.keys(chosen).length > 0)
            choiceTimer.restart();
    }

    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    Process {
        id: helperProc
        stderr: StdioCollector {
            id: helperErr
        }
        onExited: code => {
            // 126/127: the password dialog was cancelled, or refused
            if (code === 127 && helperErr.text.includes("No such file"))
                root.error = "The part that does this isn't here: reinstall The Line (from its sources: sudo ./install.sh)";
            else if (code === 126 || code === 127)
                root.error = "Not changed: the password was cancelled or refused";
            else if (code !== 0)
                root.error = helperErr.text.trim().split("\n").pop() || "That didn't work";
            root.busy = "";
            root.refresh();
        }
    }

    // Everything readable in one pass, as "key=value" lines.
    Process {
        id: reader
        command: ["sh", "-c", [
            "echo hostname=$(cat /etc/hostname 2>/dev/null)",
            "echo timezone=$(readlink /etc/localtime | sed 's|.*/zoneinfo/||')",
            "echo ntp=$('" + root.helper + "' ntp status)",
            "echo release=$(. /etc/kira-release 2>/dev/null; echo ${KIRA_BASE_VERSION:-})",
            "echo kernel=$(uname -r)",
            "echo cpu=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2-)",
            "echo memory=$(awk '/MemTotal/ { printf \"%.0f GB\", $2 / 1048576 }' /proc/meminfo)",
            "echo uptime=$(awk '{ d = int($1 / 86400); h = int($1 % 86400 / 3600); m = int($1 % 3600 / 60); if (d) printf \"%d d \", d; printf \"%d h %02d min\", h, m }' /proc/uptime)",
            "grep -q 'pam_howdy.so  # the-line' /etc/pam.d/greetd 2>/dev/null && echo facegreetd=1",
            "for s in firewall sshd; do [ -d /etc/sv/$s ] && { [ -e /etc/sv/$s/down ] && echo $s=off || echo $s=on; }; done",
            "b=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1); [ -n \"$b\" ] && [ -f \"$b/charge_control_end_threshold\" ] && echo charge=$(cat \"$b/charge_control_end_threshold\")",
            "echo model=$(cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name 2>/dev/null | tr '\\n' ' ')",
            "echo gpu=$(lspci 2>/dev/null | grep -Ei 'vga|3d|display' | paste -sd '|')",
            "echo os=$(. /etc/os-release; echo $PRETTY_NAME)",
            "command -v hyprsunset >/dev/null && echo sunset=installed || echo sunset=not installed",
            "echo shell=$(basename \"$(awk -F: -v u=\"$USER\" '$1 == u { print $7 }' /etc/passwd)\")",
            "echo fingerprint=$(fprintd-list \"$USER\" 2>&1 | head -n1)",
            "echo faces=$(cat /etc/howdy/models/$USER.dat /lib/security/howdy/models/$USER.dat /usr/lib/security/howdy/models/$USER.dat 2>/dev/null | head -n1 | tr -d '\\n')",
            "d=/etc/elogind; [ -d /run/systemd/system ] && d=/etc/systemd; f=$d/logind.conf.d/50-the-line.conf; echo lid=$(sed -n 's/^HandleLidSwitch=//p' $f 2>/dev/null); echo sleepkey=$(sed -n 's/^HandleSuspendKey=//p' $f 2>/dev/null)"
        ].join("; ")]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = {};
                for (const line of text.split("\n")) {
                    const eq = line.indexOf("=");
                    if (eq > 0)
                        v[line.slice(0, eq)] = line.slice(eq + 1).trim();
                }
                root.hostname = v.hostname || "—";
                root.timezone = v.timezone || "—";
                root.ntp = v.ntp !== "off";
                root.release = v.release || "—";
                root.kernel = v.kernel || "—";
                root.cpu = (v.cpu || "—").replace(/\s+/g, " ");
                root.memory = v.memory || "—";
                root.uptime = v.uptime || "—";
                root.model = (v.model || "").trim() || "—";
                // "00:02.0 VGA compatible controller: Intel Corporation Raptor Lake-P [UHD Graphics] (rev 04)" -> "Intel UHD Graphics"
                root.gpu = (v.gpu || "").split("|").filter(g => g !== "").map(g => {
                    const d = g.replace(/^\S+\s+[^:]+:\s*/, "").replace(/\s*\(rev [0-9a-f]+\)$/, "");
                    const vendor = d.split(" ")[0].replace("Advanced", "AMD");
                    const name = d.match(/\[([^\]]+)\]\s*$/);
                    return name ? vendor + " " + name[1] : d;
                }).join(" · ") || "—";
                root.hyprsunset = v.sunset || "—";
                root.os = (v.os || "—") + (v.release ? " " + v.release : "");
                root.faceGreetd = v.facegreetd === "1";
                root.hasFirewall = v.firewall !== undefined;
                root.firewall = v.firewall === "on";
                root.hasRemoteLogin = v.sshd !== undefined;
                root.remoteLogin = v.sshd === "on";
                root.chargeSupported = v.charge !== undefined;
                root.chargeLimit = Number(v.charge) || 100;
                const named = a => a === "lock" ? "lock" : a === "ignore" ? "nothing" : "sleep";
                root.lidAction = named(v.lid);
                root.sleepKey = named(v.sleepkey);
                root.shell = v.shell || "—";
                root.fingerprint = /No devices/i.test(v.fingerprint ?? "") ? "no reader found"
                    : /Fingerprints for user/i.test(v.fingerprint ?? "") ? "ready" : "not available";
                try {
                    const models = JSON.parse(v.faces || "[]");
                    const next = models.map(m => ({ id: m.id, label: m.label, time: m.time }));
                    if (JSON.stringify(next) !== JSON.stringify(root.faces))
                        root.faces = next;
                } catch (e) {
                    root.faces = [];
                }
            }
        }
    }

    // Versions, once: Hyprland, Quickshell, and The Line itself (its git revision while it runs from a checkout).
    Process {
        running: true
        command: ["sh", "-c", "echo hyprland=$(hyprctl version -j 2>/dev/null | jq -r .tag); echo quickshell=$(qs --version 2>/dev/null | awk 'NR==1 { print $2 }'); "
            + "echo line=$(cat \"$1/VERSION\" 2>/dev/null || git -C \"$1\" describe --tags --always --dirty 2>/dev/null)",
            "sh", Quickshell.shellDir.replace(/\/settings\/?$/, "")]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const l of text.split("\n")) {
                    const eq = l.indexOf("=");
                    const v = l.slice(eq + 1).trim();
                    if (eq > 0 && v !== "")
                        root[l.slice(0, eq)] = l.startsWith("hyprland") ? v.replace(/^v/, "") : v;
                }
            }
        }
    }

    // Time zones: every Region/City file of the zone database (not the posix/ and right/ copies).
    Process {
        running: true
        command: ["sh", "-c", "cd /usr/share/zoneinfo && find . -type f | sed 's|^\\./||' | grep -E '^[A-Z][A-Za-z_-]+/[A-Za-z0-9_+/-]+$' | grep -v -E '^(posix|right)/' | sort; echo UTC"]
        stdout: StdioCollector {
            onStreamFinished: root.zones = text.split("\n").filter(z => z !== "")
        }
    }

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: 30000
        onTriggered: root.refresh()
    }
}
