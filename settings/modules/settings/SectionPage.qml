pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// One section of Settings, as the box shows it (SettingsView): its name, its groups and rows, the row that has the
// keyboard. `settingsView` is the settings view, `keySink` the item that takes the keys when a row gives them back.
Item {
    id: page

    required property Item settingsView
    required property Item keySink


    readonly property var sec: Registry.sections[settingsView.shown]
    readonly property var settings: Registry.settingsOf(sec.id)
    // Groups and rows in order: { group } or { setting, index }.
    readonly property var items: {
        const out = [];
        let last = "";
        settings.forEach((s, i) => {
            if (s.group !== last) {
                out.push({ group: s.group });
                last = s.group;
            }
            out.push({ setting: s, index: i });
        });
        return out;
    }

    PanelItem {
        order: 0
        shown: settingsView.contentShown
        x: 28
        y: 22
        width: parent.width - 56
        height: 40

        // A page opened from another one: the way back for the mouse (Esc for the keyboard).
        Item {
            visible: !!page.sec.parent
            x: -10
            width: title.x + title.width + 16
            height: 34

            Text {
                x: 10
                y: title.baselineOffset - baselineOffset
                text: "‹"
                font.family: Theme.fontMono
                font.pixelSize: 24
                color: backHover.hovered ? Theme.accent : Theme.muted

                Behavior on color {
                    ColorAnimation { duration: Anim.hover }
                }
            }
            HoverHandler {
                id: backHover
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: page.settingsView.guard(() => {
                    page.settingsView.back();
                    page.keySink.forceActiveFocus();
                })
            }
        }
        Text {
            id: title
            x: page.sec.parent ? 26 : 0
            textFormat: Text.PlainText
            text: page.sec.name
            font.family: Theme.fontUi
            font.pixelSize: 24
            font.weight: Font.Light
            color: Theme.text
        }
        Text {
            anchors.left: title.right
            anchors.leftMargin: 12
            anchors.baseline: title.baseline
            textFormat: Text.PlainText
            // a hidden section: its parent's number and name
            text: String(Registry.spineIndex(settingsView.shown) + 1).padStart(2, "0")
                + (page.sec.parent ? "  ·  " + (Registry.section(page.sec.parent)?.name ?? "") : "")
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.accent
        }
    }

    // What the system helper is doing, or why it didn't work (System, Sign-in, Power, Network: the password prompts).
    Text {
        readonly property bool here: ["system", "signin", "power", "network"].indexOf(page.sec.id) >= 0
        visible: here && (Sys.busy !== "" || Sys.error !== "")
        x: 28
        y: 60
        textFormat: Text.PlainText
        text: Sys.busy !== "" ? Sys.busy : Sys.error
        font.family: Theme.fontMono
        font.pixelSize: 11
        color: Sys.busy !== "" ? Theme.accent : Theme.error
    }

    // Storage: what is being done to a disk, or why it wasn't.
    Text {
        visible: page.sec.id === "storage" && text !== ""
        x: 28
        y: 60
        width: parent.width - 56
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: Disks.busy !== "" ? Disks.busy : Disks.error !== "" ? Disks.error : Disks.note
        font.family: Theme.fontMono
        font.pixelSize: 11
        color: Disks.busy !== "" ? Theme.accent : Disks.error !== "" ? Theme.error : Theme.muted
    }

    // Add-ons: flux at work (its last line), or why it didn't; Kagemusha: why the decoy didn't come.
    Text {
        readonly property string busy: AddonStore.busy !== "" ? (AddonStore.doing === "install" ? "Installing " : "Removing ")
            + AddonStore.busy + "…" + (AddonStore.lines.length > 0 ? "  " + AddonStore.lines[AddonStore.lines.length - 1] : "") : ""
        readonly property string error: page.sec.id === "kagemusha" ? Kage.error : AddonStore.error
        visible: (page.sec.id === "addons" || page.sec.id === "kagemusha") && (busy !== "" || error !== "")
        x: 28
        y: 60
        width: parent.width - 56
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: page.sec.id === "addons" && busy !== "" ? busy : error
        font.family: Theme.fontMono
        font.pixelSize: 11
        color: page.sec.id === "addons" && busy !== "" ? Theme.accent : Theme.error
    }

    // Displays: a change waiting to be kept, or why one was refused.
    Row {
        visible: page.sec.id === "displays" && (Displays.pending || Displays.dirty || Displays.error !== "")
        x: 28
        y: 60
        spacing: 18

        Text {
            textFormat: Text.PlainText
            text: Displays.error !== "" ? Displays.error : Displays.pending ? "Keep these settings? Going back in " + Displays.countdown + " s"
                : "Not applied yet: the screens change on Apply (or Esc)"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Displays.error !== "" ? Theme.error : Theme.accent
        }
        Text {
            visible: Displays.dirty && !Displays.pending
            text: "Apply"
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Theme.text

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: Displays.apply()
            }
        }
        Text {
            visible: Displays.dirty && !Displays.pending
            text: "Undo"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: Displays.discard()
            }
        }
        Text {
            visible: Displays.pending
            text: "↵ keep"
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Theme.text

            TapHandler {
                onTapped: Displays.keep()
            }
        }
        Text {
            visible: Displays.pending
            text: "Esc go back"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted

            TapHandler {
                onTapped: Displays.revert()
            }
        }
    }

    Flickable {
        id: flick

        x: 28
        y: 74
        width: parent.width - 56
        height: parent.height - y - 18
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        WheelScroll {
            id: wheelScroll
            view: flick
        }

        function bring(y) {
            Registry.mouse = false;
            wheelScroll.glideTo(y);
        }

        // Keeps the selected row in view; a row taller than the view keeps its own cursor's line in view.
        function reveal(item) {
            const row = settingsView.currentRow;
            if (item.height > height - 40 && row && row.cursorY >= 0) {
                follow();
                return;
            }
            const top = item.y;
            const bottom = item.y + item.height;
            if (top < contentY)
                bring(Math.max(0, top - 30));
            else if (bottom > contentY + height)
                bring(bottom - height + 8);
        }

        // Inside a tall row: its own cursor's line stays in view.
        function follow() {
            const row = settingsView.currentRow;
            if (!row || row.cursorY < 0)
                return;
            const top = row.mapToItem(list, 0, row.cursorY).y;
            if (top < contentY + 20)
                bring(Math.max(0, top - 40));
            else if (top + row.cursorH > contentY + height - 8)
                bring(Math.min(list.implicitHeight - height, top + row.cursorH - height + 40));
        }

        Connections {
            target: settingsView.currentRow

            // the mouse is already on what it selects: the page stays still
            // later: the cursor's height and the row's own are updated in the same turn
            function onCursorYChanged() {
                if (!Registry.mouse)
                    Qt.callLater(flick.follow);
            }
            // what opens under the cursor (a field and what it finds) comes into view too
            function onCursorHChanged() {
                if (!Registry.mouse)
                    Qt.callLater(flick.follow);
            }
        }

        Column {
            id: list
            width: flick.width

            Repeater {
                model: page.items

                PanelItem {
                    id: entry

                    required property var modelData
                    required property int index
                    readonly property bool isGroup: modelData.group !== undefined
                    readonly property bool selected: !isGroup && settingsView.area === "content" && settingsView.rowIndex === modelData.index

                    order: 1 + index
                    shown: settingsView.contentShown
                    width: list.width
                    height: isGroup ? (index === 0 ? 26 : 44) : (rowLoader.item ? rowLoader.item.height : 52)

                    onSelectedChanged: {
                        if (selected) {
                            settingsView.currentRow = rowLoader.item;
                            if (!Registry.mouse)
                                flick.reveal(entry);
                        }
                    }

                    Text {
                        id: groupTitle
                        visible: entry.isGroup
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        textFormat: Text.PlainText
                        text: (entry.modelData.group ?? "").toUpperCase()
                        font.family: Theme.fontUi
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.9
                        color: Theme.muted
                    }
                    // Displays: which screen the rows below are about
                    Text {
                        visible: entry.modelData.group === "The picked screen" && Displays.current !== null
                        anchors.left: groupTitle.right
                        anchors.leftMargin: 10
                        anchors.baseline: groupTitle.baseline
                        textFormat: Text.PlainText
                        text: (Displays.current?.name ?? "") + (Displays.current?.mirror ? "  mirrors " + Displays.current.mirror : "")
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.accentSoft
                    }

                    Loader {
                        id: rowLoader
                        active: !entry.isGroup
                        width: parent.width
                        onLoaded: {
                            if (entry.selected) {
                                settingsView.currentRow = item;
                                revealLater.restart();
                            }
                        }

                        // A jump selects the row before it exists: reveal it once the list has its heights.
                        Timer {
                            id: revealLater
                            interval: 50
                            onTriggered: flick.reveal(entry)
                        }
                        sourceComponent: SettingRow {
                            width: entry.width
                            setting: entry.modelData.setting
                            selected: entry.selected
                            follows: settingsView.contentShown && !settingsView.held
                            onRefocus: keySink.forceActiveFocus()
                            onPicked: {
                                if (settingsView.area === "search")
                                    return;
                                settingsView.area = "content";
                                settingsView.rowIndex = entry.modelData.index;
                                keySink.forceActiveFocus();
                            }
                        }
                    }
                }
            }
        }
    }
}
