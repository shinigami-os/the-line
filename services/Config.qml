pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// User settings, read from ~/.config/the-line/config.json (every key optional). That file is yours: written by the
// shell and the settings app, never by an update. ~/.config/the-line/README.md lists every file and who writes it.
// THE_LINE_SCREENS="HDMI-A-1,DP-2" overrides `screens` for a single run.
Singleton {
    id: root

    readonly property string accent: adapter.accent
    readonly property bool reduceMotion: adapter.reduceMotion
    readonly property real motionScale: adapter.motionScale
    readonly property string terminal: adapter.terminal
    readonly property string wallpaper: adapter.wallpaper
    readonly property var wallpapers: adapter.wallpapers
    readonly property var wallpaperPrevious: adapter.wallpaperPrevious
    readonly property bool wallpaperStillOnBattery: adapter.wallpaperStillOnBattery
    // The screen the accent comes from (its wallpaper): the one set in Settings > Displays, or the first.
    readonly property string primaryScreen: adapter.primaryScreen !== "" ? adapter.primaryScreen : (Quickshell.screens[0]?.name ?? "")
    readonly property bool workspaceIcons: adapter.workspaceIcons
    readonly property bool kiraVoice: adapter.kiraVoice
    readonly property bool sleeveAuto: adapter.sleeveAuto
    readonly property bool sleeveBadge: adapter.sleeveBadge
    readonly property bool clockSeconds: adapter.clockSeconds
    readonly property real levelStep: adapter.levelStep
    readonly property int clipboardMax: adapter.clipboardMax
    readonly property bool clipboardImages: adapter.clipboardImages
    readonly property bool clipboardWipeOnLogin: adapter.clipboardWipeOnLogin
    readonly property bool accentFromWallpaper: adapter.accentFromWallpaper
    readonly property int idleDim: adapter.idleDim
    readonly property int idleLock: adapter.idleLock
    readonly property int idleSuspend: adapter.idleSuspend
    readonly property string powerButton: adapter.powerButton
    readonly property var workspaceApps: adapter.workspaceApps
    readonly property var keys: adapter.keys
    readonly property string kbLayout: adapter.kbLayout
    readonly property string kbVariant: adapter.kbVariant
    readonly property string kbOptions: adapter.kbOptions
    readonly property int repeatDelay: adapter.repeatDelay
    readonly property int repeatRate: adapter.repeatRate
    readonly property bool numlock: adapter.numlock
    readonly property real pointerSpeed: adapter.pointerSpeed
    readonly property string pointerAccel: adapter.pointerAccel
    readonly property bool naturalScroll: adapter.naturalScroll
    readonly property bool tapToClick: adapter.tapToClick
    readonly property bool disableWhileTyping: adapter.disableWhileTyping
    readonly property real touchpadScroll: adapter.touchpadScroll
    readonly property real touchpadSpeed: adapter.touchpadSpeed
    readonly property var notifMuted: adapter.notifMuted
    readonly property bool dndScheduled: adapter.dndScheduled
    readonly property string dndFrom: adapter.dndFrom
    readonly property string dndTo: adapter.dndTo
    readonly property bool dndUrgent: adapter.dndUrgent
    readonly property int nightTemp: adapter.nightTemp
    readonly property bool nightScheduled: adapter.nightScheduled
    readonly property string nightFrom: adapter.nightFrom
    readonly property string nightTo: adapter.nightTo
    readonly property string iconTheme: adapter.iconTheme
    readonly property bool pulseFocusedOnly: adapter.pulseFocusedOnly
    readonly property bool clock12h: adapter.clock12h
    readonly property var changelogSeen: adapter.changelogSeen
    readonly property bool changelogTechnical: adapter.changelogTechnical

    // The time of day as the clock shows it: "13:49", or "1:49" with the 12-hour clock (meridiem() is then the am or pm that
    // goes with it; written out here, not Qt's AP, which follows the locale and may be "a.m." or empty).
    function clockText(date, seconds) {
        // (Qt's "h" is a 12-hour hour only when an AP is in the format too, so the hour is made here)
        const h = clock12h ? String(date.getHours() % 12 || 12) : String(date.getHours()).padStart(2, "0");
        return h + ":" + Qt.formatTime(date, seconds ? "mm:ss" : "mm");
    }

    function meridiem(date) {
        return clock12h ? (date.getHours() < 12 ? "am" : "pm") : "";
    }

    // One piece of text for the small places (a notification's time, Settings): "13:49" or "1:49 pm".
    function timeLabel(date, seconds) {
        return clockText(date, seconds) + (clock12h ? " " + meridiem(date) : "");
    }

    // "22:00" to "08:00" holds `now` (a Date), across midnight too.
    function within(from, to, now) {
        const m = t => {
            const p = String(t).split(":");
            return Number(p[0]) * 60 + Number(p[1] ?? 0);
        };
        const n = now.getHours() * 60 + now.getMinutes();
        const a = m(from);
        const b = m(to);
        return a <= b ? n >= a && n < b : n >= a || n < b;
    }
    readonly property var inputKeys: ["kbLayout", "kbVariant", "kbOptions", "repeatDelay", "repeatRate", "numlock", "pointerSpeed",
        "pointerAccel", "naturalScroll", "tapToClick", "disableWhileTyping", "touchpadScroll", "touchpadSpeed"]

    // The Line's folder: the shell runs from it, the settings app from its settings/ folder.
    readonly property string shellRoot: Quickshell.shellDir.replace(/\/settings\/?$/, "")

    // A script of session/.
    function session(script) {
        return shellRoot + "/session/" + script;
    }

    // The clipboard recorders read their settings when they start: restart them when those change.
    Timer {
        id: applyClipboard
        interval: 600
        onTriggered: Quickshell.execDetached([root.session("the-line-clipboard")])
    }
    onClipboardMaxChanged: if (loadedOnce && inShell) applyClipboard.restart()
    onClipboardImagesChanged: if (loadedOnce && inShell) applyClipboard.restart()
    // hypridle and Hyprland's workspace rules are generated from this file (session/the-line-apply), by whoever
    // changes those settings, right after writing it (see set()).
    Timer {
        id: applyIdle
        interval: 600   // a dragged slider: one hypridle restart at the end
        onTriggered: Quickshell.execDetached([root.session("the-line-apply"), "idle"])
    }
    Timer {
        id: applyAccent
        interval: 700   // swatches stepped through: one cursor build for the last one
        onTriggered: Quickshell.execDetached([root.session("the-line-apply"), "accent"])
    }
    Timer {
        id: applyTheme
        interval: 500   // icon themes stepped through: one rewrite for the last one
        onTriggered: Quickshell.execDetached([root.session("the-line-apply"), "theme"])
    }
    Timer {
        id: applyKeys
        interval: 300
        onTriggered: Quickshell.execDetached([root.session("the-line-apply"), "keys"])
    }
    Timer {
        id: applyInput
        interval: 700   // a dragged slider: one Hyprland reload at the end
        onTriggered: Quickshell.execDetached([root.session("the-line-apply"), "input"])
    }
    Timer {
        id: applyWorkspaces
        interval: 800   // ←→ held on a workspace: one Hyprland reload at the end
        onTriggered: Quickshell.execDetached([root.session("the-line-apply"), "workspaces"])
    }
    readonly property bool workspaceScrollInverted: adapter.workspaceScrollInverted

    // Hyprland reads workspaceScrollInverted from this file itself: reload it when the setting changes.
    // The settings app shares this file; only the shell reloads, or Hyprland would reload twice.
    property bool loadedOnce: false
    readonly property bool inShell: Quickshell.appId !== "the-line-settings"
    onWorkspaceScrollInvertedChanged: if (loadedOnce && inShell) HyprIpc.send("reload")

    // A TV or a projector that cuts off the picture's edges (overscan): the % of the screen kept clear at each edge, by
    // screen. Hyprland reads it too (session/hyprland.lua: the screen's reserved area), so windows stay inside as well.
    readonly property var screenEdges: adapter.screenEdges
    function edgesOf(screen) {
        return Number(screenEdges?.[screen] ?? 0);
    }
    onScreenEdgesChanged: if (loadedOnce && inShell) edgesReload.restart()
    Timer {
        id: edgesReload
        interval: 300   // a slider being moved: once it rests
        onTriggered: HyprIpc.send("reload")
    }
    readonly property var screenFilter: {
        const env = Quickshell.env("THE_LINE_SCREENS");
        return env ? env.split(",") : adapter.screens;
    }

    // A screen's wallpaper: its own, or the one of every screen.
    function wallpaperFor(screen) {
        return wallpapers?.[screen] ?? wallpaper;
    }

    // "still", "gif" (animated), "video", or "addon" (an add-on draws it: "addon:<id>", services/Addons.qml).
    function wallpaperKind(path) {
        if (path.startsWith("addon:"))
            return "addon";
        if (/\.(mp4|webm|mkv|mov)$/i.test(path))
            return "video";
        if (/\.gif$/i.test(path))
            return "gif";
        return "still";
    }

    // The add-on of an "addon:<id>" wallpaper, "" for a file.
    function addonOf(path) {
        return path.startsWith("addon:") ? path.slice(6) : "";
    }

    // A screen's wallpaper as a picture: itself, or for an add-on's, the picture the screen had before it (what shows
    // where the add-on can't: removed, or a place that needs a picture).
    function pictureFor(screen) {
        const path = wallpaperFor(screen);
        if (wallpaperKind(path) !== "addon")
            return path;
        return wallpaperPrevious?.[screen] ?? wallpaperPrevious?.[""] ?? shellRoot + "/assets/wallpapers/default.png";
    }

    function setReduceMotion(value) {
        set("reduceMotion", value);
    }

    // ------------------------------------------------------------------ writing
    // The shell and the settings app both write this file. Each used to write its whole copy of it, so a toggle in one was
    // undone by the other's next write, and a file with a typo was replaced by the defaults of every key. Now only the keys
    // that were changed are written, merged into what the file holds at that moment, and a file that is not valid JSON is
    // never written over (it is copied to config.json.bad first, and `broken` is set until it is fixed).
    property var pending: ({})       // key -> value, set here and not in the file yet
    property bool broken: false

    function hasPending() {
        return Object.keys(pending).length > 0;
    }

    // The file as it is now, an object; {} when there is none, null when it is not valid JSON.
    function readNow() {
        reader.reload();
        let text = "";
        try {
            text = reader.text();
        } catch (e) {}
        if (text.trim() === "")
            return {};
        try {
            const parsed = JSON.parse(text);
            if (parsed !== null && typeof parsed === "object" && !Array.isArray(parsed))
                return parsed;
        } catch (e) {}
        return null;
    }

    function setBroken(on) {
        if (on === broken)
            return;
        broken = on;
        if (on) {
            console.warn("config.json is not valid JSON: changes are not saved until it is fixed (a copy is in config.json.bad)");
            Quickshell.execDetached(["cp", "-f", file.path, file.path + ".bad"]);
        }
    }

    // The file was changed from outside, or is just loaded: is it valid, and has what waited for a fixed file now a place?
    function check() {
        const now = readNow();
        setBroken(now === null);
        if (now !== null && hasPending())
            writeTimer.restart();
    }

    function write() {
        if (!hasPending())
            return;
        const current = readNow();
        if (current === null) {
            setBroken(true);
            return;
        }
        setBroken(false);
        Object.assign(current, pending);
        pending = {};
        file.setText(JSON.stringify(current, null, 4) + "\n");
    }

    // Everything that waits is done now: the settings app quits right after a change, long before its timers fire.
    function flush() {
        writeTimer.stop();
        write();
        for (const t of [applyClipboard, applyIdle, applyAccent, applyTheme, applyKeys, applyInput, applyWorkspaces]) {
            if (t.running) {
                t.stop();
                t.triggered();
            }
        }
    }

    // A dragged slider sets a key on every pixel: the file is written once the drag pauses (well before the apply timers).
    Timer {
        id: writeTimer
        interval: 60
        onTriggered: root.write()
    }

    // Any key of the file (the settings app writes through this).
    function set(key, value) {
        if (adapter[key] === value)
            return;
        adapter[key] = value;
        pending[key] = value;
        writeTimer.restart();
        if (key === "idleDim" || key === "idleLock" || key === "idleSuspend")
            applyIdle.restart();
        else if (key === "workspaceApps")
            applyWorkspaces.restart();
        else if (key === "accent")
            applyAccent.restart();
        else if (key === "keys")
            applyKeys.restart();
        else if (key === "iconTheme")
            applyTheme.restart();
        else if (inputKeys.indexOf(key) >= 0)
            applyInput.restart();
    }

    // FileView does not create the directory.
    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", Quickshell.env("HOME") + "/.config/the-line"])

    // The file read again just before a write, apart from `file` so that the adapter is left alone.
    FileView {
        id: reader
        path: file.path
        blockAllReads: true
        printErrors: false
    }

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.config/the-line/config.json"
        blockWrites: true   // a few hundred bytes: written before the app can quit
        watchChanges: true
        printErrors: false
        // (what waits to be written is newer than the file: reload once it is, from the write's own change)
        onFileChanged: {
            root.check();
            if (!root.hasPending())
                reload();
        }
        onLoaded: root.loadedOnce = true
        onSaveFailed: console.warn("config.json could not be written")

        adapter: JsonAdapter {
            id: adapter
            property string accent: "#9A5CFF"
            property bool reduceMotion: false
            property real motionScale: 1.0
            property string terminal: "foot"
            property bool workspaceIcons: false            // app icons on the workspace ruler
            property int clipboardMax: 200                 // clipboard history size
            property bool clipboardImages: true            // keep copied images too
            property bool clipboardWipeOnLogin: false      // empty the history at each login
            property real levelStep: 2                     // % per press for volume, brightness, keyboard backlight
            property bool clockSeconds: true               // seconds on the clock tile (off: the line redraws once a minute)
            property bool clock12h: false                  // 1:49 pm instead of 13:49
            property bool kiraVoice: true                  // Kira's quotes on an empty workspace, and her one-off lines
            property var screenEdges: ({})                  // { "HDMI-A-1": 3 }: % hidden at each edge (Settings > Displays)
            property bool workspaceScrollInverted: false   // SUPER+scroll: scroll down for the next workspace
            property bool sleeveAuto: true                  // a floating window that opens a tiled one is put away by itself
            property bool sleeveBadge: false                // Sleeve's badge on the pointer: a tick per thing in it
            property string wallpaper: root.shellRoot + "/assets/wallpapers/default.png"   // The Line's own; "" = leave it to another tool
            property var wallpapers: ({})                   // { "DP-2": path }: a screen's own, over `wallpaper`
            property var wallpaperPrevious: ({})            // { screen or "": picture } before an add-on's wallpaper
            property bool wallpaperStillOnBattery: true      // animated wallpapers stop on battery
            property string primaryScreen: ""               // "" = the first screen
            property list<string> screens: []
            property bool accentFromWallpaper: false        // the settings app picks the accent when the wallpaper changes
            property int idleDim: 10                        // minutes, 0 = never (all three)
            property int idleLock: 30
            property int idleSuspend: 60
            property string powerButton: "menu"            // menu, suspend, lock, nothing
            property var workspaceApps: []                  // [{ class, name, workspace }]: the app always opens there
            property var keys: ({})                         // The Line's keys moved: { "SUPER+P": { to: "SUPER+ALT+P" ("" = off), desc } }
            // Settings > Input (hypr/input.lua): the session's defaults; "" layout = the console's (/etc/vconsole.conf)
            property string kbLayout: ""
            property string kbVariant: ""
            property string kbOptions: ""
            property int repeatDelay: 250                   // ms before a held key repeats
            property int repeatRate: 35                     // repeats per second
            property bool numlock: true
            property real pointerSpeed: 0                   // -1 .. 1
            property string pointerAccel: ""                // "", "flat", "adaptive"
            property bool naturalScroll: false
            property bool tapToClick: true
            property bool disableWhileTyping: true
            property real touchpadScroll: 0.5
            property real touchpadSpeed: 0                  // -1 .. 1, set on each touchpad (hl.device), apart from the mouse
            property var notifMuted: []                     // app names: their notifications go to the list, silently
            property bool dndScheduled: false               // do not disturb from dndFrom to dndTo, every day
            property string dndFrom: "22:00"
            property string dndTo: "08:00"
            property bool pulseFocusedOnly: false           // the notification pulse and toast on the focused screen only
            property bool dndUrgent: true                   // urgent notifications still show during do not disturb
            property int nightTemp: 4000                    // night light warmth, in kelvin (lower is warmer)
            property bool nightScheduled: false             // night light on from nightFrom to nightTo
            property string nightFrom: "21:00"
            property string nightTo: "07:00"
            property var changelogSeen: ({})                // { "flux": "26.12-12" }: the version of each tool whose changelog was read
            property bool changelogTechnical: false         // the changelogs' technical side
            property string iconTheme: ""                   // other apps' icons; "" = Papirus-Dark, Papirus, … (session/the-line-app-theme)
        }
    }
}
