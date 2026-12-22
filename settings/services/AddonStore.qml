pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Add-ons: the add-ons The Line knows (only these can be installed from here), whether each one is here and
// its version, and installing or removing one: `the-line-settings-admin addon install|remove <id>` through pkexec,
// which runs flux with the packages it knows for that id (never a name sent from here). Without flux (another
// distribution) the page names the packages and the repo instead.
Singleton {
    id: root

    readonly property var known: [
        { id: "rinne", name: "Rinne", about: "Conway's Game of Life as a living wallpaper", packages: ["kira-the-line-rinne"],
          page: "addon:rinne", repo: "https://github.com/shinigami-os/the-line-rinne" },
        { id: "kagemusha", name: "Kagemusha", about: "A decoy screen: apps see a bigger one, the panel shows it scaled down",
          packages: ["kira-kagemusha"], page: "kagemusha", command: "kage", repo: "https://github.com/shinigami-os/kagemusha" },
        { id: "kokuin", name: "Kokuin", about: "How this computer boots, from the power button to the desktop",
          packages: ["kira-kokuin", "kira-kokuin-cli"], app: "kokuin", command: "kokuin", repo: "https://github.com/shinigami-os/kokuin" }
    ]

    readonly property string admin: "/usr/libexec/the-line/the-line-settings-admin"
    property bool flux: false
    property var versions: ({})     // installed package -> version (flux list)
    property var commands: []       // the add-ons' commands found on the PATH
    property string busy: ""        // the id being installed or removed
    property string doing: ""       // "install" or "remove"
    property var lines: []          // flux's last lines while it works
    property string error: ""

    // A page asks to be opened (an installed add-on's Open): the settings view opens it.
    signal openSection(string id)

    function installed(a) {
        return a.packages.some(p => p in versions) || (a.command !== undefined && commands.includes(a.command))
            || Addons.manifest(a.id) !== null;
    }

    // Removable from here: flux installed it.
    function removable(a) {
        return flux && a.packages.some(p => p in versions);
    }

    function version(a) {
        const v = a.packages.map(p => versions[p]).find(v => v !== undefined);
        if (v !== undefined)
            return v;
        const m = Addons.manifest(a.id);
        return m && m.dir.startsWith(Quickshell.env("HOME") + "/") ? "your copy" : "";
    }

    function open(a) {
        if (a.page)
            openSection(a.page);
        else if (a.app)
            DesktopEntries.byId(a.app)?.execute();
    }

    function run(what, a) {
        if (busy !== "" || !flux)
            return;
        busy = a.id;
        doing = what;
        lines = [];
        error = "";
        // an add-on the shell runs lets go of its screens and files first
        if (what === "remove" && Addons.manifest(a.id))
            shellIpc(["addonUnload", a.id]);
        work.command = ["pkexec", admin, "addon", what, a.id];
        work.running = true;
    }

    function shellIpc(args) {
        const shell = Quickshell.shellDir.replace(/\/settings\/?$/, "");
        Quickshell.execDetached(["qs", "-p", shell, "ipc", "call", "line"].concat(args));
    }

    function refresh() {
        if (!probe.running)
            probe.running = true;
    }

    Component.onCompleted: refresh()

    Process {
        id: probe
        command: ["sh", "-c", "command -v flux >/dev/null 2>&1 && { echo flux; flux list 2>/dev/null; }; "
            + "for c in kage kokuin; do command -v \"$c\" >/dev/null 2>&1 && echo \"command $c\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const versions = {};
                const commands = [];
                let flux = false;
                for (const line of text.replace(/\x1b\[[0-9;]*m/g, "").split("\n")) {
                    if (line === "flux") {
                        flux = true;
                        continue;
                    }
                    const c = line.match(/^command (\S+)$/);
                    if (c) {
                        commands.push(c[1]);
                        continue;
                    }
                    const p = line.match(/^(\S+)\s+(\S+)\s+\S+/);
                    if (p && p[1] !== "PACKAGE")
                        versions[p[1]] = p[2];
                }
                root.flux = flux;
                root.versions = versions;
                root.commands = commands;
            }
        }
    }

    Process {
        id: work
        stdout: SplitParser {
            onRead: line => root.lines = root.lines.concat(line.replace(/\x1b\[[0-9;]*m/g, "").trim()).filter(l => l !== "").slice(-3)
        }
        stderr: SplitParser {
            onRead: line => root.lines = root.lines.concat(line.replace(/\x1b\[[0-9;]*m/g, "").trim()).filter(l => l !== "").slice(-3)
        }
        onExited: code => {
            if (code === 127 && root.lines.some(l => l.includes("No such file")))
                root.error = "The part that does this isn't here: reinstall The Line (from its sources: sudo ./install.sh)";
            else if (code === 126 || code === 127)
                root.error = "Not done: the password was cancelled or refused";
            else if (code !== 0)
                root.error = root.lines[root.lines.length - 1] ?? "That didn't work";
            root.busy = "";
            root.refresh();
            root.shellIpc(["addonRefresh"]);
            Addons.refresh();
        }
    }
}
