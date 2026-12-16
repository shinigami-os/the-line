pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Displays: the screens as Hyprland has them (hyprctl monitors all -j). Changes are only drawn at first
// (`screens` is the plan, `live` what Hyprland has): Apply writes their lines in ~/.config/the-line/hypr/monitors.lua
// (one hl.monitor line per screen; other lines of the file stay) and reloads Hyprland once.
// Then it asks to be kept: without Enter within 15 s it goes back. A detached watchdog goes back too
// (after 20 s), even if this app is closed or can't be seen any more.
// Positions are Hyprland's: logical pixels (the mode divided by the scale, turned when rotated).
Singleton {
    id: root

    property var screens: []          // the plan: [{ name, desc, w, h, hz, x, y, scale, transform, disabled, mirror, modes: [{ w, h, hz }] }]
    property var live: []             // what Hyprland has
    property string main: Config.primaryScreen   // the main screen, as planned
    property string mainBefore: ""     // the main screen before the change waiting to be kept
    property string selected: ""
    property bool resync: false        // the next read replaces the plan (after going back)
    property bool pending: false       // a change waits to be kept
    property int countdown: 0
    property string error: ""
    property real appliedAt: 0         // when the change waiting to be kept was drawn
    property bool lidClosed: false     // the laptop's lid: its own panel is dark whatever Hyprland lists

    readonly property string path: Quickshell.env("HOME") + "/.config/the-line/hypr/monitors.lua"
    readonly property string state: Quickshell.env("HOME") + "/.local/state/the-line"
    readonly property var current: screens.find(s => s.name === selected) ?? null
    // Something drawn that Hyprland doesn't have yet.
    readonly property bool dirty: main !== Config.primaryScreen || JSON.stringify(screens.map(shape)) !== JSON.stringify(live.map(shape))

    function shape(s) {
        return [s.name, s.w, s.h, Number(s.hz).toFixed(2), s.x, s.y, Number(s.scale).toFixed(4), s.transform, s.disabled, s.mirror];
    }

    // The main screen follows the config (changed from the shell, or by going back); assigning `main` for a plan broke
    // the binding, and a plan "not applied yet" showed up from nothing.
    Connections {
        target: Config

        function onPrimaryScreenChanged() {
            root.main = Config.primaryScreen;
        }
    }

    // Rows of the section (source "displays") read these.
    readonly property bool primary: current !== null && current.name === main
    readonly property bool enabled: current !== null && !current.disabled
    readonly property real scale: current?.scale ?? 1
    readonly property int transform: current?.transform ?? 0
    readonly property real edges: current ? Config.edgesOf(current.name) : 0   // a TV's hidden edges, % (not part of Apply)


    // ------------------------------------------------------------------ geometry

    function internal(name) {
        return /^(eDP|LVDS|DSI)/.test(name);
    }

    // Something to look at: on, and not the panel of a closed laptop.
    function usable(s) {
        return !s.disabled && !(lidClosed && internal(s.name));
    }

    // A screen with a place of its own on the desktop: on, and not showing another one's picture.
    function placed(s) {
        return !s.disabled && !s.mirror;
    }

    function logical(s) {
        const turned = s.transform % 2 === 1;
        return { w: Math.round((turned ? s.h : s.w) / s.scale), h: Math.round((turned ? s.w : s.h) / s.scale) };
    }

    function rect(s) {
        const l = logical(s);
        return { x: s.x, y: s.y, w: l.w, h: l.h };
    }

    function overlaps(a, b) {
        return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
    }

    // Places where `s` can sit against the other screens: each side of each, aligned at the start, centre or end.
    function spots(plan, s) {
        const me = rect(s);
        const out = [];
        for (const o of plan.filter(o => o.name !== s.name && placed(o))) {
            const r = rect(o);
            const ys = [r.y, r.y + Math.round((r.h - me.h) / 2), r.y + r.h - me.h];
            const xs = [r.x, r.x + Math.round((r.w - me.w) / 2), r.x + r.w - me.w];
            for (const y of ys) {
                out.push({ x: r.x - me.w, y: y });
                out.push({ x: r.x + r.w, y: y });
            }
            for (const x of xs) {
                out.push({ x: x, y: r.y - me.h });
                out.push({ x: x, y: r.y + r.h });
            }
        }
        return out.filter(p => !plan.some(o => o.name !== s.name && placed(o) && overlaps({ x: p.x, y: p.y, w: me.w, h: me.h }, rect(o))));
    }

    // The top-left screen at 0,0.
    function normalize(plan) {
        const on = plan.filter(placed);
        if (on.length === 0)
            return plan;
        const minX = Math.min(...on.map(s => s.x));
        const minY = Math.min(...on.map(s => s.y));
        return plan.map(s => !placed(s) ? s : Object.assign({}, s, { x: s.x - minX, y: s.y - minY }));
    }

    // After a size change: screens pushed out of each other's way (to the right, then down), gaps closed.
    function settle(plan) {
        const on = plan.filter(placed).sort((a, b) => a.x - b.x || a.y - b.y);
        for (let i = 0; i < on.length; i++) {
            for (let j = 0; j < i; j++) {
                const a = rect(on[j]);
                const b = rect(on[i]);
                if (overlaps(a, b))
                    on[i] = Object.assign({}, on[i], { x: a.x + a.w });
            }
        }
        // close a horizontal gap left of a screen when another screen shares its height band
        for (let i = 0; i < on.length; i++) {
            const b = rect(on[i]);
            const left = on.filter((o, j) => j !== i).map(rect).filter(r => r.x + r.w <= b.x && r.y < b.y + b.h && b.y < r.y + r.h);
            if (left.length > 0)
                on[i] = Object.assign({}, on[i], { x: Math.max(...left.map(r => r.x + r.w)) });
        }
        return normalize(plan.map(s => on.find(o => o.name === s.name) ?? s));
    }

    // ------------------------------------------------------------------ changes

    function changed(name, changes) {
        return screens.map(s => s.name === name ? Object.assign({}, s, changes) : s);
    }

    // The free spot against the others nearest to x, y (where a dragged screen would land), or null.
    function snap(name, x, y) {
        const s = screens.find(s => s.name === name);
        if (!s)
            return null;
        const candidates = spots(screens, s).concat([{ x: s.x, y: s.y }]);
        return candidates.reduce((a, b) => Math.hypot(b.x - x, b.y - y) < Math.hypot(a.x - x, a.y - y) ? b : a);
    }

    // A screen dropped (map) or pushed (Shift+arrows) towards x, y: the nearest free spot against the others.
    function moveTo(name, x, y, dir) {
        const s = screens.find(s => s.name === name);
        if (!s)
            return;
        // in a row: trade places with the neighbour that way
        if (dir === "left" || dir === "right") {
            const me = rect(s);
            const side = screens.filter(o => o.name !== s.name && placed(o)).map(o => ({ o: o, r: rect(o) }))
                .filter(n => n.r.y < me.y + me.h && me.y < n.r.y + n.r.h)
                .filter(n => dir === "left" ? n.r.x + n.r.w === me.x : n.r.x === me.x + me.w);
            if (side.length > 0) {
                const n = side[0];
                const plan = dir === "left"
                    ? changed(name, { x: n.r.x }).map(o => o.name === n.o.name ? Object.assign({}, o, { x: n.r.x + me.w }) : o)
                    : changed(name, { x: me.x + n.r.w }).map(o => o.name === n.o.name ? Object.assign({}, o, { x: me.x }) : o);
                stage(settle(plan));
                return;
            }
        }
        let candidates = spots(screens, s);
        if (dir === "left") candidates = candidates.filter(p => p.x < s.x);
        if (dir === "right") candidates = candidates.filter(p => p.x > s.x);
        if (dir === "up") candidates = candidates.filter(p => p.y < s.y);
        if (dir === "down") candidates = candidates.filter(p => p.y > s.y);
        if (candidates.length === 0)
            return;
        const weight = p => dir === "left" || dir === "right" ? Math.abs(p.x - x) + 2 * Math.abs(p.y - y)
            : dir ? 2 * Math.abs(p.x - x) + Math.abs(p.y - y) : Math.hypot(p.x - x, p.y - y);
        const best = candidates.reduce((a, b) => weight(b) < weight(a) ? b : a);
        if (best.x === s.x && best.y === s.y)
            return;
        stage(normalize(changed(name, { x: best.x, y: best.y })));
    }

    function options(what) {
        const s = current;
        if (!s)
            return [];
        if (what === "mode")
            return s.modes.map(m => ({ value: m.w + "x" + m.h + "@" + m.hz, label: m.w + " × " + m.h + "  " + Math.round(Number(m.hz)) + " Hz" }));
        return [];
    }

    function valueOf(what) {
        const s = current;
        if (!s)
            return "";
        if (what === "mode")
            return s.w + "x" + s.h + "@" + Number(s.hz).toFixed(2);
        if (what === "scale")
            return s.scale;
        if (what === "mirror")
            return s.mirror;
        return s.transform;
    }

    function setOption(what, v) {
        const s = current;
        if (!s)
            return;
        if (what === "mode") {
            const m = String(v).match(/^(\d+)x(\d+)@([\d.]+)$/);
            if (m)
                stage(settle(changed(s.name, { w: Number(m[1]), h: Number(m[2]), hz: m[3] })));
        } else if (what === "scale") {
            stage(settle(changed(s.name, { scale: Number(v) })));
        } else {
            stage(settle(changed(s.name, { transform: Number(v) })));
        }
    }

    // Registry rows: "scale", "transform", "primary" (the main screen) and "enabled".
    function set(key, v) {
        const s = current;
        if (!s)
            return;
        if (key === "scale" || key === "transform")
            setOption(key, v);
        else if (key === "mirror")
            mirror(s, v);
        else if (key === "edges")
            setEdges(s.name, v);
        else if (key === "primary" && v)
            main = s.name;
        else if (key === "enabled") {
            if (!v && usable(s) && screens.filter(usable).length <= 1) {
                error = "The last screen on stays on";
                return;
            }
            // back on: its first mode if Hyprland lost it, to the right of the others
            const mode = s.w > 0 ? {} : { w: s.modes[0]?.w ?? 1920, h: s.modes[0]?.h ?? 1080, hz: s.modes[0]?.hz ?? "60.00" };
            const plan = changed(s.name, Object.assign({ disabled: !v, mirror: "" }, v ? Object.assign({ x: rightEdge(), y: 0, scale: s.scale || 1 }, mode) : {}));
            // a screen showing the one turned off gets its own place back
            stage(settle(v ? plan : plan.map(o => o.mirror === s.name ? Object.assign({}, o, { mirror: "", x: rightEdge(), y: 0 }) : o)));
        }
    }

    // Written at once: nothing to keep or undo, the picture stays as it is (the shell reloads Hyprland once it rests).
    function setEdges(name, v) {
        const next = Object.assign({}, Config.screenEdges);
        if (v > 0)
            next[name] = v;
        else
            delete next[name];
        Config.set("screenEdges", next);
    }

    function rightEdge() {
        return Math.max(0, ...screens.filter(placed).map(o => rect(o).x + rect(o).w));
    }

    // `s` shows the picture of the screen `of` ("" = its own again). A mirrored screen can't be mirrored in turn.
    function mirror(s, of) {
        if (of === "") {
            if (s.mirror)
                stage(settle(changed(s.name, { mirror: "", x: rightEdge(), y: 0 })));
            return;
        }
        const target = screens.find(o => o.name === of);
        if (!target || !placed(target) || of === s.name)
            return;
        if (main === s.name)
            main = of;
        const plan = changed(s.name, { mirror: of, disabled: false });
        stage(settle(plan.map(o => o.mirror === s.name ? Object.assign({}, o, { mirror: of }) : o)));
    }

    // ------------------------------------------------------------------ writing, keeping, going back

    // ---- monitors.lua. It is the user's file: a screen's rule is replaced where it stands, and only that statement.
    // The file is read as Lua, not as lines: a rule can span several lines, can be keyed by the screen's description
    // ("desc:AOC 27G1G4 ..."), can carry options this page doesn't know (vrr, bitdepth, cm...), and a commented-out rule is
    // not a rule.

    // The index after the string literal that starts at i.
    function skipString(text, i) {
        const q = text[i];
        let k = i + 1;
        while (k < text.length && text[k] !== q) {
            if (text[k] === "\\")
                k++;
            k++;
        }
        return k + 1;
    }

    // The index after what starts at i if it is a comment, else i.
    function skipComment(text, i) {
        if (text[i] !== "-" || text[i + 1] !== "-")
            return i;
        if (text.startsWith("--[[", i)) {
            const e = text.indexOf("]]", i + 4);
            return e < 0 ? text.length : e + 2;
        }
        const e = text.indexOf("\n", i);
        return e < 0 ? text.length : e;
    }

    // The index after the bracket that closes the one at `open`, or -1.
    function skipBrackets(text, open) {
        let depth = 0;
        let i = open;
        while (i < text.length) {
            const c = text[i];
            const c2 = skipComment(text, i);
            if (c2 !== i) {
                i = c2;
                continue;
            }
            if (c === "\"" || c === "'") {
                i = skipString(text, i);
                continue;
            }
            if (c === "(" || c === "{" || c === "[")
                depth++;
            else if ((c === ")" || c === "}" || c === "]") && --depth === 0)
                return i + 1;
            i++;
        }
        return -1;
    }

    // Every `hl.monitor( ... )` of the text, outside comments and strings: [{ start, end }].
    function monitorStatements(text) {
        const out = [];
        let i = 0;
        while (i < text.length) {
            const c2 = skipComment(text, i);
            if (c2 !== i) {
                i = c2;
                continue;
            }
            const c = text[i];
            if (c === "\"" || c === "'") {
                i = skipString(text, i);
                continue;
            }
            if (text.startsWith("hl.monitor(", i) && !/[\w.]/.test(text[i - 1] ?? "")) {
                const end = skipBrackets(text, i + "hl.monitor".length);
                if (end < 0)
                    break;
                out.push({ start: i, end: end });
                i = end;
                continue;
            }
            i++;
        }
        return out;
    }

    // The fields of the table of a statement, as written: [{ key, raw }] (raw: the whole "key = value").
    function monitorFields(statement) {
        const open = statement.indexOf("{");
        const close = statement.lastIndexOf("}");
        if (open < 0 || close < open)
            return [];
        const body = statement.slice(open + 1, close);
        const fields = [];
        let from = 0;
        let i = 0;
        const push = end => {
            const raw = body.slice(from, end).replace(/^\s+|\s+$/g, "");
            const m = raw.match(/^(\w+)\s*=/);
            if (m)
                fields.push({ key: m[1], raw: raw });
            from = end + 1;
        };
        while (i < body.length) {
            const c2 = skipComment(body, i);
            if (c2 !== i) {
                i = c2;
                continue;
            }
            const c = body[i];
            if (c === "\"" || c === "'") {
                i = skipString(body, i);
                continue;
            }
            if (c === "{" || c === "(" || c === "[") {
                const e = skipBrackets(body, i);
                i = e < 0 ? body.length : e;
                continue;
            }
            if (c === "," || c === ";")
                push(i);
            i++;
        }
        push(body.length);
        return fields;
    }

    readonly property var managedKeys: ["output", "mode", "position", "scale", "transform", "mirror", "disabled"]

    // `s`'s rule. `known` is the rule it replaces, if any: it keeps the way the screen is named there (the name, or its
    // description) and every option this page does not manage.
    function monitorLine(s, known) {
        const fields = known ? monitorFields(known) : [];
        const named = fields.find(f => f.key === "output")?.raw.replace(/^output\s*=\s*/, "") ?? Lua.str(s.name);
        const parts = ["output = " + named];
        if (s.disabled) {
            parts.push("disabled = true");
        } else {
            parts.push("mode = \"" + s.w + "x" + s.h + "@" + Number(s.hz).toFixed(2) + "\"");
            parts.push("position = \"" + (s.mirror ? "auto" : s.x + "x" + s.y) + "\"");
            parts.push("scale = " + Number(s.scale.toFixed(6)));
            if (s.transform)
                parts.push("transform = " + s.transform);
            if (s.mirror)
                parts.push("mirror = " + Lua.str(s.mirror));
        }
        for (const f of fields) {
            if (managedKeys.indexOf(f.key) < 0 && !(s.disabled && f.key === "disabled"))
                parts.push(f.raw);
        }
        return "hl.monitor({ " + parts.join(", ") + " })";
    }

    // Does this statement name screen `s`, by its name or by its description?
    function rulesFor(statement, s) {
        const raw = monitorFields(statement).find(f => f.key === "output")?.raw.replace(/^output\s*=\s*/, "");
        const m = raw?.match(/^"((?:[^"\\]|\\.)*)"$/);
        if (!m)
            return false;
        const name = Lua.unstr(m[1]);
        return name === s.name || (s.description !== undefined && s.description !== "" && name === "desc:" + s.description);
    }

    function compose(plan) {
        const header = "-- Your screens: Settings > Displays rewrites a screen's rule where it stands when you change it there; the rest is yours.";
        let text = file.text().replace(/\n+$/, "");
        const first = text.split("\n")[0];
        if (text !== "" && first.startsWith("--") && /Settings > Displays/.test(first))
            text = header + text.slice(first.length);
        else
            text = header + (text === "" ? "" : "\n" + text);
        for (const s of plan) {
            // the last rule for it wins in Hyprland: that one is replaced
            const mine = monitorStatements(text).filter(st => rulesFor(text.slice(st.start, st.end), s));
            const old = mine[mine.length - 1];
            if (old)
                text = text.slice(0, old.start) + monitorLine(s, text.slice(old.start, old.end)) + text.slice(old.end);
            else
                text += "\n" + monitorLine(s, null);
        }
        return text + "\n";
    }

    function stage(plan) {
        error = "";
        screens = plan;
    }

    function discard() {
        error = "";
        screens = live;
        main = Config.primaryScreen;
    }

    // Apply: the main screen at once (nothing to go wrong), the screens through monitors.lua, then a wait to be kept.
    function apply() {
        const plan = screens;
        if (writer.running)
            return;
        error = "";
        if (!plan.some(usable)) {
            error = lidClosed ? "Only the closed laptop would be left on" : "The last screen on stays on";
            return;
        }
        const on = plan.filter(placed).map(rect);
        if (on.some((a, i) => on.some((b, j) => j > i && overlaps(a, b)))) {
            error = "Those screens would overlap";
            return;
        }
        if (main !== Config.primaryScreen) {
            if (!pending)
                mainBefore = Config.primaryScreen;
            setMain(main);
        }
        if (JSON.stringify(plan.map(shape)) === JSON.stringify(live.map(shape))) {
            if (mainBefore !== "" && !pending)
                mainBefore = "";
            return;
        }
        const token = String(Date.now());
        writer.token = token;
        writer.plan = plan;
        writer.first = !pending;
        writer.command = ["sh", "-c",
            "st=$1; target=$2; token=$3; first=$4; mkdir -p \"$st\" \"$(dirname \"$target\")\" || exit 1; "
            + "[ \"$first\" = 1 ] && { cp \"$target\" \"$st/monitors.lua.bak\" 2>/dev/null || : > \"$st/monitors.lua.bak\"; }; "
            + "printf '%s' \"$5\" > \"$target.new\" && mv \"$target.new\" \"$target\" || exit 2; "
            + "printf '%s' \"$token\" > \"$st/monitors.pending\" || exit 3; hyprctl reload >/dev/null 2>&1; "
            + "( sleep 20; [ \"$(cat \"$st/monitors.pending\" 2>/dev/null)\" = \"$token\" ] || exit 0; "
            + "cp \"$st/monitors.lua.bak\" \"$target\"; rm -f \"$st/monitors.pending\"; hyprctl reload ) >/dev/null 2>&1 &",
            "sh", state, path, token, pending ? "0" : "1", compose(plan)];
        writer.running = true;
    }

    // The rule written and Hyprland told to reload: only then is there a change to keep. A write that failed (no folder, no
    // room) is said, and nothing is counted down.
    Process {
        id: writer

        property string token: ""
        property var plan: []
        property bool first: true

        onExited: code => {
            if (code !== 0) {
                root.error = "Couldn't write " + root.path;
                return;
            }
            root.live = plan;
            root.pending = true;
            root.appliedAt = Date.now();
            root.countdown = 15;
            tick.restart();
            refreshSoon.restart();
        }
    }

    // The main screen in config.json, and the workspaces shared out again from it (session/hyprland.lua).
    function setMain(name) {
        Config.set("primaryScreen", name);
        main = name;
        spread.restart();
    }

    Timer {
        id: spread
        interval: 1500   // after Hyprland's reload, if there is one
        onTriggered: HyprIpc.send("dispatch function() the_line_spread_workspaces() end")
    }

    function keep() {
        // a held Enter, or a click made before the screens came back, must not keep what nobody has seen yet
        if (!pending || Date.now() - appliedAt < 1500)
            return;
        pending = false;
        mainBefore = "";
        tick.stop();
        Quickshell.execDetached(["rm", "-f", state + "/monitors.pending"]);
        refreshSoon.restart();
    }

    function revert() {
        if (!pending)
            return;
        pending = false;
        if (mainBefore !== "") {
            setMain(mainBefore);
            mainBefore = "";
        }
        tick.stop();
        resync = true;
        Quickshell.execDetached(["sh", "-c", "cp \"$1/monitors.lua.bak\" \"$2\"; rm -f \"$1/monitors.pending\"; hyprctl reload >/dev/null 2>&1",
            "sh", state, path]);
        refreshSoon.restart();
    }

    // A refusal stays a few seconds.
    onErrorChanged: if (error !== "") errorClear.restart()
    Timer {
        id: errorClear
        interval: 6000
        onTriggered: root.error = ""
    }

    Timer {
        id: tick
        interval: 1000
        repeat: true
        onTriggered: {
            root.countdown--;
            if (root.countdown <= 0)
                root.revert();
        }
    }

    FileView {
        id: file
        path: root.path
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }

    // ------------------------------------------------------------------ reading Hyprland

    // The lid (where there is one): a closed laptop's panel is dark, and Hyprland still lists it as a screen.
    Process {
        id: lid
        command: ["sh", "-c", "cat /proc/acpi/button/lid/*/state 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: root.lidClosed = /closed/.test(text)
        }
    }

    function refresh() {
        if (!lid.running)
            lid.running = true;
        HyprIpc.json("j/monitors all", reply => {
            if (reply)
                root.read(reply);
        });
    }

    function read(raw) {
        try {
            const list = raw.map(m => ({
                name: m.name, desc: (m.make + " " + m.model).trim() || m.description, description: m.description,
                w: m.width, h: m.height, hz: Number(m.refreshRate).toFixed(2), x: m.x, y: m.y, scale: m.scale,
                transform: m.transform, disabled: m.disabled,
                mirror: raw.find(o => String(o.id) === m.mirrorOf)?.name ?? "",
                // sharpest first, then fastest; each mode once
                modes: (m.availableModes ?? []).map(t => t.match(/^(\d+)x(\d+)@([\d.]+)Hz$/)).filter(x => x)
                    .map(x => ({ w: Number(x[1]), h: Number(x[2]), hz: Number(x[3]).toFixed(2) }))
                    .filter((x, i, all) => all.findIndex(o => o.w === x.w && o.h === x.h && o.hz === x.hz) === i)
                    .sort((a, b) => b.w * b.h - a.w * a.h || Number(b.hz) - Number(a.hz))
            })).sort((a, b) => a.disabled - b.disabled || a.x - b.x || a.y - b.y);
            // A change waiting to be kept: Hyprland may have used other values than the ones asked for (a scale it does not
            // support is rounded): what it has is what is shown, and said.
            if (root.pending) {
                const differs = root.screens.find(p => {
                    const a = list.find(o => o.name === p.name);
                    return a && !p.disabled && !a.disabled && (Math.abs(a.scale - p.scale) > 0.01 || a.w !== p.w || a.h !== p.h);
                });
                if (differs) {
                    const a = list.find(o => o.name === differs.name);
                    root.error = differs.name + ": Hyprland used " + a.w + "×" + a.h + " at scale " + Number(a.scale.toFixed(3)) + ", not " + differs.w + "×" + differs.h + " at " + Number(differs.scale.toFixed(3));
                    root.live = list;
                    root.screens = list;
                }
            }
            // while a change waits, or is only drawn, the plan stays what was asked
            if (!root.pending) {
                const keepPlan = root.dirty && !root.resync;
                // the same list again would rebuild every screen's delegates (and cancel a drag in progress)
                const same = JSON.stringify(list) === JSON.stringify(root.live);
                if (!same)
                    root.live = list;
                if (!keepPlan && (!same || root.resync))
                    root.screens = list;
                root.resync = false;
            }
            if (!list.some(s => s.name === root.selected))
                root.selected = list.find(s => s.name === Config.primaryScreen)?.name ?? list[0]?.name ?? "";
        } catch (e) {
            console.warn("displays:", e);
        }
    }

    Component.onCompleted: refresh()

    Timer {
        id: refreshSoon
        interval: 1200   // once Hyprland has reloaded
        onTriggered: root.refresh()
    }

    // A screen plugged in or out.
    Timer {
        running: true
        repeat: true
        interval: 5000
        onTriggered: if (!root.pending) root.refresh()
    }
}
