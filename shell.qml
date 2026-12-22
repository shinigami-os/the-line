//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

import QtQuick
import TheLine.Ui 1.1
import TheLine.Core 1.1
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.modules.line
import qs.modules.demo
import qs.modules.lock
import qs.services

ShellRoot {
    id: root

    // The design language (TheLine.Ui) follows this user's choices.
    Binding { target: Theme; property: "accent"; value: Config.accent }
    Binding { target: Anim; property: "scale"; value: Config.motionScale }
    Binding { target: Anim; property: "reduce"; value: Config.reduceMotion }
    // (the binary clock face is made of seconds)
    Binding { target: Time; property: "seconds"; value: Config.clockSeconds || ClockFace.binary }

    readonly property var screens: Quickshell.screens.filter(s => Config.screenFilter.length === 0 || Config.screenFilter.includes(s.name))

    property real lastSuperTap: 0

    // The focused screen, or the first one The Line runs on.
    function focusedScreen() {
        const focused = Hyprland.focusedMonitor?.name ?? "";
        const names = screens.map(s => s.name);
        return names.includes(focused) ? focused : names[0];
    }

    // Panels opened from the keyboard go to the focused screen.
    function toggleFocused(panel) {
        UiState.toggle(focusedScreen(), panel);
    }

    Alerts {}
    PowerKey {}

    // Add-ons (services/Addons.qml): found at start, their shell objects made then. They get the lock's state from here,
    // and their readouts show in the clock tile.
    readonly property int addons: Addons.list.length
    Binding { target: Addons.api; property: "locked"; value: Lock.locked }
    // An add-on overlay that takes the keyboard (Rinne's editor): one grab over every screen it is on, so a click on any
    // of them keeps it; a click anywhere else ends it, and the overlay lets go.
    HyprlandFocusGrab {
        windows: Object.values(Addons.grabSurfaces)
        active: windows.length > 0
        onCleared: Addons.api.keysLost()
    }
    Connections {
        target: Addons

        function onReadout(name, text, level) {
            LineState.showReadout(name, text, level);
        }
    }
    // (a service is made when first used: this one has to look for the keyboard's backlight before the first key press)
    readonly property bool hasKbdBacklight: KbdBacklight.available
    // (and this one has to read each screen's level: the first key press would start from 0)
    readonly property real brightness: Brightness.value
    // (the same for the floating apps: its loop that keeps their size and place is only running once it is made, and it was
    // only made by the first SUPER+ALT+Space after each start of the shell, so a restart lost what was moved since)
    readonly property int floatingApps: Object.keys(FloatMemory.memory).length

    // A hand edit that left config.json invalid: nothing is written over it (Config keeps a copy in config.json.bad).
    Connections {
        target: Config

        function onBrokenChanged() {
            if (Config.broken)
                LineState.alert("config.json", "has a mistake, changes are not saved", Theme.error, 3);
        }
    }

    // A battery about to die: a notification at 20 % and 15 %, an urgent one at 10 % and 5 %, and under 20 % the whole line
    // flashes coral (twice, three times from 10 %) for every percent lost. Plugging in starts over.
    property int batteryWarned: 100
    property string keyboardLayout: ""
    property int batteryPct: 100
    function checkBattery() {
        const d = UPower.displayDevice;
        if (!(d?.isLaptopBattery ?? false))
            return;
        if (!UPower.onBattery) {
            batteryWarned = 100;
            batteryPct = 100;
            return;
        }
        const pct = Math.round(d.percentage * 100);
        if (pct < 20 && pct < batteryPct)
            LineState.alert("Battery low", pct + " %", Theme.error, pct <= 10 ? 3 : 2);
        batteryPct = pct;
        const level = pct <= 5 ? 5 : pct <= 10 ? 10 : pct <= 15 ? 15 : pct <= 20 ? 20 : 100;
        if (level >= batteryWarned)
            return;
        batteryWarned = level;
        if (level < 100)
            Notifs.push("Battery", level <= 5 ? "Battery nearly empty" : "Battery low", pct + " % left. Plug in soon.", level <= 10 ? 2 : 1);
    }
    Connections {
        target: UPower.displayDevice

        function onPercentageChanged() {
            root.checkBattery();
        }
    }

    // Easter egg: on a laptop, Kira says something when the charger is plugged in or pulled out.
    readonly property var pluggedLines: ["i've got the power.", "plugged in. unlimited power. almost.", "charging. feel the volts.", "back on the grid at {battery}."]
    readonly property var unpluggedLines: ["on battery. make it count.", "unplugged. every watt counts now.", "cord cut. we ride on {battery}.", "wireless mode. stay close to a socket."]

    Connections {
        target: UPower

        function onOnBatteryChanged() {
            if (!(UPower.displayDevice?.isLaptopBattery ?? false))
                return;
            root.checkBattery();
            const left = Math.round((UPower.displayDevice?.percentage ?? 1) * 100);
            if (UPower.onBattery && left < 30)
                LineState.alert("On battery", left + " %", Theme.error, 2);
            const lines = UPower.onBattery ? root.unpluggedLines : root.pluggedLines;
            Voice.say(lines[Math.floor(Math.random() * lines.length)], root.focusedScreen());
        }
    }

    // A new power mode (quick settings, powerprofilesctl, another app): Kira says it, and the line flashes once in the
    // mode's colour with its name in the middle tile. Not for the mode read at start.
    readonly property var modeLines: ({
        "power-saver": ["power saver. sipping, not gulping.", "eco mode. every watt counts.", "slowing down. the battery thanks you."],
        "balanced": ["balanced. the sensible one.", "back to balanced.", "middle of the road. comfortable."],
        "performance": ["performance. let's go.", "full power. fans, sorry in advance.", "everything on. go fast."]
    })
    property bool modeArmed: false
    Timer {
        running: true
        interval: 4000
        onTriggered: root.modeArmed = true
    }
    Connections {
        target: Power

        function onModeChanged() {
            if (!root.modeArmed || Power.modes.length === 0)
                return;
            const color = Power.mode === "power-saver" ? Theme.ok : Power.mode === "performance" ? Theme.error : Theme.accent;
            LineState.alert("Power", Power.modeNames[Power.mode], color, 1);
            const lines = root.modeLines[Power.mode];
            Voice.say(lines[Math.floor(Math.random() * lines.length)], root.focusedScreen());
        }
    }

    // Quickshell doesn't always update a workspace's fullscreen state when an app leaves fullscreen by itself (F11),
    // nor window classes and titles: re-read them after the matching Hyprland events.
    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name === "submap")
                UiState.resizing = event.data === "resize";
            // Re-read only when something we show changed, and once things settle (debounced): re-reading on
            // every workspace event while SUPER+scroll creates and destroys workspaces crashed Quickshell.
            if (event.name === "fullscreen") {
                refreshWorkspaces.restart();
                refreshWorkspacesLate.restart();
                refreshToplevels.restart();   // the mode: real fullscreen or maximized (TheLine.fullscreen)
            }
            if (["openwindow", "closewindow", "windowtitlev2", "movewindowv2"].includes(event.name))
                refreshToplevels.restart();
            if (event.name === "activewindowv2")
                UiState.keyboardWindow = event.data;
            // A window opening while the bare desktop holds the keyboard (the pointer rests on it): Hyprland leaves the
            // keyboard there until the mouse moves, so the window is focused as it would have been, if it opened in
            // sight and no rule says no_focus.
            if (event.name === "openwindow" && UiState.desktopKeys !== "") {
                const [address, workspace] = event.data.split(",");
                if (Hyprland.monitors.values.some(m => String(m.activeWorkspace?.name ?? "") === workspace))
                    HyprIpc.send("getprop address:0x" + address + " no_focus", reply => {
                        if ((reply ?? "").trim() === "false")
                            Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + address + "\" })");
                    });
            }
            // "keyboard,Layout name", once per keyboard: the line says the new one when there is a choice of them
            if (event.name === "activelayout" && Config.kbLayout.includes(",")) {
                const layout = event.data.slice(event.data.indexOf(",") + 1);
                // a virtual keyboard (typing tools, remote control) brings a keymap of its own, without a name
                if (layout === "error")
                    return;
                if (layout !== root.keyboardLayout && root.keyboardLayout !== "")
                    LineState.alert("Keyboard", layout, Theme.accent, 1);
                root.keyboardLayout = layout;
            }
        }
    }
    Timer {
        id: refreshWorkspaces
        interval: 120
        onTriggered: Hyprland.refreshWorkspaces()
    }
    // Hyprland can still report the old state 120 ms after leaving fullscreen: read it once more later.
    Timer {
        id: refreshWorkspacesLate
        interval: 700
        onTriggered: {
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
        }
    }
    // And while a workspace on show counts as fullscreen, keep checking: a stale "fullscreen" would keep the line hidden
    // until the next toggle. It heals within 2.5 s whatever missed the change. (Only the workspaces on a screen: one with a
    // maximized window on another workspace, out of sight, made this run for the whole session.)
    Timer {
        running: Hyprland.monitors.values.some(m => m.activeWorkspace?.hasFullscreen ?? false)
        repeat: true
        interval: 2500
        onTriggered: {
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();   // maximized or really fullscreen
        }
    }
    Timer {
        id: refreshToplevels
        interval: 120
        onTriggered: Hyprland.refreshToplevels()
    }

    Variants {
        model: root.screens

        TheLine {}
    }

    LockScreen {}

    DemoOverlay {}

    // Hyprland binds, e.g. hl.bind("SUPER+SPACE", hl.dsp.global("the-line:launcher"))
    component Shortcut: GlobalShortcut {
        appid: "the-line"
    }

    Shortcut {
        name: "launcher"
        description: "Open the launcher"
        onPressed: root.toggleFocused("tl")
    }
    // Tapping Super alone: bound on the key's release, which reaches the shell as a release.
    Shortcut {
        name: "launcherTap"
        description: "Open the launcher (tap Super); tap twice for the workspace overview"
        onReleased: {
            // A second tap right after the first turns the launcher into the workspace overview (same tile).
            const now = Date.now();
            if (now - root.lastSuperTap < 400) {
                root.lastSuperTap = 0;
                UiState.openPanel = "tw";
                UiState.openScreen = root.focusedScreen();
            } else {
                root.lastSuperTap = now;
                // A tap while the overview is open closes it; otherwise it toggles the launcher.
                if (UiState.openPanel === "tw")
                    UiState.close();
                else
                    root.toggleFocused("tl");
            }
        }
    }
    Shortcut {
        name: "cheatsheet"
        description: "Every shortcut, in one sheet"
        onPressed: {
            const here = root.focusedScreen();
            UiState.sheetScreen = UiState.sheetScreen === here ? "" : here;
        }
    }
    // The power menu: on Log out from CTRL+ALT+Delete, on Power off from the power button. Again to close.
    property real lastPowerButton: 0
    function togglePower(selected) {
        const here = root.focusedScreen();
        UiState.powerSelected = selected;
        UiState.powerScreen = UiState.powerScreen === here ? "" : here;
    }
    Shortcut {
        name: "power"
        description: "Power menu"
        onPressed: root.togglePower(0)
    }
    Shortcut {
        name: "powerButton"
        description: "Power menu, on Power off (the power button)"
        onPressed: root.togglePower(3)
    }
    // The volume, brightness and keyboard backlight keys. Global shortcuts, not `qs ipc call`: a key held down repeats thirty
    // times a second, and every call was a new Qt process.
    Shortcut {
        name: "volumeUp"
        description: "Volume up"
        onPressed: Audio.step(Config.levelStep / 100)
    }
    Shortcut {
        name: "volumeDown"
        description: "Volume down"
        onPressed: Audio.step(-Config.levelStep / 100)
    }
    Shortcut {
        name: "brightnessUp"
        description: "Brightness up"
        onPressed: Brightness.step(1)
    }
    Shortcut {
        name: "brightnessDown"
        description: "Brightness down"
        onPressed: Brightness.step(-1)
    }
    Shortcut {
        name: "kbdBacklightUp"
        description: "Keyboard backlight up"
        onPressed: KbdBacklight.step(1)
    }
    Shortcut {
        name: "kbdBacklightDown"
        description: "Keyboard backlight down"
        onPressed: KbdBacklight.step(-1)
    }
    // The line's dialogs: open on the focused screen, closed by the same key.
    function toggleDialog(key) {
        const here = root.focusedScreen();
        UiState[key] = UiState[key] === here ? "" : here;
    }
    Shortcut {
        name: "clipboard"
        description: "Clipboard history"
        onPressed: root.toggleDialog("clipScreen")
    }
    Shortcut {
        name: "wallpapers"
        description: "Wallpaper picker"
        onPressed: root.toggleDialog("wallScreen")
    }
    Shortcut {
        name: "lock"
        description: "Lock the screens"
        onPressed: Lock.lock()
    }
    Shortcut {
        name: "visualiser"
        description: "Music visualiser on the line"
        onPressed: Visualiser.toggle()
    }
    Shortcut {
        name: "apps"
        description: "Every installed app"
        onPressed: root.toggleDialog("appsScreen")
    }
    Shortcut {
        name: "emoji"
        description: "Emoji picker"
        onPressed: root.toggleDialog("emojiScreen")
    }
    // Sleeve (services/Sleeve.qml): a tap puts the floating window away, a hold opens the container. Both the press and
    // the release come here (Hyprland sends a global bind's release too, whatever key or mouse button it is on).
    Shortcut {
        name: "sleeve"
        description: "Put a floating window away; hold to bring one back"
        onPressed: Sleeve.press()
        onReleased: Sleeve.release()
    }
    Shortcut {
        name: "notifications"
        description: "Open notifications and calendar"
        onPressed: root.toggleFocused("tc")
    }
    Shortcut {
        name: "quicksettings"
        description: "Open quick settings"
        onPressed: root.toggleFocused("tr")
    }
    Shortcut {
        name: "performance"
        description: "Open the performance dashboard"
        onPressed: root.toggleFocused("tp")
    }

    // qs -p <path> ipc call sleeve <function> ...: the key without the key (tests, scripts).
    IpcHandler {
        target: "sleeve"

        function press(): void {
            Sleeve.press();
        }

        function release(): void {
            Sleeve.release();
        }

        // A tap: the focused floating window away, or the container until a click.
        function tap(): void {
            Sleeve.press();
            Sleeve.release();
        }

        function close(): void {
            Sleeve.close();
        }

        function list(): string {
            return JSON.stringify(Sleeve.items);
        }

        // The open container as it is drawn: where it came out, its lines, the pick.
        function state(): string {
            return JSON.stringify({ screen: Sleeve.openScreen, mode: Sleeve.mode, anchor: [Sleeve.anchor.x, Sleeve.anchor.y], selected: Sleeve.selected,
                entries: Sleeve.entries.map(e => ({ window: e.item.title, x: Math.round(e.x), y: Math.round(e.y), rect: e.rect })), flight: Sleeve.flight?.kind ?? "",
                thread: { dir: Sleeve.threadDir, side: Sleeve.threadSide, offset: Sleeve.offset, files: Sleeve.files.length, picked: Sleeve.pickedFile, lit: Sleeve.threadLit },
                catching: Sleeve.catchScreen });
        }

        // Files as if dropped on the thread (paths, one per line): what a caught drop keeps.
        function keep(paths: string): void {
            Sleeve.keep(paths.split("\n").filter(p => p.startsWith("/")));
        }

        function files(): string {
            return JSON.stringify(Sleeve.files);
        }

        function scroll(step: int): void {
            Sleeve.scroll(step);
        }

        function remove(id: string): void {
            Sleeve.removeFile(id);
        }

        // The pointer over the open container at x, y (on its screen): what a flick picks.
        function flick(x: real, y: real): void {
            Sleeve.pointerAt(x, y);
        }
    }

    // qs -p <path> ipc call line <function> ...
    IpcHandler {
        target: "line"

        // after an add-on is installed or removed: the folders read again
        function addonRefresh(): void {
            Addons.refresh();
        }

        // before an add-on's files are removed: its objects let go, its wallpapers back to their pictures
        function addonUnload(id: string): void {
            Addons.unload(id);
        }

        function notify(app: string, title: string, body: string): void {
            Notifs.push(app, title, body);
        }

        // The demo video's runner (scripts/video): a caption for some seconds, the keys it presses, the key display on / off.
        function caption(text: string, seconds: real): void {
            Demo.say(text, seconds);
        }

        function keys(combo: string): void {
            Demo.press(combo);
        }

        function overviewPoint(screen: string, workspace: int, window: int): string {
            return Demo.overviewPoint(screen, workspace, window);
        }

        function keycast(on: bool): void {
            Demo.keycast = on;
        }

        // A flash with its reason on the middle tile. kind: "error" (coral), "ok" (green) or "accent".
        // `the-line-alert` calls this for scripts.
        function alert(kind: string, name: string, detail: string, times: int): void {
            LineState.alert(name, detail, kind === "ok" ? Theme.ok : kind === "accent" ? Theme.accent : Theme.error, times);
        }

        // The whole line lit for a moment: kind is "error", "ok" or "accent", times how often it blinks.
        function flash(kind: string, times: int): void {
            LineState.flash(kind === "ok" ? Theme.ok : kind === "accent" ? Theme.accent : Theme.error, times);
        }

        function gauge(kind: string, value: real): void {
            LineState.showGauge(kind, value);
        }

        function toggle(screen: string, panel: string): void {
            UiState.toggle(screen, panel);
        }

        function toggleFocused(panel: string): void {
            root.toggleFocused(panel);
        }

        // Opens the launcher on the focused screen with this search typed in.
        function search(text: string): void {
            if (UiState.openPanel !== "tl")
                root.toggleFocused("tl");
            UiState.launcherQuery = text;
        }

        // Says a line on top of the windows of the focused screen, like the power easter egg.
        function say(text: string): void {
            Voice.say(text, root.focusedScreen());
        }

        function cheatsheet(): void {
            const here = root.focusedScreen();
            UiState.sheetScreen = UiState.sheetScreen === here ? "" : here;
        }

        // Opens the cheat sheet on a given tab (0 = Desktop).
        function cheatsheetTab(index: int): void {
            UiState.sheetTab = index;
            UiState.sheetScreen = root.focusedScreen();
        }

        // The frozen screens of an area screenshot (session/the-line-shot).
        function freeze(on: bool): void {
            UiState.frozen = on;
        }

        // Volume, screen brightness and keyboard backlight keys: one step up (1) or down (-1), the size of the
        // "levelStep" setting. The level shows on the line, and its name and value in the clock tile.
        function volumeStep(direction: int): void {
            Audio.step(direction * Config.levelStep / 100);
        }

        function brightnessStep(direction: int): void {
            Brightness.step(direction);
        }

        function kbdStep(direction: int): void {
            KbdBacklight.step(direction);
        }

        function power(): void {
            root.togglePower(0);
        }

        // Settings > Workspaces: forget a remembered floating app.
        function forgetFloat(cls: string): void {
            FloatMemory.forget(cls);
        }

        // The power button, from acpid (session/ has no part in it: a dispatched global arrives as a key
        // release, so Shortcut.onPressed never fires).
        // The button often comes in twice per press (two ACPI devices report it): the second one is dropped.
        function powerButton(): void {
            const now = Date.now();
            if (now - root.lastPowerButton < 800)
                return;
            root.lastPowerButton = now;
            if (Config.powerButton === "suspend")
                Power.suspend();
            else if (Config.powerButton === "lock")
                Power.lock();
            else if (Config.powerButton !== "nothing")
                root.togglePower(3);
        }

        function clipboard(): void {
            root.toggleDialog("clipScreen");
        }

        function apps(): void {
            root.toggleDialog("appsScreen");
        }

        function emoji(): void {
            root.toggleDialog("emojiScreen");
        }

        function lock(): void {
            Lock.lock();
        }

        // The welcome story: on every screen (the first login's), or only on the focused one (to try it).
        function welcome(): void {
            Welcome.start("all");
        }

        function welcomeHere(): void {
            Welcome.start("one");
        }

        // Development: a lock that opens by itself after `seconds` (5 at least), whatever is typed.
        function lockTest(seconds: int): void {
            Lock.lockTest(seconds);
        }

        function visualiser(): void {
            Visualiser.toggle();
        }

        function wallpapers(): void {
            root.toggleDialog("wallScreen");
        }

        // Float / tile the focused window (SUPER+ALT+Space), remembering floated apps (FloatMemory).
        function toggleFloat(): void {
            FloatMemory.toggle();
        }

        function overview(): void {
            UiState.openPanel = "tw";
            UiState.openScreen = root.focusedScreen();
        }

        function close(): void {
            UiState.close();
        }

        function clockFace(): void {
            ClockFace.toggle();
        }
    }
}
