pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Updates > What's new: the changelog of each of Kira's own tools, from github.com/shinigami-os/kira-changelogs
// (one file per tool). Read when the page is opened, once per run; the last copy is kept in ~/.cache/the-line/changelogs for
// when there is no internet. An entry says the same thing twice: `plain` for everyone, `technical` for who wants the details.
Singleton {
    id: root

    readonly property string from: Quickshell.env("THE_LINE_CHANGELOGS") || "https://raw.githubusercontent.com/shinigami-os/kira-changelogs/main"
    property bool wanted: false     // a page that needs them is on screen
    property bool fetched: false
    property var entries: ({})      // tool id -> [{ date, release, plain, technical }], newest first
    readonly property bool empty: Object.keys(entries).length === 0

    // An add-on's row is there once the add-on is.
    readonly property var tools: SettingsSections.tools.filter(t => !t.addon || Updates.versions[t.id] !== undefined)

    onWantedChanged: if (wanted && !fetched) fetch.running = true

    // Versions ("26.12-11") and days ("2026-12-22") both compare number by number.
    function compare(a, b) {
        const x = String(a).split(/\D+/).map(Number);
        const y = String(b).split(/\D+/).map(Number);
        for (let i = 0; i < Math.max(x.length, y.length); i++) {
            const d = (x[i] ?? 0) - (y[i] ?? 0);
            if (d !== 0)
                return d;
        }
        return 0;
    }

    function here(id, entry) {
        const have = Updates.versions[id];
        return have !== undefined && compare(entry.release ?? entry.date, have) <= 0;
    }

    // Installed since you last read this changelog.
    function isNew(id, entry) {
        const seen = Config.changelogSeen[id];
        return here(id, entry) && seen !== undefined && compare(entry.release ?? entry.date, seen) > 0;
    }

    function news(id) {
        return (entries[id] ?? []).filter(e => isNew(id, e)).length;
    }

    function coming(id) {
        return (entries[id] ?? []).filter(e => !here(id, e)).length;
    }

    // A version that moved with nothing to say about it is read already.
    function settle() {
        if (empty)
            return;
        for (const id of Updates.unread)
            if (news(id) === 0)
                Updates.seen(id);
    }

    Process {
        id: fetch
        command: ["sh", "-c", `
            from=$1; shift; dir="\${XDG_CACHE_HOME:-$HOME/.cache}/the-line/changelogs"
            mkdir -p "$dir" && cd "$dir" || exit 0
            for id in "$@"; do
                { curl -fsS --max-time 10 --max-filesize 1000000 -o "$id.new" "$from/$id.json" && mv "$id.new" "$id.json"; } 2>/dev/null &
            done
            wait
            for id in "$@"; do [ -f "$id.json" ] && printf '\x1e%s\n' "$id" && cat "$id.json"; done`, "sh", root.from].concat(SettingsSections.tools.map(t => t.id))
        stdout: StdioCollector {
            onStreamFinished: {
                const out = {};
                for (const part of text.split("\x1e").slice(1)) {
                    const cut = part.indexOf("\n");
                    try {
                        out[part.slice(0, cut)] = JSON.parse(part.slice(cut)).entries.filter(e => e.date && Array.isArray(e.plain));
                    } catch (e) {
                        console.warn("changelog " + part.slice(0, cut) + " can't be read");
                    }
                }
                root.entries = out;
                root.fetched = !root.empty;
                root.settle();
            }
        }
    }
}
