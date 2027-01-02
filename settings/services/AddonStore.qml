pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Add-ons: the add-ons The Line knows, whether each one is here and its version, and installing or removing
// one: `the-line-settings-admin addon install|remove <id>` through pkexec, which runs flux with the packages it knows for
// that id (never a name sent from here). Without flux (another distribution) the page names the packages and the repo
// instead. Then the ones other people made (`listed`), from the list check() fetches, put in the user's own folder by
// session/the-line-addon, without root. Then the `others` found on this computer.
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

    // Add-ons that came another way (services/Addons.qml): their page, and the folder they are in, to remove them by hand.
    readonly property var others: Addons.list.filter(m => !known.some(a => a.id === m.id) && !listed.some(a => a.id === m.id && fromList.includes(m.id))).map(m => ({
        id: m.id, name: m.name ?? m.id, about: m.about ?? "", packages: [], page: m.settings ? "addon:" + m.id : undefined,
        folder: m.dir
    }))

    // The list, as it was last fetched: [{ id, name, about, author, repo, commit, built }]. `built`: it has a compiled part,
    // and only a package can bring it.
    property var index: []
    readonly property var listed: index.filter(a => !known.some(k => k.id === a.id)).map(a => ({
        id: a.id, name: a.name, about: a.about, author: a.author, repo: a.repo, built: a.built === true, listed: a.version ?? "", packages: [],
        page: Addons.manifest(a.id)?.settings ? "addon:" + a.id : undefined
    }))
    property var fromList: []       // the ids installed from the list
    property var fresh: []          // the ids the last check brought
    property bool checking: false
    property string found: ""       // what the last check said

    readonly property string script: Quickshell.shellDir.replace(/\/settings\/?$/, "") + "/session/the-line-addon"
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
        return flux && a.packages.some(p => p in versions) || fromList.includes(a.id);
    }

    // Installable from here: by flux, or from the list (not over a copy of one's own).
    function installable(a) {
        return !installed(a) && (a.author !== undefined ? !a.built : flux);
    }

    function check() {
        if (checking || busy !== "")
            return;
        checking = true;
        found = "";
        error = "";
        checker.running = true;
    }

    function version(a) {
        const v = a.packages.map(p => versions[p]).find(v => v !== undefined);
        if (v !== undefined)
            return v;
        const m = Addons.manifest(a.id);
        return m?.version ?? (m && !a.folder && m.dir.startsWith(Quickshell.env("HOME") + "/") ? "your copy" : "");
    }

    function open(a) {
        if (a.page)
            openSection(a.page);
        else if (a.app)
            DesktopEntries.byId(a.app)?.execute();
    }

    function run(what, a) {
        const byList = a.author !== undefined || fromList.includes(a.id);
        if (busy !== "" || checking || !(byList || flux))
            return;
        busy = a.id;
        doing = what;
        lines = [];
        error = "";
        // an add-on the shell runs lets go of its screens and files first
        if (what === "remove" && Addons.manifest(a.id))
            shellIpc(["addonUnload", a.id]);
        work.command = byList ? ["sh", script, what, a.id] : ["pkexec", admin, "addon", what, a.id];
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
            + "for c in kage kokuin; do command -v \"$c\" >/dev/null 2>&1 && echo \"command $c\"; done; "
            + "for f in \"${XDG_DATA_HOME:-$HOME/.local/share}\"/the-line-addons/*/.the-line-addons; do [ -f \"$f\" ] && { f=${f%/*}; echo \"listed ${f##*/}\"; }; done; true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const versions = {};
                const commands = [];
                const fromList = [];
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
                    const l = line.match(/^listed (\S+)$/);
                    if (l) {
                        fromList.push(l[1]);
                        continue;
                    }
                    const p = line.match(/^(\S+)\s+(\S+)\s+\S+/);
                    if (p && p[1] !== "PACKAGE")
                        versions[p[1]] = p[2];
                }
                root.flux = flux;
                root.versions = versions;
                root.commands = commands;
                root.fromList = fromList;
            }
        }
    }

    FileView {
        id: cache

        property bool checked: false    // read again after a check: what it brought is new

        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/the-line/addons.json"
        printErrors: false
        onLoaded: {
            let next = [];
            try {
                next = JSON.parse(text()).addons.filter(a => ["id", "name", "about", "author", "repo"].every(k => typeof a[k] === "string"));
            } catch (e) {
                console.warn("the list of add-ons:", e);
            }
            if (checked) {
                const isNew = next.filter(a => !root.index.some(b => b.id === a.id) && !root.known.some(k => k.id === a.id));
                root.fresh = isNew.map(a => a.id);
                root.found = isNew.length === 0 ? "nothing new" : isNew.length === 1 ? "1 new: " + isNew[0].name : isNew.length + " new: " + isNew.map(a => a.name).join(", ");
            }
            checked = false;
            root.index = next;
        }
        onLoadFailed: checked = false
    }

    Process {
        id: checker
        command: ["sh", root.script, "check"]
        stderr: StdioCollector {
            id: checkErr
        }
        onExited: code => {
            root.checking = false;
            if (code !== 0) {
                root.error = checkErr.text.trim().split("\n").pop() || "That didn't work";
                return;
            }
            cache.checked = true;
            cache.reload();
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
