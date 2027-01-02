pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// What can be done with a partition (its name, size, place, folder, or deleting it: a tab each, Tab goes on to the next) or
// with free space (a new partition), under its row in DiskList. Enter does it, or goes to what must be held first when it
// can lose files; Esc closes. What a size or a place would give is shown on the disk's line (`previewed`).
FocusScope {
    id: form

    required property var item
    property string fixed: ""       // why this disk's table can't be changed

    signal previewed(real start, real sectors)
    signal unpreviewed
    signal done

    property string tab: item.free ? "create" : "name"
    property string kind: Disks.kinds[0] ?? ""

    readonly property bool resizable: ["ext2", "ext3", "ext4", "btrfs", "ntfs", "swap", ""].includes(item.kind ?? "")
    readonly property bool mountable: ["ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "ntfs", "exfat", "vfat", "swap"].includes(item.kind ?? "")
    readonly property string suggested: "/mnt/" + ((item.label ?? "").toLowerCase().replace(/[^a-z0-9._-]+/g, "-").replace(/^[-.]+|-+$/g, "") || "files")

    // [{ id, label, off }], `off`: why it isn't possible
    readonly property var tabs: item.free ? [] : [
        { id: "name", label: "Name", off: "" },
        { id: "size", label: "Size", off: fixed || (!resizable ? "the size of " + Disks.kindName(item.kind) + " can't be changed"
            : item.held !== "" && (item.after < 2 * Disks.mib || item.kind === "ntfs" || item.kind === "swap") ? item.held + ": it can only grow, into free space right after it" : "") },
        { id: "move", label: "Move", off: fixed || item.held || (item.before < 2 * Disks.mib && item.after < 2 * Disks.mib ? "no free space before or after it" : "") },
        { id: "folder", label: item.kind === "swap" ? "Swap" : "Folder", off: !mountable ? "nothing on it can be mounted" : (item.held !== "" && item.mount !== "swap" ? item.held : "") },
        { id: "delete", label: "Delete", off: fixed || item.held }
    ]
    readonly property string off: tabs.find(t => t.id === tab)?.off ?? ""

    readonly property real least: item.free ? 16 * Disks.mib : item.held !== "" ? item.sectors : Math.max(8 * Disks.mib, Math.ceil(Math.max(0, item.used) / 512))
    readonly property real most: item.free ? item.sectors : item.sectors + item.after

    implicitHeight: column.implicitHeight + 22
    height: implicitHeight

    function start() {
        Qt.callLater(show, tab);
    }

    function gb(sectors) {
        return String(Math.round(sectors * 512 / 1e7) / 100);
    }
    function sectors(text) {
        const v = parseFloat(text.trim().replace(",", "."));
        return isFinite(v) && v >= 0 ? Math.round(v * 1e9 / 512) : -1;
    }

    function show(id) {
        tab = id;
        if (id === "name") {
            first.text = item.label;
        } else if (id === "size") {
            first.text = gb(item.sectors);
        } else if (id === "move") {
            first.text = gb(item.before);
        } else if (id === "folder") {
            first.text = item.atStart !== "" ? item.atStart : suggested;
        } else if (id === "create") {
            first.text = gb(item.sectors);
            second.text = "";
        }
        if (off !== "" || id === "delete" || (id === "folder" && item.kind === "swap"))
            keysOnly.forceActiveFocus();
        else
            first.focusInput();
    }

    function nextTab(d) {
        if (tabs.length > 0)
            show(tabs[(tabs.findIndex(t => t.id === tab) + d + tabs.length) % tabs.length].id);
    }

    // What the number typed gives: { start, sectors }, or { wrong }: why it can't be. null: no number in this tab.
    readonly property var place: {
        if (tab !== "size" && tab !== "move" && tab !== "create")
            return null;
        const n = sectors(first.text);
        if (n < 0)
            return { wrong: "a number of GB" };
        const top = tab === "move" ? item.before + item.after : most;
        // an end typed back as it is shown, rounded
        const near = end => Math.abs(n - end) * 512 < 1e7;
        const v = near(top) ? top : tab === "size" && near(item.sectors) ? item.sectors : tab !== "move" && near(least) ? least : n;
        if (v > top)
            return { wrong: gb(top) + " GB at most" };
        if (tab === "move")
            return { start: item.start - item.before + v, sectors: item.sectors };
        if (v < least)
            return { wrong: item.held ? "it can only grow: " + item.held : gb(least) + " GB at least" + (item.used > 0 ? ": what is on it" : "") };
        return { start: item.start, sectors: v };
    }
    readonly property string wrong: off === "" ? place?.wrong ?? "" : ""
    onPlaceChanged: {
        if (place && !place.wrong && off === "")
            previewed(place.start, place.sectors);
        else
            unpreviewed();
    }

    // ↑ ↓ in a number: its two ends
    function jump(up) {
        first.text = gb(tab === "move" ? (up ? 0 : item.before + item.after) : up ? most : least);
    }

    // nothing to do yet: the size or the place it has
    readonly property bool same: !item.free && place !== null && !place.wrong && Math.abs(place.start - item.start) < Disks.mib && Math.abs(place.sectors - item.sectors) < Disks.mib
    readonly property bool shrinks: tab === "size" && place !== null && place.sectors < item.sectors && item.kind !== "swap"
    readonly property bool held: off === "" && !same && (tab === "delete" || tab === "move" && wrong === "" || shrinks)

    function accept() {
        if (off !== "" || wrong !== "" || same)
            return;
        if (held)
            keysOnly.forceActiveFocus();
        else
            go();
    }

    function go() {
        const name = item.name;
        if (tab === "name")
            Disks.order("name", item, [first.text.trim()], "Naming " + name + "…");
        else if (tab === "size")
            Disks.order("resize", item, [place.sectors], "Changing the size of " + name + "…");
        else if (tab === "move")
            Disks.order("move", item, [place.start], "Moving " + name + "…");
        else if (tab === "delete")
            Disks.order("delete", item, [], "Deleting " + name + "…");
        else if (tab === "create" && kind !== "")
            Disks.order("create", item, [item.start, place.sectors, kind, second.text.trim()], "Making the partition…");
        else if (tab === "folder" && (item.kind === "swap" ? item.atStart !== "" : first.text.trim() === ""))
            Disks.order("unassign", item, [], "Letting go of " + name + "…");
        else if (tab === "folder")
            Disks.order("assign", item, [item.kind === "swap" ? "swap" : first.text.trim()], "Mounting " + name + "…");
        else
            return;
        done();
    }

    readonly property string help: {
        if (off !== "")
            return off.charAt(0).toUpperCase() + off.slice(1);
        if (wrong !== "")
            return wrong.charAt(0).toUpperCase() + wrong.slice(1);
        switch (tab) {
        case "name":
            return "↵ saves the name that file managers show";
        case "size":
            return "GB, from " + gb(least) + (item.used < 0 && item.held === "" ? " (what is on it is checked first)" : "") + " to " + gb(most) + "   ·   ↑ all the free space after it   ·   ↓ the least";
        case "move":
            return "GB of free space left before it, 0 to " + gb(item.before + item.after) + "   ·   ↑ to the start   ·   ↓ to the end";
        case "folder":
            return item.kind === "swap" ? (item.atStart !== "" ? "↵ no longer uses it as swap" : "↵ uses it as swap, now and at every start")
                : item.atStart !== "" ? "↵ mounts it there, now and at every start   ·   empty: no longer" : "↵ mounts it there, now and at every start: in /mnt, or in your home";
        case "create":
            return "GB, up to " + gb(most) + "   ·   ↑ ↓ the next field   ·   ↵ makes it";
        }
        return "";
    }
    readonly property string warning: tab === "delete" ? "Everything on " + item.name + (item.label ? " (" + item.label + ")" : "") + " is lost."
        + (item.type.toLowerCase() === "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" ? " A system on this computer may start from it." : "")
        : tab === "move" ? "Every byte is copied: it can take long, and a power cut in the middle loses files. Keep a copy elsewhere, and the computer plugged in."
        : "Files are moved out of the way first. Keep a copy elsewhere of what matters."

    readonly property var kindHelp: ({
        ext4: "Linux's usual one: for files used from here", btrfs: "Linux, with compression and snapshots", ntfs: "Windows' own, Linux writes on it too",
        exfat: "read and written by Windows, macOS and Linux", vfat: "read by everything, files of 4 GB at most", swap: "memory on disk"
    })

    Rectangle {
        anchors.fill: parent
        color: Theme.surface
    }

    Column {
        id: column
        x: 12
        y: 6
        width: parent.width - 24
        spacing: 10

        Row {
            visible: form.tabs.length > 0
            height: 24
            spacing: 18

            Repeater {
                model: form.tabs

                Item {
                    id: tabItem

                    required property var modelData
                    readonly property bool current: form.tab === modelData.id

                    width: tabText.implicitWidth
                    height: 22

                    Text {
                        id: tabText
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: tabItem.modelData.label
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: tabItem.current ? Theme.text : Theme.muted
                        opacity: tabItem.modelData.off !== "" && !tabItem.current ? 0.5 : 1
                    }
                    Rectangle {
                        y: parent.height - 1
                        width: parent.width
                        height: 1
                        color: tabItem.modelData.id === "delete" ? Theme.error : Theme.accent
                        opacity: tabItem.current ? 1 : 0

                        Behavior on opacity {
                            NumberAnimation { duration: Anim.hover }
                        }
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        onTapped: form.show(tabItem.modelData.id)
                    }
                }
            }
        }

        SearchField {
            id: first
            visible: form.off === "" && form.tab !== "delete" && !(form.tab === "folder" && form.item.kind === "swap")
            width: parent.width
            placeholder: form.tab === "name" ? "No name" : form.tab === "folder" ? "No folder: mounted only when asked" : "GB"
            onAccepted: form.accept()
            onCancelled: form.done()
            onMoved: (dx, dy) => {
                if (form.tab === "create" && dy > 0)
                    keysOnly.forceActiveFocus();
                else if (dy && (form.tab === "size" || form.tab === "move"))
                    form.jump(dy < 0);
            }
            onKeyPressed: event => form.tabKey(event)
        }

        // a new partition: its kind (← →), then its name
        Row {
            visible: form.tab === "create"
            height: 22
            spacing: 18

            Repeater {
                model: Disks.kinds

                Item {
                    id: kindItem

                    required property string modelData
                    readonly property bool current: form.kind === modelData

                    width: kindText.implicitWidth
                    height: 22

                    Text {
                        id: kindText
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: Disks.kindName(kindItem.modelData)
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: kindItem.current ? Theme.text : Theme.muted
                    }
                    Rectangle {
                        y: parent.height - 1
                        width: parent.width
                        height: keysOnly.activeFocus ? 2 : 1
                        color: Theme.accent
                        visible: kindItem.current
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        onTapped: form.kind = kindItem.modelData
                    }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: form.kindHelp[form.kind] ?? "the tools that make partitions are missing (sfdisk, partx)"
                font.family: Theme.fontMono
                font.pixelSize: 10
                color: Theme.muted
            }
        }
        SearchField {
            id: second
            visible: form.tab === "create"
            width: parent.width
            placeholder: "Its name   (it can stay empty)"
            onAccepted: form.accept()
            onCancelled: form.done()
            onMoved: (dx, dy) => { if (dy < 0) keysOnly.forceActiveFocus(); }
        }

        Text {
            visible: text !== ""
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: form.help
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: form.wrong !== "" ? Theme.error : Theme.muted
        }
        Text {
            visible: form.held
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: form.warning
            font.family: Theme.fontUi
            font.pixelSize: 12
            font.weight: Font.Medium
            color: Theme.read
        }
        HoldButton {
            id: hold
            visible: form.held
            width: parent.width
            height: 40
            label: (keysOnly.activeFocus ? "Hold ↵ to " : "Hold to ") + (form.tab === "delete" ? "delete it" : form.tab === "move" ? "move it" : "make it smaller")
            onConfirmed: form.go()
        }
    }

    function tabKey(event) {
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            nextTab(event.key === Qt.Key_Tab ? 1 : -1);
            event.accepted = true;
        }
    }

    // The keyboard when no text is being typed: the tabs, the kinds, what must be held.
    Item {
        id: keysOnly

        onActiveFocusChanged: if (!activeFocus) hold.release()
        Keys.onPressed: event => {
            const k = event.key;
            const enter = k === Qt.Key_Return || k === Qt.Key_Enter;
            event.accepted = true;
            if (k === Qt.Key_Escape) {
                form.done();
            } else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
                form.tabKey(event);
            } else if (form.tab === "create" && (k === Qt.Key_Left || k === Qt.Key_Right)) {
                const i = Disks.kinds.indexOf(form.kind) + (k === Qt.Key_Left ? -1 : 1);
                form.kind = Disks.kinds[Math.max(0, Math.min(Disks.kinds.length - 1, i))];
            } else if (form.tab === "create" && (k === Qt.Key_Up || k === Qt.Key_Down || enter)) {
                (k === Qt.Key_Up ? first : second).focusInput();
            } else if (k === Qt.Key_Left || k === Qt.Key_Right) {
                form.nextTab(k === Qt.Key_Left ? -1 : 1);
            } else if (k === Qt.Key_Up && form.held && form.tab !== "delete") {
                first.focusInput();
            } else if (enter && !event.isAutoRepeat) {
                if (form.held)
                    hold.press();
                else
                    form.accept();
            }
        }
        Keys.onReleased: event => {
            if (!event.isAutoRepeat && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter))
                hold.release();
        }
    }
}
