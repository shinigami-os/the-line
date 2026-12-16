pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// What the cheat sheet (SUPER+F1) shows, read live so it is always the real thing (foot, the shells and yazi each have a
// service of their own: CheatsheetFoot, CheatsheetZsh, CheatsheetFish, CheatsheetYazi):
//   Desktop  Hyprland's binds (hyprctl binds -j), grouped by the "Group: what it does" of their desc,
//            and the touchpad gestures from the session config and ~/.config/the-line/hypr/custom.lua
//   foot     foot's own defaults (/etc/xdg/foot/foot.ini) with ~/.config/foot/foot.ini on top
//   zsh      the shell's key bindings (bindkey), for the editing commands worth knowing
//   fish     the same from fish's `bind`, in place of zsh when fish is the login shell
//   yazi     yazi's default keymap (built into the binary) with ~/.config/yazi/keymap.toml on top
// A tab only shows when there is something in it. Each tab: [{ group, rows: [{ keys: [[cap, ...], ...], text }] }]
Singleton {
    id: root

    property var desktop: []

    readonly property var tabs: [
        { name: "Desktop", groups: desktop },
        { name: "foot", groups: CheatsheetFoot.groups },
        { name: "zsh", groups: CheatsheetZsh.groups },
        { name: "fish", groups: CheatsheetFish.groups },
        { name: "yazi", groups: CheatsheetYazi.groups }
    ].concat(Addons.sheets).filter(t => t.groups.length > 0)

    property double dotfilesRead: 0

    function refresh() {
        HyprIpc.json("j/binds", reply => {
            try {
                if (reply)
                    root.buildDesktop(reply);
            } catch (e) {
                console.warn("cheatsheet: binds", e);
            }
        });
        // the shell's keys (a whole interactive zsh or fish, its config and all) and yazi's (a scan of its binary) only change when you edit
        // your dotfiles: read at the first open, and again after ten minutes, not at every open of the sheet.
        if (Date.now() - dotfilesRead > 600000) {
            dotfilesRead = Date.now();
            CheatsheetZsh.refresh();
            CheatsheetFish.refresh();
            CheatsheetYazi.refresh();
        }
        CheatsheetFoot.refresh();
        sessionConfig.reload();
        customConfig.reload();
    }

    // ------------------------------------------------------------------ Hyprland

    readonly property var keyNames: ({
        "Return": "Enter", "Escape": "Esc", "space": "Space", "Space": "Space", "semicolon": ";", "Print": "Print",
        "Left": "←", "Right": "→", "Up": "↑", "Down": "↓", "End": "End", "Home": "Home", "Delete": "Delete",
        "Super_L": "Super", "mouse_up": "Scroll up", "mouse_down": "Scroll down",
        "mouse:272": "Left drag", "mouse:273": "Right drag",
        "XF86AudioRaiseVolume": "Volume +", "XF86AudioLowerVolume": "Volume −", "XF86AudioMute": "Mute",
        "XF86AudioPlay": "Play", "XF86AudioPause": "Pause", "XF86AudioNext": "Next", "XF86AudioPrev": "Previous",
        "XF86MonBrightnessUp": "Brightness +", "XF86MonBrightnessDown": "Brightness −", "XF86PowerOff": "Power button"
    })

    function keyName(key) {
        const code = key.match(/^code:(\d+)$/);
        if (code) {
            const n = Number(code[1]) - 9;   // keycodes 10..19 are the 1..0 row
            return n >= 1 && n <= 10 ? String(n % 10) : key;
        }
        if (keyNames[key] !== undefined)
            return keyNames[key];
        // a mouse button bound like a key (Settings > Shortcuts)
        const button = key.match(/^mouse:(\d+)$/);
        if (button)
            return ({ 274: "Middle button", 275: "Back button", 276: "Forward button" })[button[1]] ?? "Mouse button " + (Number(button[1]) - 271);
        return key.length === 1 ? key.toUpperCase() : key;
    }

    // Binds made with "code:N" come back with an empty key (and, from Lua, a keycode of 0).
    function keyOf(b) {
        return (b.key ?? "") === "" && b.keycode ? "code:" + b.keycode : (b.key ?? "");
    }

    function capsOf(b) {
        const caps = [];
        const mods = [[64, "Super"], [4, "Ctrl"], [8, "Alt"], [1, "Shift"]];
        for (const [bit, name] of mods)
            if ((b.modmask & bit) && !(b.key === "Super_L" && name === "Super"))
                caps.push(name);
        caps.push(keyName(keyOf(b)) + (b.key === "Super_L" && b.release ? " (tap)" : ""));
        return caps;
    }

    function buildDesktop(list) {
        const groups = {};
        const order = [];
        const add = (group, text, caps) => {
            if (!groups[group]) {
                groups[group] = { group: group, rows: [], byText: {} };
                order.push(group);
            }
            const g = groups[group];
            if (g.byText[text] === undefined) {
                g.byText[text] = g.rows.length;
                g.rows.push({ keys: [], text: text });
            }
            g.rows[g.byText[text]].keys.push(caps);
        };
        for (const b of list) {
            const desc = b.description ?? "";
            if (desc === "")
                continue;
            const m = desc.match(/^([^:]+):\s*(.*)$/);
            const group = m ? m[1] : "Apps";
            let text = m ? m[2] : desc.replace(/^Launch\s+/, "");
            text = text.charAt(0).toUpperCase() + text.slice(1);
            let caps = capsOf(b);
            // Ten binds that differ only by their number (workspaces): one row, "1 – 0".
            const num = text.match(/^(.*?)\s(\d+)(\s.*)?$/);
            const k = keyOf(b);
            if (num && (k === "" || /^code:\d+$/.test(k))) {
                text = num[1] + " 1 – 10" + (num[3] ?? "");
                caps = caps.slice(0, -1).concat("1 – 0");
            }
            const key = caps.join("+");
            const g = groups[group];
            const existing = g ? g.rows[g.byText[text]] : null;
            if (existing && existing.keys.some(k => k.join("+") === key))
                continue;
            add(group, text, caps);
        }
        // Touchpad gestures, from the configs.
        for (const gst of gestures())
            add("Touchpad", gst.text, [gst.fingers + " fingers", gst.direction]);
        const preferred = ["The Line", "Apps", "Windows", "Workspaces", "Resize mode", "Session", "Volume and brightness", "Media", "Screenshots and tools", "Touchpad"];
        order.sort((a, b) => (preferred.indexOf(a) + 1 || 99) - (preferred.indexOf(b) + 1 || 99));
        desktop = order.map(name => ({ group: name, rows: groups[name].rows.map(r => ({ keys: r.keys, text: r.text })) }));
    }

    readonly property var gestureActions: ({
        "workspace": "Switch workspace", "fullscreen": "Fullscreen", "move": "Move the window",
        "resize": "Resize the window", "float": "Float / tile", "close": "Close the window", "special": "Scratchpad"
    })

    function gestures() {
        const out = [];
        const re = /hl\.gesture\(\{\s*fingers\s*=\s*(\d+)\s*,\s*direction\s*=\s*"(\w+)"\s*,\s*action\s*=\s*"(\w+)"/g;
        for (const text of [sessionConfig.text(), customConfig.text()]) {
            let m;
            while ((m = re.exec(text)) !== null)
                out.push({ fingers: m[1], direction: m[2], text: gestureActions[m[3]] ?? m[3] });
        }
        return out;
    }

    FileView {
        id: sessionConfig
        path: Qt.resolvedUrl("../session/hyprland.lua").toString().replace("file://", "")
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: customConfig
        path: Quickshell.env("HOME") + "/.config/the-line/hypr/custom.lua"
        blockLoading: true
        printErrors: false
    }
}
