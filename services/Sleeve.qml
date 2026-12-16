pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Sleeve: a floating window put away in one move, kept running out of sight, brought back to its old
// place on whichever screen and workspace you are on. One key, SUPER+S by default (the global the-line:sleeve, so any key
// or mouse button can hold it):
//   tap   on a floating window: it collapses to its centre and runs along a line into the pointer (a hidden special
//         workspace holds it meanwhile). Anywhere else: the container opens and stays until a click.
//   hold  the container opens at the pointer (Point): one line out of it for each window, aimed at the place that window
//         goes back to. Flick toward one and let go.
//   files dragged from any app, with the key pressed on the way, are caught by a thread that drops from the pointer;
//         in the open container they hang on that thread, straight down (up near the bottom edge), newest first, five
//         at a time (the wheel or the arrows for the others). Drag one off it into any app; Delete takes it off.
// Kept until logout: the list is in $XDG_RUNTIME_DIR, and a restarted shell finds its windows again in the workspace.
// Files are copied into $XDG_RUNTIME_DIR/the-line/sleeve (memory) up to 64 MB, kept as a link above that.
// The overlays that draw all this are modules/desktop/SleeveOverlay.qml, one per screen; they play `flight` and call back.
Singleton {
    id: root

    readonly property string workspace: "special:the-line-sleeve"
    readonly property string statePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/the-line-sleeve.json"

    // Put away, oldest first. A window: { address (no 0x), cls, title, x, y, w, h, screen } (x, y on that screen,
    // top-left). A file: { kind: "file", id, name, path (in fileDir), source, bytes (-1 for a folder), link, gone, pending }.
    property var items: []
    readonly property var windows: items.filter(it => it.kind !== "file")
    readonly property var files: items.filter(it => it.kind === "file").reverse()   // newest first

    readonly property string fileDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/the-line/sleeve"
    readonly property real copyLimit: 64 * 1024 * 1024

    // The container: the screen it is open on ("" when closed), how ("hold": letting go of the key picks; "tap": open
    // until a click), where it came out of the pointer (on that screen), its lines and the one picked so far.
    property string openScreen: ""
    property string mode: ""
    property point anchor: Qt.point(0, 0)
    property var entries: []     // [{ item, x, y, a, rect }]: a window, its tile's centre, its angle, where it lands
    property int selected: -1    // in entries
    // The files' thread: which way it hangs (1 down, -1 up), which side the names are on (1 right, -1 left), how far it
    // is scrolled, and what is picked on it (the thread itself, or one file by its id).
    property int threadDir: 1
    property int threadSide: 1
    property int offset: 0
    property bool threadPicked: false
    property string pickedFile: ""
    readonly property bool threadLit: threadPicked || pickedFile !== ""
    readonly property int maxShown: 5
    readonly property int threadLead: 22
    readonly property int threadStep: 34
    // A file being dragged out of the thread: the overlay lets go of the pointer meanwhile, so the drop lands in the
    // window under it.
    property bool dragOut: false

    // A move being drawn: { id, kind: "away" | "back" | "empty", screen, item, rect, from, at }. The overlay of `screen`
    // plays it and calls hideNow / placeNow / landed.
    property var flight: null
    property int flights: 0

    // Where the pointer is (layout pixels), read from Hyprland every frame while a window runs into it, and while the
    // container is held open: a mouse button held for it keeps the pointer's events with the window under it, so the
    // overlay's own hover can't be the only way to see a flick.
    property point pointer: Qt.point(0, 0)
    readonly property bool following: ["away", "caught"].includes(flight?.kind ?? "") || (openScreen !== "" && mode === "hold") || catchScreen !== ""
    onPointerChanged: {
        if (openScreen === "" || mode !== "hold")
            return;
        const g = screenGeo(openScreen);
        if (g)
            pointerAt(pointer.x - g.x, pointer.y - g.y);
    }

    // The tiles' distance from the pointer, the least angle between two lines, how far off a flick may head, and the
    // dead zone around where it came out (the pointer there picks nothing).
    readonly property int reach: 96
    readonly property int deadZone: 18
    readonly property real spread: 0.55
    readonly property real cone: Math.PI / 2
    readonly property int tileTop: 10 + Theme.tileHeight + 16
    // The thread's room, as angles from it: the names' side up to just below the horizontal, a little on the other side.
    readonly property real roomFar: 1.51
    readonly property real roomNear: 0.55

    // ------------------------------------------------------------------ the key

    property bool keyDown: false
    property bool held: false
    property bool used: false
    property bool pendingTap: false

    function press() {
        if (keyDown)
            return;
        keyDown = true;
        held = false;
        used = false;
        pendingTap = false;
        if (openScreen !== "") {
            close();
            used = true;
            return;
        }
        if (catchScreen !== "") {
            endCatch();
            used = true;
            return;
        }
        holdTimer.restart();
        probe();
    }

    function release() {
        if (!keyDown)
            return;
        keyDown = false;
        holdTimer.stop();
        if (used)
            return;
        if (held) {
            if (openScreen !== "" && mode === "hold")
                letGo();
            return;
        }
        // a drag may still show up under the pointer: the tap waits for the end of that look
        if (probeScreen !== "")
            pendingTap = true;
        else
            tap();
    }

    // Letting go of a hold picks what the pointer aims at now (read once more from Hyprland): a window's line, the
    // thread, or a file on it. In the dead zone around the centre, nothing: the container closes.
    function letGo() {
        HyprIpc.json("j/cursorpos", p => {
            if (openScreen === "" || mode !== "hold")
                return;
            const g = screenGeo(openScreen);
            if (p && g)
                pointerAt(p.x - g.x, p.y - g.y);
            if (selected >= 0)
                pick(selected);
            else if (threadLit)
                mode = "tap";   // the thread stays: files are dragged off it at leisure
            else
                close();
        });
    }

    // ------------------------------------------------------------------ catching a file

    // Is a file being dragged? Only the surface under a drag hears of it: as the key goes down, the line's surface of
    // the pointer's screen takes the pointer, and Hyprland is made to look again (the pointer "moved" where it is). A
    // drag there shows up within a frame or two (dragEntered); without one, the key goes on as a tap or a hold.
    property string probeScreen: ""
    property string catchScreen: ""   // the screen a file is being caught on ("" when not catching)

    function probe() {
        HyprIpc.json("j/cursorpos", p => {
            if (!p || !root.keyDown && !root.pendingTap)
                return;
            root.pointer = Qt.point(p.x, p.y);
            root.probeScreen = root.screenAt(p.x, p.y);
            probeNudge.restart();
            probeEnd.restart();
        });
    }

    Timer {
        id: probeNudge
        interval: 32   // the new input region on screen first
        onTriggered: root.lua("local c = hl.get_cursor_pos() if c then hl.dispatch(hl.dsp.cursor.move({ x = c.x, y = c.y })) end")
    }
    Timer {
        id: probeEnd
        interval: 110
        onTriggered: {
            root.probeScreen = "";
            if (root.pendingTap) {
                root.pendingTap = false;
                root.tap();
            }
        }
    }

    // A drag came over a line's surface (any screen while catching, the probed one while the key is down).
    function dragEntered(screen, hasUrls) {
        if (dragOut)
            return false;
        if (catchScreen !== "") {
            catchLeave.stop();
            catchScreen = screen;
            return true;
        }
        if (probeScreen !== screen)
            return false;
        probeEnd.stop();
        probeScreen = "";
        holdTimer.stop();
        pendingTap = false;
        used = true;
        if (!hasUrls) {
            fly({ kind: "empty", screen: screen, at: local(screen), text: "only files" });
            return false;
        }
        close();
        catchScreen = screen;
        return true;
    }

    // The drag left the screens (dropped elsewhere is impossible while catching: every screen takes the pointer; it was
    // cancelled, or went over a screen without the line).
    function dragLeft(screen) {
        if (catchScreen === screen)
            catchLeave.restart();
    }

    Timer {
        id: catchLeave
        interval: 400
        onTriggered: root.endCatch()
    }

    function endCatch() {
        catchLeave.stop();
        catchScreen = "";
    }

    // The file (or files) let go over the line: each is kept, and the first climbs the thread into the pointer.
    function dropped(screen, urls) {
        const paths = [];
        for (const u of urls) {
            const s = String(u);
            if (!s.startsWith("file:"))
                continue;
            // file:///a/b, or file://host/a/b
            let path = s.replace(/^file:\/\/[^/]*/, "");
            try {
                path = decodeURIComponent(path);
            } catch (e) {}
            if (path.startsWith("/") && !paths.includes(path))
                paths.push(path);
        }
        const at = local(screen);
        endCatch();
        if (paths.length === 0) {
            fly({ kind: "empty", screen: screen, at: at, text: "only files" });
            return;
        }
        const fresh = paths.filter(p => !files.some(f => f.source === p));
        if (fresh.length === 0) {
            fly({ kind: "empty", screen: screen, at: at, text: "already in the sleeve" });
            return;
        }
        keep(fresh);
        fly({ kind: "caught", screen: screen, at: at, name: fresh[0].replace(/^.*\//, ""), count: fresh.length });
    }

    function local(screen) {
        const g = screenGeo(screen);
        return g ? Qt.point(pointer.x - g.x, pointer.y - g.y) : Qt.point(0, 0);
    }

    // ------------------------------------------------------------------ files on the thread

    property int fileCount: 0

    // Copies (up to 64 MB, and only while one takes at most a quarter of the folder's free space) or links, one folder
    // per file so two files of the same name can be kept. The script answers "<id> copy|link|fail <bytes>" per file.
    readonly property string keepScript: "limit=$1; base=$2; shift 2\n"
        + "mkdir -p \"$base\" && chmod 700 \"$base\" || exit 1\n"
        + "while [ $# -ge 2 ]; do\n"
        + "  id=$1; src=$2; shift 2; dir=\"$base/$id\"; name=$(basename \"$src\")\n"
        + "  mkdir -p \"$dir\" || { echo \"$id fail 0\"; continue; }\n"
        + "  if [ -d \"$src\" ]; then ln -s \"$src\" \"$dir/$name\" && echo \"$id link -1\" || echo \"$id fail 0\"; continue; fi\n"
        + "  size=$(stat -Lc %s \"$src\" 2>/dev/null) || { echo \"$id fail 0\"; continue; }\n"
        + "  free=$(df -Pk \"$base\" | awk 'NR==2 { print $4 }')\n"
        + "  if [ \"$size\" -le \"$limit\" ] && [ $((size / 1024 * 4)) -le \"${free:-0}\" ] && cp \"$src\" \"$dir/$name\" 2>/dev/null; then\n"
        + "    echo \"$id copy $size\"\n"
        + "  else\n"
        + "    rm -f \"$dir/$name\"; ln -s \"$src\" \"$dir/$name\" && echo \"$id link $size\" || echo \"$id fail 0\"\n"
        + "  fi\n"
        + "done\n"

    function keep(paths) {
        const args = [];
        const added = [];
        for (const src of paths) {
            fileCount++;
            const id = Date.now().toString(36) + fileCount;
            const name = src.replace(/\/+$/, "").replace(/^.*\//, "");
            added.push({ kind: "file", id: id, name: name, path: fileDir + "/" + id + "/" + name, source: src, bytes: 0, link: false, gone: false, pending: true });
            args.push(id, src);
        }
        items = items.concat(added);
        offset = 0;
        save();
        const proc = keeper.createObject(root, { command: ["sh", "-c", keepScript, "sh", String(copyLimit), fileDir].concat(args) });
        proc.running = true;
    }

    // One answer of the script: the file is kept (copied or linked), or could not be read and leaves the thread.
    function kept(line) {
        const [id, how, size] = line.trim().split(" ");
        const it = items.find(x => x.kind === "file" && x.id === id);
        if (!it)
            return;
        if (how === "fail") {
            items = items.filter(x => x !== it);
        } else {
            items = items.map(x => x !== it ? x : Object.assign({}, x, { link: how === "link", bytes: Number(size), pending: false }));
        }
        save();
    }

    Component {
        id: keeper

        Process {
            id: keepProc

            stdout: SplitParser {
                onRead: line => root.kept(line)
            }
            onExited: Qt.callLater(() => keepProc.destroy())
        }
    }

    function removeFile(id) {
        const it = items.find(x => x.kind === "file" && x.id === id);
        if (!it)
            return;
        items = items.filter(x => x !== it);
        if (pickedFile === id) {
            pickedFile = "";
            threadPicked = files.length > 0;
        }
        offset = Math.max(0, Math.min(offset, files.length - maxShown));
        save();
        const dir = fileDir + "/" + id;
        if (id !== "" && !id.includes("/"))
            Quickshell.execDetached(["rm", "-rf", "--", dir]);
        if (items.length === 0)
            close();
    }

    // At each opening: a link whose file was moved or deleted is "gone"; a copy that vanished leaves the thread.
    function checkFiles() {
        const list = files;
        if (list.length === 0)
            return;
        const proc = checker.createObject(root, {
            command: ["sh", "-c", "for f; do [ -e \"$f\" ] && echo 1 || echo 0; done", "sh"].concat(list.map(f => f.path)),
            paths: list.map(f => f.path)
        });
        proc.running = true;
    }

    function checked(paths, answers) {
        let changed = false;
        const next = [];
        for (const it of items) {
            const i = it.kind === "file" ? paths.indexOf(it.path) : -1;
            if (i < 0 || answers[i] === undefined || it.pending) {
                next.push(it);
                continue;
            }
            const there = answers[i] === "1";
            if (!there && !it.link) {
                changed = true;
                continue;
            }
            if (it.gone !== !there) {
                changed = true;
                next.push(Object.assign({}, it, { gone: !there }));
            } else {
                next.push(it);
            }
        }
        if (changed) {
            items = next;
            save();
        }
    }

    Component {
        id: checker

        Process {
            id: proc

            property var paths: []
            property string answers: ""

            stdout: SplitParser {
                onRead: line => proc.answers += line.trim()
            }
            onExited: {
                root.checked(paths, answers.split(""));
                Qt.callLater(() => proc.destroy());
            }
        }
    }

    // The address of a file for a drag: the copy, or for a link the file itself.
    function urlOf(it) {
        const path = it.link ? it.source : it.path;
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    // The file whose tag is under (x, y) on the open thread, or "". A tag is its square on the thread and its name beside
    // it (taken as wide as a long name: the tags hold the pointer themselves when hovered, this is for a held key or
    // button, whose pointer events go elsewhere).
    function fileAt(x, y) {
        if (files.length === 0)
            return "";
        const reachSide = 13 + 6 + 260;
        const inX = threadSide > 0 ? x >= anchor.x - 13 && x <= anchor.x + reachSide : x <= anchor.x + 13 && x >= anchor.x - reachSide;
        if (!inX)
            return "";
        for (let k = 0; k < maxShown && offset + k < files.length; k++) {
            const cy = anchor.y + threadDir * (threadLead + threadStep * k + threadStep / 2);
            if (Math.abs(y - cy) <= 13)
                return files[offset + k].id;
        }
        return "";
    }

    function pickFile(id) {
        if (openScreen === "")
            return;
        pickedFile = id;
        threadPicked = false;
        selected = -1;
    }

    // The wheel or the arrows: the next files come down the thread, the first ones go back into the pointer.
    function scroll(step) {
        const n = files.length;
        if (n <= maxShown)
            return;
        const next = Math.max(0, Math.min(n - maxShown, offset + step));
        if (next === offset)
            return;
        offset = next;
        const i = files.findIndex(f => f.id === pickedFile);
        if (pickedFile !== "" && (i < offset || i >= offset + maxShown)) {
            pickedFile = "";
            threadPicked = true;
        }
    }

    function startDragOut() {
        mode = "tap";
        dragOut = true;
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

    function wrapA(a) {
        while (a <= -Math.PI)
            a += 2 * Math.PI;
        while (a > Math.PI)
            a -= 2 * Math.PI;
        return a;
    }

    // One line per window, from p toward the centre of the place it goes back to. A place right under the pointer has no
    // direction: it takes the one from the screen's centre.
    // Without files, lines closer than `spread` are pushed apart, as little as needed. With files, the thread hangs
    // straight down (up near the bottom edge) and keeps its room: its line, and on one side the files' names, a whole
    // quarter up to the horizontal. The names go on the side that bends the windows' lines least (not off the screen);
    // a line that would point into the room gives way to its edge, every other one points straight at its window.
    function layout(g, p) {
        const raw = windows.map(it => {
            const r = target(it, g);
            const cx = r.x + r.w / 2, cy = r.y + r.h / 2;
            let a = Math.atan2(cy - p.y, cx - p.x);
            if (Math.hypot(cx - p.x, cy - p.y) < 40)
                a = Math.atan2(cy - g.h / 2, (cx - g.w / 2) || 1);
            return { item: it, a: a, rect: r };
        });
        const tip = s => ({
            item: s.item, a: s.a, rect: s.rect,
            x: Math.max(22, Math.min(g.w - 22, p.x + Math.cos(s.a) * reach)),
            y: Math.max(tileTop, Math.min(g.h - 22, p.y + Math.sin(s.a) * reach))
        });
        if (files.length === 0) {
            const slots = raw.map(r => Object.assign({}, r));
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
            return { entries: slots.map(tip), dir: 1, side: 1 };
        }
        const dir = p.y + threadLead + maxShown * threadStep + 44 > g.h - 6 ? -1 : 1;
        const down = dir > 0 ? Math.PI / 2 : -Math.PI / 2;
        // t: the angle from the thread, positive toward the names' side
        const tOf = (a, side) => wrapA(-dir * side * (a - down));
        const inRoom = t => t > -roomNear && t < roomFar;
        // around the circle from the names' edge, over the far side, to the other edge
        const lo = roomFar, hi = 2 * Math.PI - roomNear;
        const pack = side => {
            const slots = raw.map(r => {
                const t = tOf(r.a, side), u0 = t < 0 ? t + 2 * Math.PI : t;
                const u = inRoom(t) ? (t > (roomFar - roomNear) / 2 ? lo : hi) : u0;
                return { item: r.item, rect: r.rect, u: u, u0: u0 };
            }).sort((x, y) => x.u - y.u);
            for (let pass = 0; pass < 30; pass++) {
                for (let i = 0; i + 1 < slots.length; i++) {
                    const gap = slots[i + 1].u - slots[i].u;
                    if (gap < spread) {
                        slots[i].u -= (spread - gap) / 2;
                        slots[i + 1].u += (spread - gap) / 2;
                    }
                }
                for (const s of slots)
                    s.u = Math.max(lo, Math.min(hi, s.u));
            }
            return { slots: slots, bent: slots.reduce((n, s) => n + angDiff(s.u, s.u0), 0) };
        };
        const forced = p.x > g.w - 300 ? -1 : p.x < 300 ? 1 : 0;
        const right = pack(1), left = pack(-1);
        const side = forced || (left.bent < right.bent - 0.01 ? -1 : 1);
        const slots = (side > 0 ? right : left).slots;
        return { entries: slots.map(s => tip({ item: s.item, rect: s.rect, a: down - dir * side * s.u })), dir: dir, side: side };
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
            const l = root.layout(g, at);
            root.anchor = at;
            root.entries = l.entries;
            root.threadDir = l.dir;
            root.threadSide = l.side;
            root.offset = 0;
            root.selected = -1;
            root.threadPicked = false;
            root.pickedFile = "";
            root.mode = how;
            root.openScreen = g.name;
            root.checkFiles();
        });
    }

    function close() {
        openScreen = "";
        mode = "";
        selected = -1;
        threadPicked = false;
        pickedFile = "";
    }

    // The pointer moved over the open container (on its screen): it picks what it aims at. Over a tile or a file's tag,
    // that one; in the dead zone around where the container came out, nothing; elsewhere the line closest in direction
    // (a flick splits the circle between the lines, the thread being one of them), unless the pointer heads away from all
    // of them (more than `cone` off the nearest).
    function pointerAt(x, y) {
        if (openScreen === "")
            return;
        const dx = x - anchor.x, dy = y - anchor.y;
        // over a tile: that one
        const over = entries.findIndex(e => Math.abs(x - e.x) <= 17 && Math.abs(y - e.y) <= 17);
        if (over >= 0) {
            selected = over;
            threadPicked = false;
            pickedFile = "";
            return;
        }
        const file = fileAt(x, y);
        if (file !== "") {
            pickFile(file);
            return;
        }
        if (Math.hypot(dx, dy) < deadZone) {
            selected = -1;
            threadPicked = false;
            pickedFile = "";
            return;
        }
        const a = Math.atan2(dy, dx);
        let best = -1, bd = 1e9;
        entries.forEach((e, i) => {
            const d = angDiff(a, Math.atan2(e.y - anchor.y, e.x - anchor.x));
            if (d < bd) {
                bd = d;
                best = i;
            }
        });
        // the thread is one more direction (-2 below)
        if (files.length > 0) {
            const d = angDiff(a, threadDir > 0 ? Math.PI / 2 : -Math.PI / 2);
            if (d < bd) {
                bd = d;
                best = -2;
            }
        }
        if (bd > cone) {
            selected = -1;
            threadPicked = false;
        } else if (best === -2) {
            selected = -1;
            pickedFile = "";
            threadPicked = true;
        } else {
            selected = best;
            threadPicked = false;
            pickedFile = "";
        }
    }

    // A click on the open container: a tile brings its window back, anywhere else closes it.
    function clickAt(x, y) {
        const over = entries.findIndex(e => Math.abs(x - e.x) <= 17 && Math.abs(y - e.y) <= 17);
        if (over >= 0)
            pick(over);
        else
            close();
    }

    // Up and down move along the thread (when it holds more than it shows), Delete takes the picked file off it; the
    // other arrows and Tab step through the windows' lines, Enter picks, Esc closes.
    function key(event) {
        const k = event.key;
        if (k === Qt.Key_Escape) {
            close();
            return true;
        }
        if ((k === Qt.Key_Delete || k === Qt.Key_Backspace) && pickedFile !== "") {
            removeFile(pickedFile);
            return true;
        }
        if ((k === Qt.Key_Up || k === Qt.Key_Down) && files.length > maxShown) {
            scroll((k === Qt.Key_Down) === (threadDir > 0) ? 1 : -1);
            return true;
        }
        const n = entries.length;
        if (n === 0)
            return false;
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
        const it = windows.find(w => w.address === e.item.address);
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
        if (!Config.sleeveAuto)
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

    // ------------------------------------------------------------------ the badge (an option, off by default)

    // A tick per thing in the sleeve, in the corner of the pointer (the slot The Line's cursor already uses for copy and
    // help): accent for windows, light for files, four at most, each kind keeping one. It is a variant of the cursor theme,
    // drawn the first time it is needed (cursor/build.py --sleeve-badge, half a second) into a hidden theme beside the
    // user's own, and set with hyprctl setcursor. Apps that draw their own cursor (XWayland, some GTK 3) keep the plain one.
    readonly property string badgeTheme: {
        if (!Config.sleeveBadge)
            return "TheLine";
        let w = Math.min(windows.length, 4), f = Math.min(files.length, 4 - w);
        if (files.length > 0 && f === 0) {
            w = 3;
            f = 1;
        }
        return w + f === 0 ? "TheLine" : "TheLine-sleeve-w" + w + "f" + f;
    }
    property string appliedCursor: "TheLine"
    property bool badgeAgain: false

    onBadgeThemeChanged: badgeSoon.restart()

    Timer {
        id: badgeSoon
        interval: 150
        onTriggered: root.applyBadge()
    }

    function applyBadge() {
        const name = badgeTheme;
        if (name === appliedCursor)
            return;
        if (badgeRun.running) {
            badgeAgain = true;
            return;
        }
        appliedCursor = name;
        const m = name.match(/w(\d)f(\d)$/);
        badgeRun.command = ["sh", "-c", badgeScript, "sh", name, Quickshell.env("HYPRCURSOR_SIZE") || Quickshell.env("XCURSOR_SIZE") || "24",
            Quickshell.env("THE_LINE_DIR") || "/usr/share/the-line", Quickshell.env("HOME") + "/.local/share/icons", String(Config.accent),
            m ? m[1] : "0", m ? m[2] : "0", Config.sleeveBadge ? "on" : "off"];
        badgeRun.running = true;
    }

    // The variant is drawn again when the user's theme changed since (a new accent rebuilds it); with the option turned
    // off, the variants go.
    readonly property string badgeScript: "name=$1 size=$2 shell=$3 icons=$4 accent=$5 w=$6 f=$7 option=$8\n"
        + "if [ \"$name\" != TheLine ]; then\n"
        + "  base=\"$icons/TheLine\"; [ -d \"$base\" ] || base=/usr/share/icons/TheLine\n"
        + "  out=\"$icons/$name\"; stamp=\"$(stat -c %Y \"$base/cursors/default\" 2>/dev/null)-$accent\"\n"
        + "  if [ \"$(cat \"$out/.stamp\" 2>/dev/null)\" != \"$stamp\" ]; then\n"
        + "    mkdir -p \"$icons\" && THE_LINE_ACCENT=\"$accent\" nice -n 10 python3 -I \"$shell/cursor/build.py\" --sleeve-badge \"$w\" \"$f\" \"$out\" \"$base\" \\\n"
        + "      && printf %s \"$stamp\" > \"$out/.stamp\" || name=TheLine\n"
        + "  fi\n"
        + "fi\n"
        + "hyprctl setcursor \"$name\" \"$size\" >/dev/null\n"
        + "[ \"$option\" = off ] && rm -rf \"$icons\"/TheLine-sleeve-*\n"
        + "exit 0\n"

    Process {
        id: badgeRun

        onExited: {
            if (root.badgeAgain) {
                root.badgeAgain = false;
                root.applyBadge();
            }
        }
    }

    // A new accent rebuilds the user's cursor theme (session/the-line-apply) and sets the plain one: the badge comes back
    // once that is done (the variant is then drawn again in the new accent).
    Connections {
        target: Config

        function onAccentChanged() {
            if (root.badgeTheme === "TheLine")
                return;
            badgeAfterAccent.count = 0;
            badgeAfterAccent.restart();
        }

        // turned off: the plain cursor, and the variants drawn so far go
        function onSleeveBadgeChanged() {
            if (!Config.sleeveBadge) {
                root.appliedCursor = "";
                badgeSoon.restart();
            }
        }
    }
    Timer {
        id: badgeAfterAccent

        property int count: 0

        interval: count === 0 ? 12000 : 30000
        onTriggered: {
            root.appliedCursor = "";
            root.applyBadge();
            if (++count < 2)
                restart();
        }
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
            // files stay as they were (checked at the next opening); one still being copied when the shell stopped is
            // checked then too
            root.items = kept.concat(saved.filter(it => it.kind === "file").map(it => Object.assign({}, it, { pending: false })));
            root.save();
        });
    }

    FileView {
        id: state
        path: root.statePath
        blockLoading: true
        printErrors: false
    }

    Component.onCompleted: {
        restore();
        // the badge off, but variants left from before (turned off while the shell was not running): the plain cursor
        if (!Config.sleeveBadge)
            Quickshell.execDetached(["sh", "-c", "ls -d \"$1\"/TheLine-sleeve-* >/dev/null 2>&1 || exit 0; hyprctl setcursor TheLine \"$2\" >/dev/null; rm -rf \"$1\"/TheLine-sleeve-*",
                "sh", Quickshell.env("HOME") + "/.local/share/icons", Quickshell.env("HYPRCURSOR_SIZE") || "24"]);
    }

    // A window closed while put away (the app quit by itself), or taken out of the workspace by something else.
    Connections {
        target: Hyprland

        function onRawEvent(event) {
            // a reload can set Hyprland's cursor back to the plain theme
            if (event.name === "configreloaded" && root.appliedCursor !== "TheLine") {
                root.appliedCursor = "";
                badgeSoon.restart();
            }
            if (event.name === "activewindowv2") {
                if (event.data !== root.activeNow) {
                    root.activeBefore = root.activeNow;
                    root.activeNow = event.data;
                }
            } else if (event.name === "openwindow") {
                root.windowOpened(event.data.split(",")[0]);
            } else if (event.name === "closewindow") {
                if (root.windows.some(it => it.address === event.data)) {
                    root.items = root.items.filter(it => it.address !== event.data);
                    root.save();
                    if (root.openScreen !== "")
                        root.close();
                }
            } else if (event.name === "movewindowv2") {
                const [addr, , name] = event.data.split(",");
                if (name !== root.workspace && root.windows.some(it => it.address === addr)) {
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
