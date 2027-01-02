pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Storage: the disks, their partitions and the free space between them, as session/the-line-storage reads them
// (no password), what changes them (the same script, root's copy, through pkexec: the password every time), and, on
// demand, what fills your home (du, one level down). Places and sizes are in sectors of 512 bytes, as the script's.
Singleton {
    id: root

    readonly property string admin: "/usr/libexec/the-line/the-line-storage"
    readonly property string reader: Quickshell.shellDir.replace(/\/settings\/?$/, "") + "/session/the-line-storage"
    readonly property int mib: 2048

    // [{ name, model, sectors, size, end, table, removable, fixed, items }], `items` in the disk's order:
    //   a partition  { part: true, id, disk, name, start, sectors, size, kind, label, type, used, held, atStart, mount, before, after }
    //   free space   { free: true, id, disk, start, sectors, size }
    // `held`: why it can't be deleted, moved or made smaller; `fixed`: why this disk's table can't be; `before`, `after`: the
    // free sectors around it.
    property var disks: []
    property var kinds: []        // what can be made here: ext4, btrfs, ntfs, exfat, vfat, swap
    property string busy: ""      // what is being done to a disk, this app's order or one from before it was opened
    property string error: ""
    property string note: ""
    property var home: []         // [{ path, name, size }], biggest first
    property real homeSize: 0
    property bool measuring: false
    property bool measured: false

    // 1 500 000 000 -> "1.5 GB"
    function size(bytes) {
        const units = ["B", "KB", "MB", "GB", "TB"];
        let v = Number(bytes);
        let i = 0;
        while (v >= 1000 && i < units.length - 1) {
            v /= 1000;
            i++;
        }
        return (v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)) + " " + units[i];
    }

    function kindName(kind) {
        return ({ vfat: "FAT32", exfat: "exFAT", ntfs: "NTFS", crypto_LUKS: "encrypted" })[kind] ?? kind;
    }

    function refresh() {
        if (!list.running)
            list.running = true;
    }

    // order("resize", part, [sectors], "Changing its size…"): the partition goes along with where the page saw it
    function order(verb, item, args, what) {
        if (work.running || busy !== "")
            return;
        error = "";
        note = "";
        busy = what;
        work.command = ["pkexec", admin, verb].concat(verb === "create" ? [item.disk] : [item.name, String(item.start), String(item.sectors)]).concat(args.map(String));
        work.running = true;
    }

    // udev writes what is not a plain letter as \x20, /proc/mounts and fstab as \040
    function decode(s) {
        try {
            return decodeURIComponent(s.replace(/%/g, "%25").replace(/\\x([0-9a-f]{2})/gi, "%$1").replace(/\\([0-7]{3})/g, (m, o) => "%" + parseInt(o, 8).toString(16).padStart(2, "0")));
        } catch (e) {
            return s;
        }
    }

    function parse(text) {
        const out = [];
        let doing = "";
        for (const line of text.split("\n")) {
            const f = line.split("\t");
            if (f[0] === "busy") {
                doing = f[1] || "A disk is being changed";
            } else if (f[0] === "disk") {
                out.push({ name: f[1], sectors: Number(f[2]), size: Number(f[2]) * 512, end: Number(f[3]), table: f[4], removable: f[5] === "1", fixed: f[6],
                    model: f[7].trim(), items: [] });
            } else if (f[0] === "part") {
                out[out.length - 1].items.push({ part: true, id: f[1], disk: out[out.length - 1].name, name: f[1], start: Number(f[2]), sectors: Number(f[3]),
                    size: Number(f[3]) * 512, kind: f[4], label: decode(f[5] || f[6]), type: f[7], used: f[8] === "-" ? -1 : Number(f[8]) * 1024, held: f[9],
                    atStart: decode(f[10]), mount: decode(f[11]) });
            }
        }
        for (const d of out) {
            const parts = d.items.sort((a, b) => a.start - b.start);
            d.items = [];
            let at = mib;
            const gap = (from, to) => {
                const start = Math.ceil(from / mib) * mib;
                const sectors = Math.floor(to / mib) * mib - start;
                if (sectors >= 16 * mib && d.fixed === "")
                    d.items.push({ free: true, id: d.name + "@" + start, disk: d.name, start: start, sectors: sectors, size: sectors * 512 });
            };
            parts.forEach((p, i) => {
                gap(at, p.start);
                p.before = Math.max(0, p.start - at);
                at = Math.max(at, p.start + p.sectors);
                p.after = Math.max(0, (parts[i + 1]?.start ?? d.end) - at);
                d.items.push(p);
            });
            gap(at, d.end);
        }
        if (!work.running)
            busy = doing;
        if (JSON.stringify(out) !== JSON.stringify(disks))
            disks = out;
    }

    function measure() {
        if (du.running)
            return;
        measuring = true;
        du.running = true;
    }

    Process {
        id: list
        running: true
        command: ["sh", root.reader, "list"]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    Process {
        running: true
        command: ["sh", root.reader, "tools"]
        stdout: StdioCollector {
            onStreamFinished: root.kinds = text.split("\n").filter(k => k !== "")
        }
    }

    Process {
        id: work
        stdout: SplitParser {
            onRead: line => {
                const [what, text] = line.split("\t");
                if (what === "step")
                    root.busy = text;
                else if (what === "note")
                    root.note = text;
            }
        }
        stderr: StdioCollector {
            id: workErr
        }
        onExited: code => {
            if (code === 127 && workErr.text.includes("No such file"))
                root.error = "The part that does this isn't here: reinstall The Line (from its sources: sudo ./install.sh)";
            else if (code === 126 || code === 127)
                root.error = "Nothing was changed: the password was cancelled or refused";
            else if (code !== 0)
                root.error = workErr.text.trim().split("\n").pop() || "That didn't work";
            root.busy = "";
            root.refresh();
        }
    }

    // One level under home, on this disk only (-x), biggest first.
    Process {
        id: du
        command: ["sh", "-c", "du -x -d1 -B1 \"$HOME\" 2>/dev/null | sort -rn | head -n 15"]
        stdout: StdioCollector {
            onStreamFinished: {
                const home = Quickshell.env("HOME");
                const out = [];
                for (const l of text.split("\n")) {
                    const m = l.match(/^(\d+)\s+(.*)$/);
                    if (!m)
                        continue;
                    if (m[2] === home)
                        root.homeSize = Number(m[1]);
                    else
                        out.push({ path: m[2], name: m[2].slice(home.length + 1), size: Number(m[1]) });
                }
                root.home = out;
                root.measuring = false;
                root.measured = true;
            }
        }
    }

    // A disk plugged in, a partition mounted; an order from before this window was opened, followed to its end.
    Timer {
        running: true
        repeat: true
        interval: root.busy !== "" && !work.running ? 1000 : 10000
        onTriggered: root.refresh()
    }
}
