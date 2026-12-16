import QtQuick
import TheLine.Ui

// One line of the status panel's Wi-Fi and Bluetooth views: a name, a muted detail, a status at the right. `lit` marks
// the one in use with the accent tick. `action` (e.g. "forget") takes the status's place while the pointer is on the line.
Item {
    id: line

    property string name
    property string detail
    property string status
    property color statusColor: Theme.muted
    property bool lit: false
    property string action
    readonly property bool acting: action !== "" && hover.hovered && slot.children.length === 0
    default property alias extra: slot.data   // replaces `status` (the signal bars)

    signal clicked
    signal actionClicked

    height: 34

    Rectangle {
        anchors.fill: parent
        color: hover.hovered ? Theme.surface2 : "transparent"

        Behavior on color {
            ColorAnimation { duration: Anim.hover }
        }
    }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: 2
        height: 14
        color: Theme.accent
        visible: line.lit
    }
    Text {
        id: nameText
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, line.width * 0.5)
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: line.name
        font.family: Theme.fontUi
        font.pixelSize: 13
        font.weight: Font.Medium
        color: Theme.text
    }
    Text {
        anchors.left: nameText.right
        anchors.leftMargin: 10
        anchors.right: slot.children.length > 0 ? slot.left : line.acting ? actionText.left : statusText.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: line.detail
        font.family: Theme.fontMono
        font.pixelSize: 10
        color: Theme.muted
    }
    Text {
        id: statusText
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: slot.children.length === 0 && !line.acting
        textFormat: Text.PlainText
        text: line.status
        font.family: Theme.fontMono
        font.pixelSize: 10
        color: line.statusColor
    }
    Text {
        id: actionText
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: line.acting
        textFormat: Text.PlainText
        text: line.action
        font.family: Theme.fontMono
        font.pixelSize: 10
        color: actionHover.hovered ? Theme.error : Theme.muted

        HoverHandler {
            id: actionHover
        }
    }
    Item {
        id: slot
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: childrenRect.width
        height: childrenRect.height
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        onTapped: {
            if (line.acting && actionHover.hovered)
                line.actionClicked();
            else
                line.clicked();
        }
    }
}
