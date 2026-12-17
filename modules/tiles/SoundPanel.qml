pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// The status panel's sound view (the "plays on" line, or a right-click on Volume): the outputs, then the inputs, the one
// in use lit; a click makes it the one in use. The switch mutes the output.
Item {
    id: snd

    required property bool shown

    signal back

    height: 330

    SubHeader {
        id: head
        width: parent.width
        title: "Sound"
        on: !Audio.muted
        onBack: snd.back()
        onSwitched: Audio.setMuted(!Audio.muted)
    }

    Rectangle {
        y: head.height + 4
        width: parent.width
        height: 1
        color: Theme.border
    }

    Flickable {
        y: head.height + 6
        width: parent.width
        height: panelFooter.y - y - 4
        contentHeight: lists.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: lists
            width: parent.width

            Repeater {
                model: [
                    { title: "Plays on", nodes: Audio.outputs, used: Audio.sink },
                    { title: "Listens with", nodes: Audio.inputs, used: Audio.source }
                ]

                Column {
                    id: group

                    required property var modelData

                    width: lists.width
                    visible: modelData.nodes.length > 0

                    Text {
                        x: 4
                        height: 26
                        verticalAlignment: Text.AlignBottom
                        bottomPadding: 6
                        textFormat: Text.PlainText
                        text: group.modelData.title
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        color: Theme.muted
                    }

                    Repeater {
                        model: group.modelData.nodes

                        DeviceRow {
                            required property var modelData

                            width: group.width
                            name: Audio.label(modelData)
                            detail: Audio.kind(modelData)
                            status: modelData === group.modelData.used ? "in use" : ""
                            statusColor: Theme.accent
                            lit: modelData === group.modelData.used
                            onClicked: Audio.setDefault(modelData)
                        }
                    }
                }
            }
        }
    }

    Text {
        id: panelFooter
        x: 4
        y: parent.height - height
        width: parent.width - 8
        elide: Text.ElideRight
        text: "click to switch · ‹ or right-click goes back"
        font.family: Theme.fontMono
        font.pixelSize: 11
        color: Theme.muted
    }
}
