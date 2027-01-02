pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Add-ons (api 1): packages that plug into The Line, which never depends on them. Each one is a folder
// the-line-addons/<id>/ holding an addon.json manifest, in ~/.local/share (yours, first) or the system's data folders
// (/usr/share). The manifest names a QML module and the type it gives each hook (with its `name`, `about` and, if it has
// one, `version`, for Settings). Without a `module`, the types are the QML files beside the manifest (MyOverlay:
// MyOverlay.qml), so that an add-on made only of QML needs no build and no package:
//   shell      one object for the whole shell: its keys, its IPC, its launcher tools (`tools`)
//   wallpaper  { component, label, thumbnail }: a wallpaper, "addon:<id>" in config.json, and its still form (the lock)
//   overlay    one item per screen on the line's surface, over the wallpaper's preview and under the tiles (an
//              editor): `wantsInput` takes every click of its screen, `wantsKeys` the keyboard (one focus grab covers
//              every screen whose overlay wants it; a click elsewhere ends it and `shell.keysLost()` says so)
//   hypr       a Lua file of key binds, loaded by Hyprland through hypr/addons.lua with The Line's bind()
//   dashboard  its figures in the performance dashboard (SUPER+P), under the machine's: an Item given `shell` and `shown`
//   settings   { object, keywords }: its page in Settings (a hidden section under Add-ons, found by the searches). The
//              settings app makes one `object`, which gives the page's `rows` (as settings/services/Registry.qml's, with
//              kind "addon" and a `component` of the module for a row of its own) and the values they read and write
//              (`set(key, value)`)
// The Line never imports an add-on module: it asks for each type by name, so a missing or broken module only makes that
// add-on count as absent (logged once), and a screen showing it falls back to its picture.
// Every hook object gets `shell`, the interface below. `ipc call line addonRefresh` reads the folders again (after an
// install or a removal); `addonUnload <id>` lets an add-on go before its files are removed.
Singleton {
    id: root

    property var list: []         // the manifests (each with `dir`), user folder first
    property var unloaded: []     // ids let go of, until the next refresh
    property var shells: ({})     // id -> its shell object
    property int version: 0       // bumped when components or shell objects change, for the bindings that use them
    property var components: ({}) // "id/hook" -> Component, or null when it failed (not a binding dependency)
    property var settingsObjects: ({})   // id -> its settings object (the settings app), as `components`
    property var previews: ({})   // screen -> id: an add-on wallpaper shown by the picker's preview there

    readonly property var wallpapers: list.filter(m => m.wallpaper && !unloaded.includes(m.id))
    readonly property var overlays: list.filter(m => typeof m.overlay === "string" && m.overlay !== "" && !unloaded.includes(m.id))

    // The line's surfaces whose overlay wants the keyboard (screen -> window): the shell's one focus grab covers them.
    property var grabSurfaces: ({})

    function wantKeys(screen, window, on) {
        if ((screen in grabSurfaces) === on)
            return;
        const g = Object.assign({}, grabSurfaces);
        if (on)
            g[screen] = window;
        else
            delete g[screen];
        grabSurfaces = g;
    }

    // A hook object's value changed by one of its keys (api.readout): the shell shows it (LineState.showReadout).
    signal readout(string name, string text, real level)

    // The interface handed to every hook object as `shell`. (The shell sets what only it knows: `locked`, `bars`. The
    // settings app shares this file and makes no hook objects.)
    readonly property QtObject api: QtObject {
        property bool locked: false
        readonly property bool onBattery: UPower.onBattery
        readonly property string primaryScreen: Config.primaryScreen
        // The idle steps (minutes, 0: never): what an add-on times itself against (Rinne's corruption ends at the dim).
        readonly property int idleDim: Config.idleDim
        readonly property int idleLock: Config.idleLock
        // The music visualiser's bars while it runs, about 60 times a second (0 .. 1, lowest first; none when it is off).
        property var bars: []

        // A toast showed on `screen` (the clock tile there grew into it).
        signal toastShown(string screen)

        // The screens showing add-on `id`'s wallpaper, and the one the picker previews it on.
        function wallpaperScreens(id) {
            const filter = Config.screenFilter;
            return Quickshell.screens.map(s => s.name).filter(n => (filter.length === 0 || filter.includes(n))
                && (Config.wallpaperFor(n) === "addon:" + id || root.previews[n] === id));
        }

        // Shows add-on `id`'s wallpaper on `screen` ("": every screen), or gives the screen back the picture it replaced.
        function showWallpaper(id, screen, on) {
            if (on)
                Accent.setWallpaper("addon:" + id, screen || undefined);
            else if (Config.wallpaperFor(screen) === "addon:" + id)
                Accent.setWallpaper(Config.pictureFor(screen), screen || undefined);
        }

        // A value changed by one of its keys: the clock tile shows its name and value, as for the volume; `level`
        // (0 .. 1) draws the line's gauge too, -1 draws none.
        function readout(name, text, level) {
            root.readout(name, text, level);
        }

        // The focus grab of the overlays ended (a click on another screen, or a window): they let the keyboard go.
        signal keysLost()
    }

    function manifest(id) {
        return list.find(m => m.id === id) ?? null;
    }

    // The add-on's type for a hook ("shell", "wallpaper"), loaded once; null when the add-on is absent or its module
    // doesn't load.
    function component(id, hook) {
        const m = manifest(id);
        return type(id, hook === "wallpaper" ? m?.wallpaper?.component : m?.[hook]);
    }

    // A type of the add-on's module, by name, loaded once; null when the add-on is absent or the type doesn't load.
    function type(id, name) {
        version;   // read again after a refresh
        const m = manifest(id);
        if (!m || unloaded.includes(id) || typeof name !== "string" || name === "")
            return null;
        const key = id + "/" + name;
        if (!(key in components)) {
            const c = m.module !== undefined ? Qt.createComponent(m.module, name, Component.PreferSynchronous)
                : Qt.createComponent("file://" + encodeURI(m.dir) + "/" + encodeURIComponent(name) + ".qml", Component.PreferSynchronous);
            if (c.status !== Component.Ready) {
                console.warn("add-on " + id + ": " + (m.module ?? m.dir) + " " + name + " does not load: " + c.errorString().trim());
                components[key] = null;
            } else {
                components[key] = c;
            }
        }
        return components[key];
    }

    // The add-on's settings object (the settings app), made once; null when it has none or it doesn't load.
    function settingsOf(id) {
        version;
        if (!(id in settingsObjects)) {
            const c = type(id, manifest(id)?.settings?.object);
            settingsObjects[id] = c ? c.createObject(root, { shell: root.api }) : null;
        }
        return settingsObjects[id];
    }

    function wallpaper(id) {
        return component(id, "wallpaper");
    }

    function thumbnail(id) {
        const m = manifest(id);
        return m?.wallpaper?.thumbnail ? m.dir + "/" + m.wallpaper.thumbnail : "";
    }

    function label(id) {
        return manifest(id)?.wallpaper?.label ?? manifest(id)?.name ?? id;
    }

    // The picker's preview of an add-on wallpaper on `screen` (id "" when it shows something else).
    function preview(screen, id) {
        if ((previews[screen] ?? "") === id)
            return;
        const p = Object.assign({}, previews);
        if (id === "")
            delete p[screen];
        else
            p[screen] = id;
        previews = p;
    }

    // Every add-on's tabs of the cheat sheet (each shell object's `sheet`: [{ name, groups }], as Cheatsheet.tabs).
    readonly property var sheets: {
        version;
        let all = [];
        for (const id in shells)
            all = all.concat(shells[id]?.sheet ?? []);
        return all;
    }

    // Every add-on's launcher tools.
    readonly property var tools: {
        version;
        let all = [];
        for (const id in shells)
            all = all.concat(shells[id]?.tools ?? []);
        return all;
    }

    function refresh() {
        if (!scan.running)
            scan.running = true;
    }

    function unload(id) {
        if (unloaded.includes(id))
            return;
        unloaded = unloaded.concat(id);
        sync();
    }

    // Shell objects made for the add-ons that are here, and destroyed for the ones that left.
    function sync() {
        if (!Config.inShell)
            return;
        const s = Object.assign({}, shells);
        for (const id in s) {
            if (!manifest(id) || unloaded.includes(id)) {
                s[id]?.destroy();
                delete s[id];
            }
        }
        for (const m of list) {
            if (m.id in s || unloaded.includes(m.id))
                continue;
            const c = component(m.id, "shell");
            if (c)
                s[m.id] = c.createObject(root, { shell: root.api });
        }
        shells = s;
        version++;
        writeHypr();
    }

    Component.onCompleted: refresh()

    Process {
        id: scan
        // "<dir>\t<addon.json on one line>" for each add-on, user folder first
        command: ["sh", "-c", "IFS=:; for d in \"${XDG_DATA_HOME:-$HOME/.local/share}\" ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do "
            + "for f in \"$d\"/the-line-addons/*/addon.json; do [ -f \"$f\" ] && printf '%s\\t%s\\n' \"${f%/addon.json}\" \"$(tr '\\n' ' ' < \"$f\")\"; done; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = [];
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab < 0)
                        continue;
                    try {
                        const m = JSON.parse(line.slice(tab + 1));
                        if (m.api !== 1 || typeof m.id !== "string" || (m.module !== undefined && typeof m.module !== "string") || found.some(f => f.id === m.id))
                            continue;
                        m.dir = line.slice(0, tab);
                        found.push(m);
                    } catch (e) {
                        console.warn("add-on manifest " + line.slice(0, tab) + "/addon.json:", e);
                    }
                }
                root.unloaded = [];
                root.components = {};
                for (const id in root.settingsObjects)
                    root.settingsObjects[id]?.destroy();
                root.settingsObjects = {};
                root.list = found;
                root.sync();
            }
        }
    }

    // ~/.config/the-line/hypr/addons.lua: each add-on's hypr.lua, loaded only while it is still there. Written (and
    // Hyprland reloaded) only when the list changes.
    function writeHypr() {
        const paths = list.filter(m => typeof m.hypr === "string" && m.hypr !== "" && !unloaded.includes(m.id)).map(m => m.dir + "/" + m.hypr);
        const text = "-- Written by The Line: each add-on's keys (its hypr.lua), loaded only while it is still there.\n"
            + "for _, path in ipairs({\n" + paths.map(p => "    " + JSON.stringify(p) + ",\n").join("") + "}) do\n"
            + "    local f = io.open(path, \"r\")\n"
            + "    if f then\n"
            + "        f:close()\n"
            + "        local ok, err = pcall(dofile, path)\n"
            + "        if not ok then\n"
            + "            hl.notification.create({ text = \"The Line: an add-on's keys were skipped, \" .. path .. \" has an error:\\n\" .. tostring(err), timeout = 20000 })\n"
            + "        end\n"
            + "    end\n"
            + "end\n";
        hypr.wanted = paths.length > 0 || hypr.exists ? text : "";
        if (hypr.loadedOnce)
            hypr.apply();
    }

    FileView {
        id: hypr

        property string wanted: ""
        property bool loadedOnce: false
        property bool exists: false

        function apply() {
            if (wanted === "" || (exists && text() === wanted))
                return;
            Quickshell.execDetached(["mkdir", "-p", Quickshell.env("HOME") + "/.config/the-line/hypr"]);
            setText(wanted);
            exists = true;
            HyprIpc.send("reload");
        }

        path: Quickshell.env("HOME") + "/.config/the-line/hypr/addons.lua"
        blockLoading: true
        // written before Hyprland is told to reload: an asynchronous write lost that race, and an add-on's keys stayed
        // unbound until the next reload
        blockWrites: true
        printErrors: false
        onLoaded: {
            exists = true;
            loadedOnce = true;
            apply();
        }
        onLoadFailed: {
            loadedOnce = true;
            apply();
        }
    }
}
