import QtQuick
import TheLine.Ui

// A tiny key hint at the end of a row of choices: the key that changes them (WallpaperStrip).
Rectangle {
    property string label

    width: capText.implicitWidth + 8
    height: 14
    color: "transparent"
    border.width: 1
    border.color: Theme.border

    Text {
        id: capText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: parent.label
        font.family: Theme.fontMono
        font.pixelSize: 9
        color: Theme.muted
    }
}
