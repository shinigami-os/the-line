pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings > Displays has changes that were only drawn, and the section is being left: apply them, drop them, or stay.
// `settingsView` is the settings view (its askApply and answer()).
Item {
    required property Item settingsView

    anchors.fill: parent
    visible: opacity > 0
    opacity: settingsView.askApply !== null ? 1 : 0

    Behavior on opacity {
        NumberAnimation { duration: Anim.hover }
    }

    // Clicks don't reach the page under it; a click outside the box stays on the page.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.5

        TapHandler {
            onTapped: settingsView.askApply = null
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: 460
        height: 150
        color: Theme.bg
        border.width: 1
        border.color: Theme.borderStrong

        Rectangle {
            width: 2
            height: parent.height
            color: Theme.accent
        }

        Column {
            x: 26
            y: 22
            spacing: 6

            Text {
                text: "Apply the changes to your screens?"
                font.family: Theme.fontUi
                font.pixelSize: 16
                font.weight: Font.Medium
                color: Theme.text
            }
            Text {
                text: "They are tried at once: Enter then keeps them, or they go back in 15 s."
                font.family: Theme.fontUi
                font.pixelSize: 11
                color: Theme.muted
            }
        }

        Row {
            x: 26
            y: parent.height - 44
            spacing: 24

            Repeater {
                model: [
                    { keys: "↵", text: "Apply", act: 1 },
                    { keys: "Del", text: "Don't apply", act: 0 },
                    { keys: "Esc", text: "Stay here", act: -1 }
                ]

                Row {
                    id: choice

                    required property var modelData

                    spacing: 8

                    Text {
                        textFormat: Text.PlainText
                        text: choice.modelData.keys
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.muted
                    }
                    Text {
                        textFormat: Text.PlainText
                        text: choice.modelData.text
                        font.family: Theme.fontUi
                        font.pixelSize: 12
                        font.weight: choice.modelData.act === 1 ? Font.DemiBold : Font.Medium
                        color: choice.modelData.act === 1 ? Theme.accent : Theme.text
                    }

                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        onTapped: {
                            if (choice.modelData.act < 0)
                                settingsView.askApply = null;
                            else
                                settingsView.answer(choice.modelData.act === 1);
                        }
                    }
                }
            }
        }
    }
}
