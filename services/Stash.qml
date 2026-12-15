pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// The stash (working name): a floating window put away in one move, kept running out of sight, brought back to its old
// place on whichever screen and workspace you are on. One key, SUPER+S by default (the global the-line:stash, so any key
// or mouse button can hold it):
//   tap   on a floating window: it collapses to its centre and runs along a line into the pointer (a hidden special
//         workspace holds it meanwhile). Anywhere else: the container opens and stays until a click.
//   hold  the container opens at the pointer (Point): one line out of it for each window, aimed at the place that window
//         goes back to. Flick toward one and let go.
// Kept until logout: the list is in $XDG_RUNTIME_DIR, and a restarted shell finds its windows again in the workspace.
// The overlays that draw all this are modules/desktop/StashOverlay.qml, one per screen; they play `flight` and call back.
Singleton {
    id: root

    readonly property string workspace: "special:the-line-stash"
    readonly property string statePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/the-line-stash.json"

    // Put away, oldest first: { address (no 0x), cls, title, x, y, w, h, screen } (x, y on that screen, top-left).
    property var items: []

    // The container: the screen it is open on ("" when closed), how ("hold": letting go of the key picks; "tap": open
    // until a click), where it came out of the pointer (on that screen), its lines and the one picked so far.
    property string openScreen: ""
    property string mode: ""
    property point anchor: Qt.point(0, 0)
    property var entries: []     // [{ index, x, y, a, rect }]: index in items, the tile's centre, its angle, where it lands
    property int selected: -1    // in entries

    // A move being drawn: { id, kind: "away" | "back" | "empty", screen, item, rect, from, at }. The overlay of `screen`
    // plays it and calls hideNow / placeNow / landed.
    property var flight: null
    property int flights: 0

    // Where the pointer is (layout pixels), read from Hyprland every frame while a window runs into it, and while the
    // container is held open: a mouse button held for it keeps the pointer's events with the window under it, so the
    // overlay's own hover can't be the only way to see a flick.
    property point pointer: Qt.point(0, 0)
    readonly property bool following: (flight?.kind ?? "") === "away" || (openScreen !== "" && mode === "hold")
    onPointerChanged: {
        if (openScreen === "" || mode !== "hold")
            return;
        const g = screenGeo(openScreen);
        if (g)
            pointerAt(pointer.x - g.x, pointer.y - g.y);
    }

    // The tiles' distance from the pointer, the least angle between two lines, how far off a flick may head.
    readonly property int reach: 96
    readonly property real spread: 0.55
    readonly property real cone: Math.PI / 2
    readonly property int tileTop: 10 + Theme.tileHeight + 16

    // ------------------------------------------------------------------ the key

    property bool keyDown: false
    property bool held: false
    property bool used: false

    function press() {
        if (keyDown)
            return;
        keyDown = true;
        held = false;
        used = false;
        if (openScreen !== "") {
            close();
            used = true;
            return;
        }
        holdTimer.restart();
    }

    function release() {
        if (!keyDown)
            return;
        keyDown = false;
        holdTimer.stop();
        if (used)
            return;
        if (held) {
            if (openScreen !== "" && mode === "hold") {
                if (selected >= 0)
                    pick(selected);
                else
                    close();
            }
            return;
        }
        tap();
    }

    Timer {
        id: holdTimer
        interval: 180
        onTriggered: {
            if (!root.keyDown)
                return;
            root.held = true;
            root.open("hold");
        }
    }

    // A tap: the focused window when it floats, otherwise the container until a click.
    function tap() {
        if (flight)
            return;
        HyprIpc.json("j/activewindow", win => {
            if (win && win.address && win.floating && !win.fullscreen && !win.pinned && (win.workspace?.name ?? "") !== root.workspace)
                root.putAway(win);
            else
                root.open("tap");
        });
    }

    // ------------------------------------------------------------------ geometry

    // A screen in layout pixels, with what Hyprland keeps for bars (left, top, right, bottom).
    function screenGeo(name) {
        const s = Quickshell.screens.find(s => s.name === name);
        if (!s)
            return null;
        const m = Hyprland.monitors.values.find(m => m.name === name);
        return { name: name, x: s.x, y: s.y, w: s.width, h: s.height, res: m?.lastIpcObject?.reserved ?? [0, 0, 0, 0] };
    }

    function screenAt(x, y) {
        const s = Quickshell.screens.find(s => x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height);
        return s ? s.name : (Hyprland.focusedMonitor?.name ?? "");
    }

    // Where an item lands on screen g (on that screen): its old place, exactly, on its own screen; on another one the
    // same place, kept inside the part the bars leave.
    function target(it, g) {
        if (it.screen === g.name)
            return { x: it.x, y: it.y, w: it.w, h: it.h };
        const aw = g.w - g.res[0] - g.res[2], ah = g.h - g.res[1] - g.res[3];
        const w = Math.min(it.w, aw), h = Math.min(it.h, ah);
        return {
            x: Math.max(g.res[0], Math.min(it.x, g.w - g.res[2] - w)),
            y: Math.max(g.res[1], Math.min(it.y, g.h - g.res[3] - h)),
            w: w, h: h
        };
    }

    function angDiff(a, b) {
        const x = Math.abs(a - b) % (2 * Math.PI);
        return x > Math.PI ? 2 * Math.PI - x : x;
    }

    // One line per window, from p toward the centre of the place it goes back to. Lines closer than `spread` are pushed
    // apart, as little as needed. A place right under the pointer has no direction: it takes the one from the screen's
    // centre.
    function layout(g, p) {
        const slots = items.map((it, i) => {
            const r = target(it, g);
            const cx = r.x + r.w / 2, cy = r.y + r.h / 2;
            let a = Math.atan2(cy - p.y, cx - p.x);
            if (Math.hypot(cx - p.x, cy - p.y) < 40)
                a = Math.atan2(cy - g.h / 2, (cx - g.w / 2) || 1);
            return { index: i, a: a, rect: r };
        });
        if (slots.length > 1) {
            for (let pass = 0; pass < 30; pass++) {
                slots.sort((x, y) => x.a - y.a);
                for (let i = 0; i < slots.length; i++) {
                    const s1 = slots[i], s2 = slots[(i + 1) % slots.length];
                    let gap = s2.a - s1.a;
                    if (i === slots.length - 1)
                        gap += 2 * Math.PI;
                    if (gap < spread) {
                        const push = (spread - gap) / 2;
                        s1.a -= push;
                        s2.a += push;
                    }
                }
            }
        }
        return slots.map(s => ({
            index: s.index, a: s.a, rect: s.rect,
            x: Math.max(22, Math.min(g.w - 22, p.x + Math.cos(s.a) * reach)),
            y: Math.max(tileTop, Math.min(g.h - 22, p.y + Math.sin(s.a) * reach))
        }));
    }

    // ------------------------------------------------------------------ the container

    function open(how) {
        if (flight || openScreen !== "")
            return;
        HyprIpc.json("j/cursorpos", p => {
            if (!p || root.flight || root.openScreen !== "")
                return;
            // the key let go before Hyprland answered: a hold that never was
            if (how === "hold" && !root.keyDown)
                return;
            const g = root.screenGeo(root.screenAt(p.x, p.y));
            if (!g)
                return;
            const at = Qt.point(p.x - g.x, p.y - g.y);
            if (root.items.length === 0) {
                root.fly({ kind: "empty", screen: g.name, at: at });
                return;
            }
            UiState.close();
            root.anchor = at;
            root.entries = root.layout(g, at);
            root.selected = -1;
            root.mode = how;
            root.openScreen = g.name;
        });
    }

    function close() {
        openScreen = "";
        mode = "";
        selected = -1;
    }

    // The pointer moved over the open container (on its screen). Past a few pixels from where it came out, the line
    // closest in direction is picked (a flick splits the circle between the lines), unless the pointer heads away from
    // all of them (more than `cone` off the nearest): that lets go of the pick. The pick stays while the pointer rests.
    function pointerAt(x, y) {
        if (openScreen === "")
            return;
        const dx = x - anchor.x, dy = y - anchor.y;
        // over a tile: that one
        const over = entries.findIndex(e => Math.abs(x - e.x) <= 17 && Math.abs(y - e.y) <= 17);
        if (over >= 0) {
            selected = over;
            return;
        }
        if (Math.hypot(dx, dy) < 14)
            return;
        const a = Math.atan2(dy, dx);
        let best = -1, bd = 1e9;
        entries.forEach((e, i) => {
            const d = angDiff(a, Math.atan2(e.y - anchor.y, e.x - anchor.x));
            if (d < bd) {
                bd = d;
                best = i;
            }
        });
        selected = bd <= cone ? best : -1;
    }

    // A click on the open container: a tile brings its window back, anywhere else closes it.
    function clickAt(x, y) {
        const over = entries.findIndex(e => Math.abs(x - e.x) <= 17 && Math.abs(y - e.y) <= 17);
        if (over >= 0)
            pick(over);
        else
            close();
    }

    // Arrows step through the lines, Enter picks, Esc closes.
    function key(event) {
        const n = entries.length;
        if (n === 0)
            return false;
        const k = event.key;
        if (k === Qt.Key_Right || k === Qt.Key_Down || k === Qt.Key_Tab) {
            selected = (selected + 1) % n;
            return true;
        }
        if (k === Qt.Key_Left || k === Qt.Key_Up || k === Qt.Key_Backtab) {
            selected = selected < 0 ? n - 1 : (selected - 1 + n) % n;
            return true;
        }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter) && selected >= 0) {
            pick(selected);
            return true;
        }
        if (k === Qt.Key_Escape) {
            close();
            return true;
        }
        return false;
    }

    // ------------------------------------------------------------------ away and back

    function fly(f) {
        flights++;
        f.id = flights;
        flight = f;
        watchdog.restart();
        return f.id;
    }

    // keepFocus: the keyboard stays where it is (a window that just opened has it), instead of going to the window under
    // the pointer.
    function putAway(win, keepFocus) {
        const addr = String(win.address).replace(/^0x/, "");
        if (items.some(it => it.address === addr))
            return;
        const g = screenGeo(screenAt(win.at[0] + win.size[0] / 2, win.at[1] + win.size[1] / 2));
        if (!g)
            return;
        const it = {
            address: addr, cls: win.class ?? "", title: win.title ?? "",
            x: win.at[0] - g.x, y: win.at[1] - g.y, w: win.size[0], h: win.size[1], screen: g.name
        };
        close();
        // the pointer, before the first frame
        HyprIpc.json("j/cursorpos", p => {
            if (p)
                root.pointer = Qt.point(p.x, p.y);
            root.fly({ kind: "away", screen: g.name, item: it, rect: { x: it.x, y: it.y, w: it.w, h: it.h }, keepFocus: keepFocus === true });
        });
    }

    function pick(i) {
        const e = entries[i];
        if (!e || flight)
            return;
        const it = items[e.index];
        const g = screenGeo(openScreen);
        close();
        if (!it || !g)
            return;
        fly({ kind: "back", screen: g.name, item: it, rect: e.rect, from: { x: e.x - 16, y: e.y - 16, w: 32, h: 32 } });
    }

    // The overlay has its picture of the window: out of sight now, in the hidden workspace. Without its own animation
    // (the overlay draws it leaving), and the pointer "moved" where it is so the window under it takes the focus (unless
    // the keyboard is to stay where it is).
    function hideNow(id) {
        if (flight?.id !== id || flight.hidden)
            return;
        const it = flight.item;
        flight.hidden = true;
        items = items.concat([it]);
        save();
        lua("local w = " + Lua.str("address:0x" + it.address)
            + " hl.dispatch(hl.dsp.window.set_prop({ window = w, prop = \"no_anim\", value = \"true\" }))"
            + " hl.dispatch(hl.dsp.window.move({ workspace = " + Lua.str(workspace) + ", follow = false, window = w }))"
            + (flight.keepFocus ? "" : " local c = hl.get_cursor_pos() if c then hl.dispatch(hl.dsp.cursor.move({ x = c.x, y = c.y })) end"));
    }

    // The frame has grown to the old place: the window goes there, on the workspace this screen shows, focused (focusing
    // warps the pointer: it is put back where it was in the same call, so it never moves on screen).
    function placeNow(id) {
        if (flight?.id !== id || flight.placed)
            return;
        flight.placed = true;
        const it = flight.item, r = flight.rect;
        const g = screenGeo(flight.screen);
        const ws = Hyprland.monitors.values.find(m => m.name === flight.screen)?.activeWorkspace?.id ?? 1;
        items = items.filter(x => x.address !== it.address);
        save();
        if (!g)
            return;
        lua("local w = " + Lua.str("address:0x" + it.address) + " local c = hl.get_cursor_pos()"
            + " hl.dispatch(hl.dsp.window.move({ workspace = " + ws + ", follow = false, window = w }))"
            + " hl.dispatch(hl.dsp.window.resize({ x = " + Math.round(r.w) + ", y = " + Math.round(r.h) + ", window = w }))"
            + " hl.dispatch(hl.dsp.window.move({ x = " + Math.round(g.x + r.x) + ", y = " + Math.round(g.y + r.y) + ", window = w }))"
            + " hl.dispatch(hl.dsp.focus({ window = w }))"
            + " if c then hl.dispatch(hl.dsp.cursor.move({ x = c.x, y = c.y })) end"
            + " hl.dispatch(hl.dsp.window.set_prop({ window = w, prop = \"no_anim\", value = \"unset\" }))");
    }

    function landed(id) {
        if (flight?.id !== id)
            return;
        watchdog.stop();
        flight = null;
    }

    // An overlay that never plays the move (its screen has no line, a shell reload): the window still goes where it was
    // going.
    Timer {
        id: watchdog
        interval: 2000
        onTriggered: {
            const f = root.flight;
            if (!f)
                return;
            if (f.kind === "away")
                root.hideNow(f.id);
            else if (f.kind === "back")
                root.placeNow(f.id);
            root.flight = null;
        }
    }

    function lua(body) {
        HyprIpc.send("dispatch function() " + body + " end");
    }

    // ------------------------------------------------------------------ away by itself

    // A floating window that opens a tiled one on its own workspace goes away by itself (Settings > Workspaces, on by
    // default): the new window would open under it. Opened by it means: it had the keyboard when the new one appeared.
    // (The processes can't tell: an app already running, a browser, an office suite, opens the window from its own
    // process, not as a child of the file manager.)
    property string activeNow: ""      // the window with the keyboard (Hyprland's activewindowv2, no 0x)
    property string activeBefore: ""   // the one before it

    function windowOpened(addr) {
        if (!Config.stashAuto)
            return;
        // Hyprland usually focuses the new window before it says it opened
        const opener = activeNow === addr ? activeBefore : activeNow;
        if (opener === "" || opener === addr || items.some(it => it.address === opener))
            return;
        HyprIpc.json("j/clients", clients => {
            if (!clients)
                return;
            const find = a => clients.find(c => String(c.address).replace(/^0x/, "") === a);
            const win = find(addr), from = find(opener);
            if (!win || !from || win.floating || !from.floating || from.fullscreen || from.pinned)
                return;
            if (win.workspace?.id !== from.workspace?.id || (from.workspace?.name ?? "").startsWith("special:"))
                return;
            autoRetry.win = from;
            autoRetry.keepFocus = root.activeNow === addr;
            if (root.flight)
                autoRetry.restart();   // another window still on its way: right after it
            else
                autoRetry.go();
        });
    }

    Timer {
        id: autoRetry

        property var win: null
        property bool keepFocus: false

        function go() {
            const w = win;
            win = null;
            if (w && !root.flight)
                root.putAway(w, keepFocus);
        }

        interval: 600
        onTriggered: go()
    }

    // ------------------------------------------------------------------ keeping the list

    function save() {
        state.setText(JSON.stringify({ items: items }));
    }

    // At start: the list from before a restart, checked against the windows really in the workspace; a window found
    // there without an entry keeps its place as Hyprland has it.
    function restore() {
        let saved = [];
        try {
            saved = JSON.parse(state.text() || "{}").items ?? [];
        } catch (e) {}
        HyprIpc.json("j/clients", clients => {
            if (!clients)
                return;
            const inside = clients.filter(c => (c.workspace?.name ?? "") === root.workspace);
            const kept = [];
            for (const c of inside) {
                const addr = String(c.address).replace(/^0x/, "");
                const old = saved.find(it => it.address === addr);
                if (old) {
                    kept.push(old);
                    continue;
                }
                const g = root.screenGeo(root.screenAt(c.at[0] + c.size[0] / 2, c.at[1] + c.size[1] / 2))
                    ?? root.screenGeo(Quickshell.screens[0]?.name ?? "");
                if (g)
                    kept.push({ address: addr, cls: c.class ?? "", title: c.title ?? "", x: c.at[0] - g.x, y: c.at[1] - g.y, w: c.size[0], h: c.size[1], screen: g.name });
            }
            kept.sort((a, b) => saved.findIndex(s => s.address === a.address) - saved.findIndex(s => s.address === b.address));
            root.items = kept;
            root.save();
        });
    }

    FileView {
        id: state
        path: root.statePath
        blockLoading: true
        printErrors: false
    }

    Component.onCompleted: restore()

    // A window closed while put away (the app quit by itself), or taken out of the workspace by something else.
    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name === "activewindowv2") {
                if (event.data !== root.activeNow) {
                    root.activeBefore = root.activeNow;
                    root.activeNow = event.data;
                }
            } else if (event.name === "openwindow") {
                root.windowOpened(event.data.split(",")[0]);
            } else if (event.name === "closewindow") {
                if (root.items.some(it => it.address === event.data)) {
                    root.items = root.items.filter(it => it.address !== event.data);
                    root.save();
                    if (root.openScreen !== "")
                        root.close();
                }
            } else if (event.name === "movewindowv2") {
                const [addr, , name] = event.data.split(",");
                if (name !== root.workspace && root.items.some(it => it.address === addr)) {
                    root.items = root.items.filter(it => it.address !== addr);
                    root.save();
                }
            }
        }
    }

    // ------------------------------------------------------------------ the pointer, while a window runs into it

    Timer {
        running: root.following
        repeat: true
        interval: 16
        onTriggered: {
            if (!sock.connected)
                sock.connected = true;
        }
    }

    property string reply: ""

    Socket {
        id: sock

        path: Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") + "/.socket.sock"
        onConnectedChanged: {
            if (connected) {
                root.reply = "";
                write("j/cursorpos");
                flush();
            }
        }
        parser: SplitParser {
            onRead: data => {
                root.reply += data;
                if (!root.reply.includes("}"))
                    return;
                try {
                    const p = JSON.parse(root.reply);
                    root.pointer = Qt.point(p.x, p.y);
                } catch (e) {}
                sock.connected = false;
            }
        }
    }
}
