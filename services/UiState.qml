pragma Singleton

import QtQuick
import Quickshell

// Which panel is open, and on which screen. Only one at a time.
Singleton {
    id: root

    property string openPanel: ""   // "" | "tl" | "tc" | "tr"
    property string openScreen: ""

    // The screens the clipboard history and the emoji picker are open on ("" for closed).
    property string clipScreen: ""
    property string emojiScreen: ""
    // The screen the viewer of every app (SUPER+SHIFT+A) is open on.
    property string appsScreen: ""
    // Coming back from the lock: the unlock curtain plays on every screen (modules/lock/UnlockCurtain.qml).
    property bool unlocking: false

    // The screen the wallpaper picker (SUPER+T) is open on.
    property string wallScreen: ""

    // The screen the power menu is open on ("" for closed), and the action it opens on.
    property string powerScreen: ""
    property int powerSelected: 0

    // An area screenshot is being selected: the screens show their frozen capture. (If the script that froze them dies,
    // they thaw by themselves after a minute: a stale capture over every window would be there for good.)
    property bool frozen: false
    onFrozenChanged: if (frozen) freezeLimit.restart(); else freezeLimit.stop()
    Timer {
        id: freezeLimit
        interval: 60000
        onTriggered: root.frozen = false
    }

    // The screen the cheat sheet is open on ("" for closed).
    property string sheetScreen: ""
    property int sheetTab: 0   // the tab it opens on

    // Hyprland's resize mode (SUPER+R) is on.
    property bool resizing: false

    // The launcher's search text (one launcher is open at a time).
    property string launcherQuery: ""

    // Who has the keyboard. The window Hyprland calls active (its address, without 0x; "" after a switch to an empty
    // workspace), read from Hyprland's own events (shell.qml): Quickshell keeps reporting the last window, and the focused
    // screen can show an empty workspace while a window on another screen still takes the keys (the pointer moved
    // there: Hyprland moves the screen's focus, not the keyboard's). And the screen whose wallpaper has it (a click on
    // the bare desktop gives it the keyboard; Hyprland goes on naming the last window meanwhile, and the pointer on a
    // window takes it back).
    property string keyboardWindow: ""
    property string desktopKeys: ""
    readonly property bool desktopFocused: desktopKeys !== "" || keyboardWindow === ""

    function setDesktopKeys(screen, on) {
        if (on)
            desktopKeys = screen;
        else if (desktopKeys === screen)
            desktopKeys = "";
    }

    Component.onCompleted: HyprIpc.json("j/activewindow", reply => root.keyboardWindow = (reply?.address ?? "").replace(/^0x/, ""))

    // A screen unplugged: nothing may stay open on it (a panel on a vanished screen made every later notification count as
    // read, and never toast).
    Connections {
        target: Quickshell

        function onScreensChanged() {
            const names = Quickshell.screens.map(s => s.name);
            for (const key of ["clipScreen", "emojiScreen", "appsScreen", "wallScreen", "powerScreen", "sheetScreen"]) {
                if (root[key] !== "" && !names.includes(root[key]))
                    root[key] = "";
            }
            if (root.openScreen !== "" && !names.includes(root.openScreen))
                root.close();
        }
    }

    function isOpen(screenName, panel) {
        return openPanel === panel && openScreen === screenName;
    }

    function toggle(screenName, panel) {
        if (isOpen(screenName, panel)) {
            close();
        } else {
            openPanel = panel;
            openScreen = screenName;
        }
    }

    function close() {
        openPanel = "";
        openScreen = "";
    }

    // The line's dialogs open on `screenName` (not the polkit one, which stays until it is answered).
    function closeDialogs(screenName) {
        for (const key of ["sheetScreen", "powerScreen", "clipScreen", "emojiScreen", "appsScreen", "wallScreen"]) {
            if (root[key] === screenName)
                root[key] = "";
        }
    }
}
