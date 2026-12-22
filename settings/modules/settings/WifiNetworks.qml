pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings > Network > Networks around: scanned while the section is open. The connected one is lit; signal is
// drawn as four short bars, the way the status tile does. Enter connects (a new secured network asks its password
// right there, one with accounts a user name too) or disconnects the connected one; Delete forgets a saved one. The last line
// is for a network that doesn't show its name.
Item {
    id: wifi

    property var setting
    property bool active: false
    property int cursor: 0
    property var asking: null   // the network whose fields are being filled ({ hidden: true }: the one to name)

    signal picked
    signal refocus

    readonly property var list: Net.networks
    readonly property int count: list.length + (Net.wifiEnabled ? 1 : 0)
    readonly property real listHeight: lines.y + count * 34
    implicitHeight: listHeight + form.height + (Net.error !== "" ? 24 : 0)
    readonly property real cursorY: asking ? listHeight : lines.y + cursor * 34
    readonly property real cursorH: asking ? form.height : 34

    function ask(net) {
        asking = net;
        form.start();
    }

    function activate(net) {
        if (!net)
            return;
        if (net.active) {
            Net.disconnect(net);
        } else if (net.secure && !net.known) {
            ask(net);
        } else {
            Net.connect(net, "");
        }
    }

    function key(event) {
        const k = event.key;
        const n = list.length;
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space;
        if (k === Qt.Key_Up && cursor > 0) {
            cursor--;
            return true;
        }
        if (k === Qt.Key_Down && cursor < count - 1) {
            cursor++;
            return true;
        }
        if (enter && cursor === n && count > n) {
            ask({ hidden: true });
            return true;
        }
        if (n > cursor && enter) {
            activate(list[cursor]);
            return true;
        }
        if (n > cursor && (k === Qt.Key_Delete) && list[cursor].known) {
            Net.forget(list[cursor]);
            return true;
        }
        return false;
    }

    onListChanged: cursor = Math.min(cursor, Math.max(0, count - 1))

    Text {
        visible: wifi.list.length === 0
        x: 12
        y: 9
        textFormat: Text.PlainText
        text: Net.wifiEnabled ? "Looking for networks…" : "Wi-Fi is off"
        font.family: Theme.fontMono
        font.pixelSize: 11
        color: Theme.muted
    }

    Column {
        id: lines
        y: wifi.list.length === 0 ? 34 : 0
        width: parent.width

        Repeater {
            model: wifi.list

            ListLine {
                id: entry

                required property var modelData
                required property int index

                width: wifi.width
                name: entry.modelData.ssid
                detail: [entry.modelData.active ? "connected" : "", entry.modelData.known && !entry.modelData.active ? "saved" : "",
                    entry.modelData.enterprise ? "with an account" : entry.modelData.secure ? "secured" : "open"].filter(t => t !== "").join("  ·  ")
                lit: entry.modelData.active
                under: wifi.active && wifi.cursor === entry.index
                onEntered: wifi.cursor = entry.index
                onClicked: {
                    wifi.picked();
                    wifi.cursor = entry.index;
                    wifi.activate(entry.modelData);
                }

                // Signal: four bars, lit up to the strength; "connecting" while it does.
                Row {
                    spacing: 2

                    Text {
                        visible: Net.busy === entry.modelData.ssid
                        text: "connecting  "
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        color: Theme.accent
                    }
                    Repeater {
                        model: 4

                        Rectangle {
                            required property int index

                            y: 13 - height   // bottoms aligned: the tallest bar is 13
                            width: 3
                            height: 4 + index * 3
                            color: entry.modelData.signal > index * 25 ? (entry.modelData.active ? Theme.accent : Theme.text) : Theme.border
                        }
                    }
                }
            }
        }

        ListLine {
            visible: Net.wifiEnabled
            width: wifi.width
            name: "Hidden network…"
            detail: "one that doesn't show its name"
            under: wifi.active && wifi.cursor === wifi.list.length
            trailing: Net.joiningHidden ? "connecting" : ""
            trailingColor: Theme.accent
            onEntered: wifi.cursor = wifi.list.length
            onClicked: {
                wifi.picked();
                wifi.cursor = wifi.list.length;
                wifi.ask({ hidden: true });
            }
        }
    }

    // What the network needs to let this computer in, under the list.
    WifiForm {
        id: form

        y: wifi.listHeight
        width: parent.width
        net: wifi.asking
        onDone: {
            wifi.asking = null;
            wifi.refocus();
        }
    }

    Text {
        visible: Net.error !== ""
        x: 12
        y: wifi.implicitHeight - 20
        textFormat: Text.PlainText
        text: Net.error
        font.family: Theme.fontMono
        font.pixelSize: 10
        color: Theme.error
    }
}
