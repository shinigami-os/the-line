import QtQuick
import TheLine.Ui
import qs.services

// One of Kira's tools under What's new: the version that is here, a mark when its changelog has something you haven't read,
// and what the next update brings. Enter opens its changelog.
Item {
    id: entry

    property var setting
    property bool active: false

    signal picked

    readonly property string tool: setting?.tool ?? ""
    readonly property bool unread: Changelogs.news(tool) > 0
    readonly property int coming: Changelogs.coming(tool)

    implicitHeight: 24

    function key(event) {
        const k = event.key;
        if (k !== Qt.Key_Return && k !== Qt.Key_Enter && k !== Qt.Key_Space)
            return false;
        AddonStore.openSection(setting.page);
        return true;
    }

    Row {
        spacing: 18

        Text {
            textFormat: Text.PlainText
            text: Updates.versions[entry.tool] ?? "not here"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.text
        }
        Row {
            visible: entry.unread
            spacing: 6

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 5
                height: 5
                color: Theme.accent
            }
            Text {
                text: "new"
                font.family: Theme.fontMono
                font.pixelSize: 11
                color: Theme.accent
            }
        }
        Text {
            visible: entry.coming > 0
            textFormat: Text.PlainText
            text: entry.coming === 1 ? "1 release to install" : entry.coming + " releases to install"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
        Text {
            text: "What's new ›"
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Theme.text

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: {
                    entry.picked();
                    AddonStore.openSection(entry.setting.page);
                }
            }
        }
        Text {
            visible: entry.active
            text: "↵ open"
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.muted
        }
    }
}
