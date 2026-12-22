pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings > Updates, the first row: what there is to install, and what can be done about it. Enter installs it (or looks
// again when there is nothing). While flux works, the last thing it said.
Item {
    id: entry

    property var setting
    property bool active: false

    signal picked

    readonly property bool working: Updater.doing !== "" || Updater.asking
    readonly property var lines: Updates.system.map(s => ({ name: ({ flux: "flux", base: "Kira base", kernel: "Shinigami, the kernel" })[s.name] ?? s.name,
        text: s.from.replace(/^.*-shinigami-/, "") + " → " + s.to.replace(/^.*-shinigami-/, "") }))
        .concat(Updates.packages.map(p => ({ name: p.name, text: p.to })))
    readonly property int most: 10

    implicitHeight: list.y + list.implicitHeight

    function key(event) {
        const k = event.key;
        if (k !== Qt.Key_Return && k !== Qt.Key_Enter && k !== Qt.Key_Space)
            return false;
        if (Updater.flux && !working)
            Updater.run([Updates.count > 0 ? "install" : "look"]);
        return true;
    }

    component Action: Text {
        id: action

        required property string what

        visible: Updater.flux && !entry.working
        textFormat: Text.PlainText
        font.family: Theme.fontMono
        font.pixelSize: 11
        font.weight: Font.DemiBold

        HoverHandler {
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: {
                entry.picked();
                Updater.run([action.what]);
            }
        }
    }

    Row {
        id: state
        spacing: 18

        Text {
            textFormat: Text.PlainText
            text: !Updater.flux ? "flux isn't here: your distribution updates this computer"
                : Updater.asking && Updater.doing === "" ? "asking for your password…"
                : Updater.doing === "look" ? "looking…" : Updater.doing === "install" ? "installing…"
                : Updates.count > 0 ? Updates.label : "up to date"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: entry.working ? Theme.accent : Updates.count > 0 ? Theme.text : Theme.muted
        }
        Action {
            what: "install"
            visible: Updater.flux && !entry.working && Updates.count > 0
            text: "Update now"
            color: Theme.accent
        }
        Action {
            what: "look"
            text: "Look again"
            color: Theme.text
        }
        Text {
            visible: Updater.flux && !entry.working && Updater.looked !== ""
            textFormat: Text.PlainText
            text: "looked " + Updater.looked
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
        Text {
            visible: entry.active && Updater.flux && !entry.working
            textFormat: Text.PlainText
            text: Updates.count > 0 ? "↵ update" : "↵ look"
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.muted
        }
    }

    Column {
        id: list
        y: state.implicitHeight + (children.some(c => c.visible && c.height > 0) ? 10 : 0)
        width: parent.width
        spacing: 5

        Text {
            visible: text !== ""
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: entry.working ? Updater.line : Updater.error
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: entry.working ? Theme.muted : Theme.error
        }
        Text {
            visible: Updates.restart && !entry.working
            textFormat: Text.PlainText
            text: "Restart to finish: a new kernel or base starts with the computer"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.accent
        }
        Repeater {
            model: entry.lines.slice(0, entry.most)

            Item {
                id: update

                required property var modelData

                width: list.width
                height: 16

                Text {
                    width: 300
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: update.modelData.name
                    font.family: Theme.fontUi
                    font.pixelSize: 12
                    color: Theme.text
                }
                Text {
                    x: 312
                    width: parent.width - x
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: update.modelData.text
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    color: Theme.muted
                }
            }
        }
        Text {
            visible: entry.lines.length > entry.most
            textFormat: Text.PlainText
            text: "and " + (entry.lines.length - entry.most) + " more"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
    }
}
