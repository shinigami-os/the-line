pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings > Network > VPN: the ones NetworkManager knows, on or off with Enter. The last line adds one from a WireGuard
// file: it opens the list of those found in the home folder and in Downloads.
Item {
    id: vpn

    property var setting
    property bool active: false
    property int cursor: 0
    property bool choosing: false
    property string removing: ""   // the uuid Delete was pressed on once: its key may exist nowhere else

    signal picked

    readonly property var lines: Net.vpns.map(v => ({ vpn: v })).concat([{ add: true }]).concat(choosing ? Net.vpnFiles.map(f => ({ file: f })) : [])
    readonly property bool nothing: choosing && Net.vpnFiles.length === 0
    readonly property real cursorY: cursor * 34

    implicitHeight: (lines.length + (nothing ? 1 : 0)) * 34

    onLinesChanged: cursor = Math.min(cursor, lines.length - 1)
    onCursorChanged: removing = ""
    onActiveChanged: removing = ""

    function activate(line) {
        removing = "";
        if (line.vpn) {
            Net.toggleVpn(line.vpn);
        } else if (line.add) {
            choosing = !choosing;
            Net.findVpnFiles();
        } else {
            Net.importVpn(line.file);
            choosing = false;
        }
    }

    function key(event) {
        const k = event.key;
        const line = lines[cursor];
        if (k === Qt.Key_Up && cursor > 0) {
            cursor--;
            return true;
        }
        if (k === Qt.Key_Down && cursor < lines.length - 1) {
            cursor++;
            return true;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            activate(line);
            return true;
        }
        if (k === Qt.Key_Delete && line.vpn) {
            if (removing === line.vpn.uuid)
                Net.removeVpn(line.vpn);
            removing = removing === line.vpn.uuid ? "" : line.vpn.uuid;
            return true;
        }
        return false;
    }

    Column {
        width: parent.width

        Repeater {
            model: vpn.lines

            ListLine {
                required property var modelData
                required property int index
                readonly property var v: modelData.vpn ?? null

                width: vpn.width
                name: v ? v.name : modelData.add ? "Add a WireGuard file…" : modelData.file.split("/").pop()
                detail: v || modelData.add ? "" : modelData.file.replace(/\/[^\/]*$/, "")
                trailing: !v ? "" : vpn.removing === v.uuid ? "Delete again removes it" : Net.busy === v.uuid ? "…" : v.active ? "on" : "off"
                trailingColor: v && vpn.removing === v.uuid ? Theme.error : v?.active ? Theme.accent : Theme.muted
                lit: v?.active ?? false
                under: vpn.active && vpn.cursor === index
                onEntered: vpn.cursor = index
                onClicked: {
                    vpn.picked();
                    vpn.cursor = index;
                    vpn.activate(modelData);
                }
            }
        }
        Text {
            visible: vpn.nothing
            x: 12
            height: 34
            verticalAlignment: Text.AlignVCenter
            text: "No WireGuard file (.conf) in your home folder or in Downloads"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
    }
}
