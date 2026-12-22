pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

// What a Bluetooth device asks while it is paired, from here or from the settings app (BluetoothDialog on the focused
// screen). Until it is answered BlueZ waits, a minute at most.
Singleton {
    id: root

    readonly property var agent: loader.item
    readonly property string kind: agent?.kind ?? ""
    readonly property bool active: kind !== ""
    readonly property bool types: kind === "pin" || kind === "passkey"   // the answer is typed
    readonly property bool shows: kind === "show"                        // nothing to answer here: the code is typed on the device

    property string opened: ""   // the screen focused when it was asked
    readonly property string screen: Quickshell.screens.some(s => s.name === opened) ? opened : Quickshell.screens[0]?.name ?? ""
    property string window: ""   // the window that had the keyboard: it gets it back when the dialog closes

    onActiveChanged: {
        if (active) {
            window = Hyprland.activeToplevel?.address ?? "";
            opened = Hyprland.focusedMonitor?.name ?? "";
        } else if (window !== "") {
            Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + window + "\" })");
        }
    }

    function accept(text) {
        if (!shows)
            agent.accept(text);
    }

    function reject() {
        agent.reject();
    }

    LazyLoader {
        id: loader
        active: true
        source: "BluetoothAnswers.qml"
    }
}
