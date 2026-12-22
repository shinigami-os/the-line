pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// One release in a tool's changelog: its day, its version and whether it is here, then what changed, told for everyone or
// with the technical details (the toggle at the top of the page).
Item {
    id: release

    property var setting
    property bool active: false

    signal picked

    readonly property var entry: setting?.entry ?? ({})
    readonly property bool here: Changelogs.here(setting?.tool ?? "", entry)
    readonly property bool unread: Changelogs.isNew(setting?.tool ?? "", entry)
    readonly property var lines: (Config.changelogTechnical && entry.technical?.length > 0 ? entry.technical : entry.plain) ?? []

    implicitHeight: text.implicitHeight

    function key(event) {
        return false;
    }

    TapHandler {
        onTapped: release.picked()
    }

    Column {
        id: text
        width: parent.width
        spacing: 7

        Row {
            spacing: 12
            bottomPadding: 2

            Text {
                id: day
                textFormat: Text.PlainText
                text: new Date(release.entry.date + "T12:00").toLocaleDateString(Qt.locale("en_GB"), "d MMMM yyyy")
                font.family: Theme.fontUi
                font.pixelSize: 13
                font.weight: Font.Medium
                color: Theme.text
            }
            Text {
                anchors.baseline: day.baseline
                visible: release.entry.release !== undefined
                textFormat: Text.PlainText
                text: release.entry.release ?? ""
                font.family: Theme.fontMono
                font.pixelSize: 11
                color: Theme.muted
            }
            Text {
                anchors.baseline: day.baseline
                visible: !release.here || release.unread
                text: release.here ? "new" : "in the next update"
                font.family: Theme.fontMono
                font.pixelSize: 11
                color: Theme.accent
            }
        }
        Repeater {
            model: release.lines

            Text {
                required property string modelData

                width: Math.min(text.width, 640)
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: modelData
                font.family: Theme.fontUi
                font.pixelSize: 12
                lineHeight: 1.25
                color: Theme.text
                opacity: 0.85
            }
        }
    }
}
