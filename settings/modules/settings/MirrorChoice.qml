pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings > Displays > Mirror: the selected screen shows its own picture, or another screen's.
// ↑↓ lines · Enter (or a click) picks.
Item {
    id: mirrors

    property var setting
    property bool active: false
    property int cursor: 0

    signal picked

    readonly property var current: Displays.current
    readonly property var list: !current ? [] : [{ value: "", name: "Its own picture" }].concat(
        Displays.screens.filter(s => s.name !== current.name && Displays.placed(s)).map(s => ({ value: s.name, name: "Mirror " + s.name, detail: s.desc })))

    implicitHeight: Math.max(1, list.length) * 34
    readonly property real cursorY: cursor * 34

    onListChanged: cursor = Math.max(0, list.findIndex(m => m.value === (current?.mirror ?? "")))

    function key(event) {
        const k = event.key;
        if (k === Qt.Key_Up && cursor > 0) {
            cursor--;
            return true;
        }
        if (k === Qt.Key_Down && cursor < list.length - 1) {
            cursor++;
            return true;
        }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) && list[cursor]) {
            Displays.set("mirror", list[cursor].value);
            return true;
        }
        return false;
    }

    Column {
        width: parent.width

        Repeater {
            model: mirrors.list

            ListLine {
                required property var modelData
                required property int index

                width: mirrors.width
                name: modelData.name
                detail: mirrors.list.length === 1 ? "no other screen to mirror" : (modelData.detail ?? "")
                lit: modelData.value === (mirrors.current?.mirror ?? "")
                under: mirrors.active && mirrors.cursor === index
                onEntered: if (mirrors.active) mirrors.cursor = index
                onClicked: {
                    mirrors.picked();
                    mirrors.cursor = index;
                    Displays.set("mirror", modelData.value);
                }
            }
        }
    }
}
