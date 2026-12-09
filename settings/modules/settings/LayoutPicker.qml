pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import TheLine.Ui
import Quickshell.Io
import qs.services

// Settings > Input > Keyboard layouts: the ones in use, the first at login; SUPER+Space goes to the next one.
// ↑↓ lines · Enter on a layout makes it the first, Delete takes it away · Enter on the last line lists every layout
// xkb knows (type to narrow it, variants included: "french", "bépo", "dvorak", "de"). With none, the console's own.
Item {
    id: picker

    property var setting
    property bool active: false
    property bool searching: false
    property string query: ""
    property int pick: 0
    property int cursor: 0
    property var layouts: []        // [{ layout, variant, name }]
    property string consoleLayout: "us"

    signal picked
    signal refocus

    readonly property int most: 4   // xkb holds four layouts at once
    readonly property var chosen: {
        if (Config.kbLayout === "")
            return [];
        const variants = Config.kbVariant.split(",");
        return Config.kbLayout.split(",").map((l, i) => ({ layout: l, variant: variants[i] ?? "" }));
    }
    readonly property bool full: chosen.length >= most
    readonly property int lines: chosen.length + (full ? 0 : 1)
    readonly property var matches: {
        const q = query.trim().toLowerCase();
        const free = layouts.filter(l => !chosen.some(c => c.layout === l.layout && c.variant === l.variant));
        if (q === "")
            return [{ layout: "", variant: "", name: "Only the console's layout (" + consoleLayout + ")" }]
                .concat(free.filter(l => l.variant === "").sort((a, b) => a.name.localeCompare(b.name)));
        return free.filter(l => l.name.toLowerCase().includes(q) || (l.layout + (l.variant ? ":" + l.variant : "")) === q || l.layout === q);
    }

    implicitHeight: searching ? 44 + Math.min(8, matches.length) * 34 : lines * 34 + (chosen.length > 1 ? 22 : 0)
    readonly property real cursorY: searching ? -1 : cursor * 34

    onLinesChanged: cursor = Math.min(cursor, Math.max(0, lines - 1))

    function nameOf(c) {
        return layouts.find(x => x.layout === c.layout && x.variant === c.variant)?.name ?? c.layout + (c.variant ? ":" + c.variant : "");
    }

    function save(list) {
        Config.set("kbLayout", list.map(c => c.layout).join(","));
        Config.set("kbVariant", list.some(c => c.variant !== "") ? list.map(c => c.variant).join(",") : "");
    }

    function choose(entry) {
        save(entry.layout === "" ? [] : chosen.concat([{ layout: entry.layout, variant: entry.variant }]));
        stop();
    }

    function first(i) {
        save([chosen[i]].concat(chosen.filter((c, j) => j !== i)));
        cursor = 0;
    }

    function remove(i) {
        save(chosen.filter((c, j) => j !== i));
    }

    function start() {
        searching = true;
        query = "";
        pick = 0;
        field.text = "";
        field.focusInput();
    }

    function stop() {
        searching = false;
        refocus();
    }

    function key(event) {
        const k = event.key;
        if (k === Qt.Key_Up && cursor > 0) {
            cursor--;
            return true;
        }
        if (k === Qt.Key_Down && cursor < lines - 1) {
            cursor++;
            return true;
        }
        if ((k === Qt.Key_Delete || k === Qt.Key_Backspace) && cursor < chosen.length) {
            remove(cursor);
            return true;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            if (cursor < chosen.length)
                first(cursor);
            else
                start();
            return true;
        }
        return false;
    }

    // xkb's list: "! layout" lines are "  fr   French", "! variant" lines "  azerty   fr: French (AZERTY)".
    // The console's layout: XKBLAYOUT where the distribution writes it (systemd), else the keymap's name.
    Process {
        running: true
        command: ["sh", "-c", "cat /usr/share/X11/xkb/rules/evdev.lst; echo '! console'; "
            + "x=$(sed -n 's/^XKBLAYOUT=//p' /etc/vconsole.conf); echo ${x:-$(sed -n 's/^KEYMAP=//p' /etc/vconsole.conf)}"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                let part = "";
                for (const line of text.split("\n")) {
                    if (line.startsWith("!")) {
                        part = line.slice(1).trim();
                        continue;
                    }
                    if (part === "console") {
                        if (line.trim() !== "")
                            picker.consoleLayout = line.trim().replace(/['"]/g, "").toLowerCase();
                        continue;
                    }
                    const m = line.match(/^\s+(\S+)\s+(.*)$/);
                    if (!m)
                        continue;
                    if (part === "layout")
                        out.push({ layout: m[1], variant: "", name: m[2] });
                    else if (part === "variant") {
                        const v = m[2].match(/^(\S+):\s*(.*)$/);
                        if (v)
                            out.push({ layout: v[1], variant: m[1], name: v[2] });
                    }
                }
                picker.layouts = out;
            }
        }
    }

    Column {
        visible: !picker.searching
        width: parent.width

        Repeater {
            model: picker.chosen

            ListLine {
                required property var modelData
                required property int index

                width: picker.width
                name: picker.nameOf(modelData)
                detail: modelData.layout + (modelData.variant ? ":" + modelData.variant : "")
                lit: index === 0
                under: picker.active && picker.cursor === index
                onEntered: if (picker.active) picker.cursor = index
                onClicked: {
                    picker.picked();
                    picker.first(index);
                }

                Text {
                    text: "✕"
                    font.family: Theme.fontMono
                    font.pixelSize: 12
                    color: away.hovered ? Theme.error : Theme.muted

                    HoverHandler {
                        id: away
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: {
                            picker.picked();
                            picker.remove(index);
                        }
                    }
                }
            }
        }

        ListLine {
            visible: !picker.full
            width: picker.width
            name: picker.chosen.length === 0 ? "The console's (" + picker.consoleLayout + ")" : "Add a layout"
            detail: picker.chosen.length === 0 ? "↵ choose others" : ""
            under: picker.active && picker.cursor === picker.chosen.length
            onEntered: if (picker.active) picker.cursor = picker.chosen.length
            onClicked: {
                picker.picked();
                picker.start();
            }
        }

        Text {
            visible: picker.chosen.length > 1
            x: 12
            height: 22
            verticalAlignment: Text.AlignVCenter
            text: "SUPER + Space: the next layout · ↵ makes one the first · Delete takes it away"
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.muted
        }
    }

    Column {
        visible: picker.searching
        width: parent.width

        SearchField {
            id: field

            width: parent.width
            placeholder: "Every layout is below · type to narrow (French, bépo, Dvorak, de…)"
            onTextChanged: {
                picker.query = text;
                picker.pick = 0;
            }
            onMoved: (dx, dy) => {
                if (dy !== 0 && picker.matches.length > 0)
                    picker.pick = (picker.pick + dy + picker.matches.length) % picker.matches.length;
            }
            onAccepted: if (picker.matches.length > 0) picker.choose(picker.matches[picker.pick])
            onCancelled: picker.stop()
        }

        ListView {
            id: found

            width: parent.width
            height: Math.min(8, picker.matches.length) * 34
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            WheelScroll {
                view: found
            }
            model: picker.searching ? picker.matches : []
            currentIndex: picker.pick
            highlightMoveDuration: 0
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

            delegate: ListLine {
                required property var modelData
                required property int index

                width: found.width
                name: modelData.name
                detail: modelData.layout === "" ? "" : modelData.layout + (modelData.variant ? ":" + modelData.variant : "")
                under: index === picker.pick
                onEntered: picker.pick = index
                onClicked: picker.choose(modelData)
            }
        }
    }
}
