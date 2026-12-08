pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Floating windows (SUPER+ALT+Space goes through here).
//   Floating one: it takes the size the settings app floats at (defaultW x defaultH, session/hyprland.lua), centred on
//   its screen, instead of filling it; or, for an app floated before, it goes back to that app's last size and place.
//   The apps you float are remembered with their size and position (on their screen) as Hyprland window rules in
//   ~/.config/the-line/hypr/floating.lua: their next window opens floating, in place. Tiling one again stops that
//   (it opens tiled), but its last floating size and place are kept (sizes): floating it again brings them back.
Singleton {
    id: root

    property var memory: ({})   // class -> { w, h, x, y } (x, y on the window's screen)
    property var sizes: ({})    // class -> { w, h, x, y }: the last floating geometry of every app floated, tiled again or not
    // The settings app's floating size (the rule in session/hyprland.lua): every window floats at it the first time.
    readonly property int defaultW: 1120
    readonly property int defaultH: 740
    property bool dirty: false
    property string lastRules: ""
    // The Line's own windows with a fixed floating rule (session/hyprland.lua): never remembered over it.
    readonly property var fixed: ["the-line-settings"]
    readonly property string rulesPath: Quickshell.env("HOME") + "/.config/the-line/hypr/floating.lua"

    function toggle() {
        HyprIpc.json("j/activewindow", win => {
            if (win && win.address)
                root.apply(win);
        });
    }

    // Settings > Workspaces: forget an app, its next window opens tiled.
    function forget(cls) {
        // This singleton starts on first use: called before its file has loaded, read the file now.
        let mem = memory;
        if (mem[cls] === undefined) {
            try {
                mem = JSON.parse(state.text() || "{}");
            } catch (e) {
                mem = {};
            }
        }
        let known = sizes;
        try {
            known = JSON.parse(sizeFile.text() || "{}");
        } catch (e) {}
        if (mem[cls] === undefined && known[cls] === undefined)
            return;
        sizes = known;
        const m = Object.assign({}, mem);
        delete m[cls];
        memory = m;
        const z = Object.assign({}, sizes);
        delete z[cls];
        sizes = z;
        save(true);
        maybeReload(cls);
    }

    function monitorOf(id) {
        return Hyprland.monitors.values.find(m => m.id === id) ?? null;
    }

    function apply(win) {
        const cls = win.class ?? "";
        const target = "window = \"address:" + win.address + "\"";
        if (win.floating) {
            // its geometry now, for the next time it floats
            if (cls !== "" && fixed.indexOf(cls) < 0) {
                const fmon = monitorOf(win.monitor);
                const z = Object.assign({}, sizes);
                z[cls] = { w: win.size[0], h: win.size[1], x: win.at[0] - (fmon?.x ?? 0), y: win.at[1] - (fmon?.y ?? 0) };
                sizes = z;
                save(false);
            }
            Hyprland.dispatch("hl.dsp.window.float({ action = \"disable\", " + target + " })");
            if (memory[cls] !== undefined) {
                const m = Object.assign({}, memory);
                delete m[cls];
                memory = m;
                save(true);
            }
            return;
        }
        const mon = monitorOf(win.monitor);
        const mx = mon?.x ?? 0, my = mon?.y ?? 0;
        const known = memory[cls] ?? sizes[cls];
        // the screen's usable part (Hyprland lists what is reserved as left, top, right, bottom), in layout pixels
        const scale = mon?.scale || 1;
        const res = mon?.lastIpcObject?.reserved ?? [0, 0, 0, 0];
        const areaW = (mon?.width ?? win.size[0]) / scale - res[0] - res[2];
        const areaH = (mon?.height ?? win.size[1]) / scale - res[1] - res[3];
        const w = known ? known.w : Math.min(defaultW, Math.round(areaW - 40));
        const h = known ? known.h : Math.min(defaultH, Math.round(areaH - 40));
        const x = known ? mx + known.x : Math.round(mx + res[0] + (areaW - w) / 2);
        const y = known ? my + known.y : Math.round(my + res[1] + (areaH - h) / 2);
        Hyprland.dispatch("hl.dsp.window.float({ action = \"enable\", " + target + " })");
        Hyprland.dispatch("hl.dsp.window.resize({ x = " + w + ", y = " + h + ", " + target + " })");
        Hyprland.dispatch("hl.dsp.window.move({ x = " + x + ", y = " + y + ", " + target + " })");
        if (cls !== "" && fixed.indexOf(cls) < 0) {
            const m = Object.assign({}, memory);
            m[cls] = { w: w, h: h, x: x - mx, y: y - my };
            memory = m;
            const z = Object.assign({}, sizes);
            z[cls] = m[cls];
            sizes = z;
            save(true);
        }
    }

    function save(now) {
        const lines = ["-- Written by The Line: the apps you set floating, with their last size and place on their screen.",
            "-- Tile an app again (SUPER+ALT+Space) and it leaves this list. Edits here are replaced: forget an app in Settings > Workspaces."];
        for (const cls in memory) {
            const g = memory[cls];
            // "W H" and "X Y", space-separated (with a comma Hyprland ignores them); move is on the window's screen.
            lines.push("hl.window_rule({ match = { class = " + Lua.classPattern(cls) + " }, float = true, size = \""
                + g.w + " " + g.h + "\", move = \"" + g.x + " " + g.y + "\" })");
        }
        const text = lines.join("\n") + "\n";
        if (text !== lastRules) {
            lastRules = text;
            rules.setText(text);
            dirty = true;
        }
        state.setText(JSON.stringify(memory));
        sizeFile.setText(JSON.stringify(sizes));
    }

    // Hyprland reads the rules when it loads its config: reload it when an app it should now remember closes.
    function maybeReload(cls) {
        if (dirty) {
            dirty = false;
            HyprIpc.send("reload");
        }
    }

    // The focused window, fresh from Hyprland.

    // Keep the remembered apps' size and place up to date while they float (moved or resized by hand).
    function follow() {
        if (followBusy)
            return;
        followBusy = true;
        HyprIpc.json("j/clients", clientList => {
            followBusy = false;
            if (!clientList)
                return;
            let changed = false;
            const m = Object.assign({}, root.memory);
            try {
                for (const c of clientList) {
                    if (!c.floating || m[c.class] === undefined || c.fullscreen)
                        continue;
                    const mon = root.monitorOf(c.monitor);
                    const g = { w: c.size[0], h: c.size[1], x: c.at[0] - (mon?.x ?? 0), y: c.at[1] - (mon?.y ?? 0) };
                    const o = m[c.class];
                    if (o.w !== g.w || o.h !== g.h || o.x !== g.x || o.y !== g.y) {
                        m[c.class] = g;
                        changed = true;
                    }
                }
            } catch (e) {}
            if (changed) {
                root.memory = m;
                root.sizes = Object.assign({}, root.sizes, m);
                root.save(false);
            }
        });
    }

    property bool followBusy: false

    // Only while one of the remembered apps has a window: otherwise there is nothing to follow.
    Timer {
        running: Object.keys(root.memory).length > 0 && Hyprland.toplevels.values.some(t => root.memory[t.lastIpcObject?.class] !== undefined)
        repeat: true
        interval: 1500
        onTriggered: root.follow()
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name === "closewindow")
                root.maybeReload();
            // a window that loses focus was perhaps just resized: write its place down before anything else happens to it
            else if (event.name === "activewindowv2" && Object.keys(root.memory).length > 0)
                root.follow();
        }
    }

    FileView {
        id: state
        path: Quickshell.env("HOME") + "/.local/state/the-line/floating.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                root.memory = JSON.parse(text());
            } catch (e) {
                root.memory = {};
            }
        }
    }
    FileView {
        id: sizeFile
        path: Quickshell.env("HOME") + "/.local/state/the-line/floating-sizes.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                root.sizes = JSON.parse(text());
            } catch (e) {
                root.sizes = {};
            }
        }
    }
    FileView {
        id: rules
        path: root.rulesPath
        printErrors: false
    }
}
