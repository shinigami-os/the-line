pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// What there is to update, as flux last found it (the base looks every day, Settings > Updates on demand): the packages in
// /var/lib/flux/updates, flux, the base and the kernel in /var/lib/flux/sys-updates, and what waits for a restart in
// /run/flux-restart. And the version of each of Kira's own tools, for its changelog: one that moved since you last read it
// has something new to say. Read by the shell (quick settings) and the settings app; nothing is asked to the internet here.
Singleton {
    id: root

    property var system: []         // [{ name, from, to }]
    property var packages: []       // [{ name, to }]
    readonly property int count: system.length + packages.length
    property bool restart: false
    property var versions: ({})     // tool id -> its version, or the day it was installed for those without one

    // The tools whose version isn't the one you read about
    readonly property var unread: Object.keys(versions).filter(id => (Config.changelogSeen[id] ?? versions[id]) !== versions[id])

    readonly property string label: count === 1 ? "1 update" : count > 1 ? count + " updates" : restart ? "restart to finish"
        : unread.length > 0 ? "see what's new" : ""

    function seen(id) {
        if (versions[id] !== undefined && Config.changelogSeen[id] !== versions[id])
            Config.set("changelogSeen", Object.assign({}, Config.changelogSeen, { [id]: versions[id] }));
    }

    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    // A tool seen for the first time (a new user, a new add-on) starts as read.
    function startAsRead() {
        if (!Config.loadedOnce)
            return;
        const fresh = Object.keys(versions).filter(id => Config.changelogSeen[id] === undefined);
        if (fresh.length > 0)
            Config.set("changelogSeen", Object.assign({}, Config.changelogSeen, Object.fromEntries(fresh.map(id => [id, versions[id]]))));
    }
    onVersionsChanged: startAsRead()

    Connections {
        target: Config

        function onLoadedOnceChanged() {
            root.startAsRead();
        }
    }

    Process {
        id: reader
        command: ["sh", "-c", `
            info() { sed -n "s/^$2 = //p" "/var/lib/flux/installed/$1/info" 2>/dev/null; }
            sed 's/^/sys\t/' /var/lib/flux/sys-updates 2>/dev/null
            sed 's/^/pkg\t/' /var/lib/flux/updates 2>/dev/null
            [ -s /run/flux-restart ] && echo restart
            command -v flux >/dev/null && printf 'have\tflux\t%s\n' "$(flux version | cut -d' ' -f2)"
            printf 'have\tbase\t%s\n' "$(sed -n 's/^KIRA_BASE_VERSION=//p' /etc/kira-release 2>/dev/null)"
            printf 'have\tkernel\t%s\n' "$(uname -r | sed -n 's/.*-shinigami-//p')"
            line=$(info kira-the-line install_date)
            printf 'have\tthe-line\t%s\n' "$(echo "\${line:-$(git -C "$1" log -1 --format=%cs 2>/dev/null)}" | cut -c1-10)"
            for p in the-line-rinne kagemusha kokuin; do
                printf 'have\t%s\t%s\n' "\${p#the-line-}" "$(info "kira-$p" install_date | cut -c1-10)"
            done`, "sh", Config.shellRoot]
        stdout: StdioCollector {
            onStreamFinished: {
                const system = [];
                const packages = [];
                const versions = {};
                let restart = false;
                for (const line of text.split("\n")) {
                    const f = line.split("\t");
                    if (f[0] === "sys" && f.length === 4)
                        system.push({ name: f[1], from: f[2], to: f[3] });
                    else if (f[0] === "pkg" && f.length === 3)
                        packages.push({ name: f[1], to: f[2] });
                    else if (f[0] === "have" && f[2])
                        versions[f[1]] = f[2];
                    else if (f[0] === "restart")
                        restart = true;
                }
                root.system = system;
                root.packages = packages;
                root.restart = restart;
                root.versions = versions;
            }
        }
    }

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: 1800000
        onTriggered: root.refresh()
    }
}
