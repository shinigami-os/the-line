import QtQuick
import TheLine.Ui

// A dialog's way out: what it does and its key. `main` is the one Enter presses.
Rectangle {
    id: button

    property string label
    property string key
    property bool main: false

    signal clicked

    width: row.implicitWidth + 24
    height: 36
    color: hover.hovered ? Theme.surface2 : "transparent"
    border.width: 1
    border.color: main ? Theme.accent : Theme.borderStrong

    Behavior on color {
        ColorAnimation { duration: Anim.hover }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8

        Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: button.label
            font.family: Theme.fontUi
            font.pixelSize: 13
            font.weight: Font.Medium
            color: Theme.text
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: button.key
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
    }

    HoverHandler {
        id: hover
    }
    TapHandler {
        onTapped: button.clicked()
    }
}
