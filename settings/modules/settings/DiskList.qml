pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings > Storage > Disks: each disk as a line drawn to scale (its partitions thicker on it, what is full in the
// accent, free space bare), then one row per partition and per free space. Enter opens a row (PartitionForm) on what can
// be done with it; while a size or a place is typed there, the disk's line shows where it would be.
Item {
    id: list

    property var setting
    property bool active: false
    property int cursor: 0
    property string openId: ""
    property var preview: null          // { id, start, sectors }, from the open form
    readonly property bool open: openId !== ""

    signal picked
    signal refocus

    // the disks stay as they were read while a row is open: what is typed there is about them
    property var disks: Disks.disks
    readonly property var items: disks.reduce((all, d) => all.concat(d.items), [])
    readonly property int headH: 54
    readonly property int rowH: 34
    property real formHeight: 0

    readonly property real cursorY: {
        let y = 0;
        let i = 0;
        for (const d of disks) {
            y += headH;
            if (cursor < i + d.items.length)
                return y + (cursor - i) * rowH;
            i += d.items.length;
            y += d.items.length * rowH + (d.fixed !== "" ? 24 : 0) + column.spacing;
        }
        return y;
    }
    readonly property real cursorH: rowH + (open ? formHeight : 0)

    implicitHeight: column.implicitHeight

    Connections {
        target: Disks
        function onDisksChanged() {
            if (!list.open)
                list.take();
        }
    }

    function take() {
        disks = Disks.disks;
        cursor = Math.max(0, Math.min(cursor, items.length - 1));
    }

    onActiveChanged: if (!active && open) close()

    function openRow(i) {
        if (i < 0 || i >= items.length || Disks.busy !== "")
            return;
        cursor = i;
        Disks.error = "";
        Disks.note = "";
        openId = items[i].id;
    }

    function close() {
        openId = "";
        preview = null;
        formHeight = 0;
        take();
        refocus();
    }

    function key(event) {
        const k = event.key;
        if (k === Qt.Key_Up && cursor > 0) {
            cursor--;
            return true;
        }
        if (k === Qt.Key_Down && cursor < items.length - 1) {
            cursor++;
            return true;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            openRow(cursor);
            return true;
        }
        return false;
    }

    function typeName(p) {
        switch (p.type.toLowerCase()) {
        case "c12a7328-f81f-11d2-ba4b-00a0c93ec93b": return "EFI, it starts the computer";
        case "e3c9e316-0b5c-4db8-817d-f92df00215ae": return "reserved by Windows";
        case "de94bba4-06d1-4d40-a16a-bfd50179d6ac": return "Windows recovery";
        }
        return p.kind === "" ? "nothing known on it" : "";
    }

    Column {
        id: column
        width: parent.width
        spacing: 10

        Repeater {
            model: list.disks

            Column {
                id: disk

                required property var modelData
                required property int index
                readonly property int first: list.disks.slice(0, index).reduce((n, d) => n + d.items.length, 0)

                width: list.width

                Item {
                    width: parent.width
                    height: list.headH

                    Text {
                        x: 12
                        y: 8
                        textFormat: Text.PlainText
                        text: (disk.modelData.model || disk.modelData.name) + (disk.modelData.removable ? "   removable" : "")
                        font.family: Theme.fontUi
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: Theme.text
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        y: 10
                        textFormat: Text.PlainText
                        text: disk.modelData.name + "   " + Disks.size(disk.modelData.size)
                            + (disk.modelData.table === "dos" ? "   MBR" : disk.modelData.table === "" ? "   empty" : "")
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        color: Theme.muted
                    }

                    // the disk, to scale
                    Item {
                        id: map
                        x: 12
                        y: 40
                        width: parent.width - 22
                        height: 1

                        function at(sector) {
                            return Math.round(width * sector / disk.modelData.sectors);
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Theme.borderStrong
                        }
                        Repeater {
                            model: disk.modelData.items.filter(p => p.part)

                            Rectangle {
                                id: seg

                                required property var modelData
                                readonly property bool lit: list.active && list.items[list.cursor]?.id === modelData.id

                                x: map.at(modelData.start)
                                width: Math.max(2, map.at(modelData.start + modelData.sectors) - x - 2)
                                height: lit ? 7 : 3
                                y: -Math.floor(height / 2)
                                color: lit ? Theme.read : Theme.borderStrong

                                Behavior on height {
                                    NumberAnimation { duration: Anim.hover; easing.type: Anim.easing }
                                }

                                Rectangle {
                                    visible: seg.modelData.used >= 0
                                    width: Math.max(1, parent.width * seg.modelData.used / seg.modelData.size)
                                    height: parent.height
                                    color: seg.modelData.used > seg.modelData.size * 0.9 ? Theme.error : Theme.accent
                                }
                            }
                        }
                        // where it would be
                        Rectangle {
                            visible: list.preview !== null && disk.modelData.items.some(p => p.id === list.preview.id)
                            x: visible ? map.at(list.preview.start) : 0
                            width: visible ? Math.max(3, map.at(list.preview.start + list.preview.sectors) - x - 2) : 0
                            y: -7
                            height: 15
                            color: "transparent"
                            border.width: 1
                            border.color: Theme.accent
                        }
                    }
                }

                Text {
                    visible: disk.modelData.fixed !== ""
                    x: 24
                    height: 24
                    verticalAlignment: Text.AlignVCenter
                    textFormat: Text.PlainText
                    text: "Its partitions keep their size and place: " + disk.modelData.fixed
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    color: Theme.muted
                }

                Repeater {
                    model: disk.modelData.items

                    Column {
                        id: entry

                        required property var modelData
                        required property int index
                        readonly property int at: disk.first + index
                        readonly property bool opened: list.openId === modelData.id

                        width: list.width

                        ListLine {
                            width: parent.width
                            height: list.rowH
                            name: entry.modelData.free ? "Free space" : entry.modelData.label || entry.modelData.name
                            detail: entry.modelData.free ? "" : [entry.modelData.label !== "" ? entry.modelData.name : "", list.typeName(entry.modelData),
                                entry.modelData.mount === "swap" ? "in use as swap" : entry.modelData.mount !== "" ? "on " + entry.modelData.mount
                                : entry.modelData.atStart !== "" ? "not mounted, goes on " + entry.modelData.atStart : ""].filter(t => t !== "").join("   ")
                            trailing: (entry.modelData.used >= 0 ? Disks.size(entry.modelData.used) + " of " : "") + Disks.size(entry.modelData.size)
                                + (entry.modelData.kind ? "   " + Disks.kindName(entry.modelData.kind) : "")
                            lit: entry.modelData.part === true && entry.modelData.mount !== ""
                            under: (list.active && list.cursor === entry.at) || entry.opened
                            onEntered: if (!list.open) list.cursor = entry.at
                            onClicked: {
                                const mine = entry.opened;
                                if (list.open)
                                    list.close();
                                list.picked();
                                if (!mine)
                                    list.openRow(entry.at);
                            }
                        }
                        Loader {
                            width: parent.width
                            active: entry.opened
                            visible: active
                            onLoaded: item.start()
                            sourceComponent: PartitionForm {
                                width: entry.width
                                item: entry.modelData
                                fixed: disk.modelData.fixed
                                onHeightChanged: list.formHeight = height
                                onPreviewed: (start, sectors) => list.preview = { id: entry.modelData.id, start: start, sectors: sectors }
                                onUnpreviewed: list.preview = null
                                onDone: list.close()
                            }
                        }
                    }
                }
            }
        }
    }
}
