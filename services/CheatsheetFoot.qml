pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// The cheat sheet's foot tab (services/Cheatsheet.qml): foot's own defaults (/etc/xdg/foot/foot.ini) with
// ~/.config/foot/foot.ini on top.
Singleton {
    id: root

    property var groups: []   // [{ group, rows: [{ keys: [[cap, ...], ...], text }] }]

    function refresh() {
        footDefaults.reload();
        footUser.reload();
        buildFoot();
    }

    readonly property var footActions: ({
        "clipboard-copy": ["Clipboard", "Copy"], "clipboard-paste": ["Clipboard", "Paste"],
        "primary-paste": ["Clipboard", "Paste the selection"],
        "search-start": ["Search", "Search the scrollback"],
        "scrollback-up-page": ["Scroll", "Page up"], "scrollback-down-page": ["Scroll", "Page down"],
        "scrollback-up-half-page": ["Scroll", "Half a page up"], "scrollback-down-half-page": ["Scroll", "Half a page down"],
        "scrollback-up-line": ["Scroll", "One line up"], "scrollback-down-line": ["Scroll", "One line down"],
        "scrollback-home": ["Scroll", "To the top"], "scrollback-end": ["Scroll", "To the bottom"],
        "prompt-prev": ["Commands", "Previous command"], "prompt-next": ["Commands", "Next command"],
        "font-increase": ["Text", "Bigger"], "font-decrease": ["Text", "Smaller"], "font-reset": ["Text", "Normal size"],
        "spawn-terminal": ["Window", "New terminal here"], "fullscreen": ["Window", "Fullscreen"],
        "show-urls-launch": ["Links", "Open a link"], "show-urls-copy": ["Links", "Copy a link"],
        "unicode-input": ["Text", "Type a unicode character"]
    })

    // Bytes sent by [text-bindings] that have a meaning worth showing.
    readonly property var footTexts: ({
        "\\x03": ["Commands", "Interrupt (Ctrl+C)"], "\\x17": ["Editing", "Delete the previous word"],
        "\\x1bd": ["Editing", "Delete the next word"]
    })

    function footKeys(value) {
        return value.replace(/\[[^\]]*\]/g, "").replace(/#.*$/, "").trim().split(/\s+/)
            .filter(k => k !== "" && k !== "none" && !k.startsWith("XF86"))
            .map(k => k.split("+").map(p => ({ "Control": "Ctrl", "Page_Up": "Page Up", "Page_Down": "Page Down", "BackSpace": "Backspace", "KP_Add": "Num +", "KP_Subtract": "Num −", "KP_0": "Num 0", "plus": "+", "minus": "−", "equal": "=", "Up": "↑", "Down": "↓" }[p] ?? (p.length === 1 ? p.toUpperCase() : p))));
    }

    // Reads an ini file's [section]; `commented` also takes "# key=value" lines (foot's defaults file).
    function iniSection(text, section, commented) {
        const out = {};
        let inside = false;
        for (let line of text.split("\n")) {
            line = line.trim();
            if (line.startsWith("[")) {
                inside = line === "[" + section + "]";
                continue;
            }
            if (!inside)
                continue;
            if (commented && line.startsWith("#"))
                line = line.replace(/^#\s*/, "");
            else if (line.startsWith("#") || line.startsWith(";"))
                continue;
            const eq = line.indexOf("=");
            if (eq > 0)
                out[line.slice(0, eq).trim()] = line.slice(eq + 1).trim();
        }
        return out;
    }

    function buildFoot() {
        const defaults = footDefaults.text();
        if (defaults === "") {
            root.groups = [];
            return;
        }
        const user = footUser.text();
        const keys = Object.assign(iniSection(defaults, "key-bindings", true), iniSection(user, "key-bindings", false));
        const texts = iniSection(user, "text-bindings", false);
        const groups = {};
        const order = [];
        const add = (g, text, caps) => {
            if (caps.length === 0)
                return;
            if (!groups[g]) {
                groups[g] = [];
                order.push(g);
            }
            groups[g].push({ keys: caps, text: text });
        };
        for (const action in footActions)
            if (keys[action] !== undefined)
                add(footActions[action][0], footActions[action][1], footKeys(keys[action]));
        for (const bytes in texts)
            if (footTexts[bytes])
                add(footTexts[bytes][0], footTexts[bytes][1], footKeys(texts[bytes]));
        root.groups = order.map(g => ({ group: g, rows: groups[g] }));
    }

    FileView {
        id: footDefaults
        path: "/etc/xdg/foot/foot.ini"
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: footUser
        path: Quickshell.env("HOME") + "/.config/foot/foot.ini"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: {
            reload();
            root.buildFoot();
        }
    }
}
