pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings > Displays > Resolution: the selected screen's resolution, closed to one line, and the refresh rates it has
// at that resolution under it. Enter (or a click) opens the list of resolutions, sharpest first; ↑↓ and Enter pick,
// Esc closes. ← → change the refresh rate. Nothing reaches the screen before Apply.
Item {
    id: modes

    property var setting
    property bool active: false
    property bool open: false
    property int cursor: 0

    signal picked

    readonly property var all: Displays.options("mode").map(m => {
        const v = m.value.match(/^(\d+)x(\d+)@([\d.]+)$/);
        return { value: m.value, size: v[1] + "x" + v[2], w: Number(v[1]), h: Number(v[2]), hz: v[3] };
    })
    readonly property string inUse: Displays.valueOf("mode")
    readonly property string size: inUse.split("@")[0]
    readonly property string hz: inUse.split("@")[1] ?? ""
    readonly property var sizes: all.filter((m, i) => all.findIndex(o => o.size === m.size) === i)
    readonly property var rates: all.filter(m => m.size === size)

    readonly property int shownRows: Math.min(8, sizes.length)
    implicitHeight: 34 + (open ? shownRows * 34 : rates.length > 1 ? 30 : 0)
    // the view keeps in sight the closed line, or the whole open list (which scrolls by itself)
    readonly property real cursorY: open ? 34 : 0
    readonly property real cursorH: open ? shownRows * 34 : 34

    onActiveChanged: if (!active) open = false

    function openList() {
        cursor = Math.max(0, sizes.findIndex(m => m.size === size));
        open = true;
        list.positionViewAtIndex(cursor, ListView.Center);
    }

    function chooseSize(m) {
        // the rate in use if that resolution has it, else its fastest
        const same = all.find(o => o.size === m.size && o.hz === hz);
        Displays.setOption("mode", (same ?? m).value);
        open = false;
    }

    function stepRate(dir) {
        const i = rates.findIndex(m => m.hz === hz);
        const next = rates[Math.max(0, Math.min(rates.length - 1, i + dir))];
        if (next)
            Displays.setOption("mode", next.value);
    }

    function key(event) {
        const k = event.key;
        const accept = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space;
        if (open) {
            if (k === Qt.Key_Up || k === Qt.Key_Down)
                cursor = Math.max(0, Math.min(sizes.length - 1, cursor + (k === Qt.Key_Up ? -1 : 1)));
            else if (accept)
                chooseSize(sizes[cursor]);
            else if (k === Qt.Key_Escape)
                open = false;
            else
                return false;
            return true;
        }
        if (accept && sizes.length > 0) {
            openList();
            return true;
        }
        if ((k === Qt.Key_Left || k === Qt.Key_Right) && rates.length > 1) {
            // the rates run fastest first
            stepRate(k === Qt.Key_Left ? -1 : 1);
            return true;
        }
        return false;
    }

    ListLine {
        width: parent.width
        name: modes.size.replace("x", " × ")
        detail: Math.round(Number(modes.hz)) + " Hz"
        trailing: modes.open ? "▴" : "▾"
        under: modes.active && !modes.open
        onClicked: {
            modes.picked();
            if (modes.open)
                modes.open = false;
            else
                modes.openList();
        }
    }

    Row {
        visible: !modes.open && modes.rates.length > 1
        x: 12
        y: 38
        spacing: 16

        Repeater {
            model: modes.rates

            Text {
                required property var modelData
                readonly property bool chosen: modelData.hz === modes.hz

                textFormat: Text.PlainText
                text: Number(modelData.hz).toFixed(Number(modelData.hz) % 1 ? 2 : 0) + " Hz"
                font.family: Theme.fontMono
                font.pixelSize: 11
                color: chosen ? Theme.accent : Theme.muted

                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    onTapped: {
                        modes.picked();
                        Displays.setOption("mode", parent.modelData.value);
                    }
                }
            }
        }
    }

    ListView {
        id: list

        visible: modes.open
        y: 34
        width: parent.width
        height: modes.shownRows * 34
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        WheelScroll {
            view: list
        }
        model: modes.open ? modes.sizes : []
        currentIndex: modes.cursor
        highlightMoveDuration: 0
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: ListLine {
            required property var modelData
            required property int index

            width: list.width
            name: modelData.w + " × " + modelData.h
            lit: modelData.size === modes.size
            trailing: lit ? "in use" : ""
            under: modes.cursor === index
            onEntered: modes.cursor = index
            onClicked: modes.chooseSize(modelData)
        }
    }
}
