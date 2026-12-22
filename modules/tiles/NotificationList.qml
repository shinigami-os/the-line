import QtQuick
import TheLine.Ui
import qs.services

// The right half of the clock tile's panel (ClockTile): the notification centre, its cards (a click runs a card's action,
// a swipe dismisses it), do not disturb and clear all at the bottom.
Item {
    id: rightHalf

    required property Item clock   // the clock tile this half of its panel belongs to
    required property bool shown

    x: 301
    width: clock.openW - 301
    height: parent.height

    readonly property real inner: width - 24

    PanelItem {
        order: 1
        shown: rightHalf.shown
        x: 12
        y: 12
        width: rightHalf.inner
        height: 28

        Text {
            y: 4
            x: 4
            text: "NOTIFICATIONS"
            font.family: Theme.fontUi
            font.pixelSize: 11
            font.weight: Font.DemiBold
            font.letterSpacing: 0.9
            color: Theme.muted
        }
        Text {
            y: 4
            anchors.right: parent.right
            anchors.rightMargin: 4
            textFormat: Text.PlainText
            text: Notifs.list.length + (Notifs.list.length === 1 ? " item" : " items")
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
    }

    PanelItem {
        visible: Notifs.list.length === 0
        order: 2
        shown: rightHalf.shown
        x: 12
        y: 44
        width: rightHalf.inner
        height: 36

        Text {
            x: 4
            y: 10
            text: "Nothing new."
            font.family: Theme.fontUi
            font.pixelSize: 12
            font.weight: Font.Medium
            color: Theme.muted
        }
    }

    Column {
        x: 12
        y: 44
        width: rightHalf.inner
        spacing: 4

        Repeater {
            model: Notifs.cards

            PanelItem {
                id: card

                required property var model
                required property int index

                order: 2 + index
                shown: rightHalf.shown
                width: rightHalf.inner
                height: cardCol.implicitHeight + 18

                Rectangle {
                    anchors.fill: parent
                    color: cardHover.hovered ? Theme.surface2 : "transparent"
                    border.width: 1
                    border.color: card.model.read ? Theme.border : Theme.borderStrong

                    Behavior on color {
                        ColorAnimation { duration: Anim.hover }
                    }
                }

                // Click: the notification's default action, then it's gone.
                HoverHandler {
                    id: cardHover
                }
                TapHandler {
                    onTapped: Notifs.activate(card.model.nid)
                }

                // Swipe it sideways to dismiss it (no action taken): past a third of its width it leaves, else it
                // slides back. Only here, in the list: the toast on the line has no swipe.
                DragHandler {
                    id: swipe
                    target: card
                    xAxis.enabled: true
                    yAxis.enabled: false
                    onActiveChanged: {
                        if (active)
                            return;
                        if (Math.abs(card.x) > card.width / 3) {
                            card.leaving = true;
                            card.x = card.x < 0 ? -card.width * 1.1 : card.width * 1.1;
                        } else {
                            card.x = 0;
                        }
                    }
                }
                property bool leaving: false
                Behavior on x {
                    enabled: !swipe.active
                    NumberAnimation {
                        duration: Anim.base
                        easing.type: Anim.easing
                        onRunningChanged: if (!running && card.leaving) Notifs.dismiss(card.model.nid)
                    }
                }

                Column {
                    id: cardCol
                    x: 10
                    y: 9
                    width: parent.width - 20
                    spacing: 2

                    Item {
                        width: parent.width
                        height: 14

                        Text {
                            textFormat: Text.PlainText
                            text: card.model.app
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            color: Theme.muted
                        }
                        Text {
                            anchors.right: parent.right
                            textFormat: Text.PlainText
                            text: card.model.time
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            color: Theme.muted
                        }
                    }
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: card.model.title
                        font.family: Theme.fontUi
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: card.model.body
                        font.family: Theme.fontUi
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Theme.muted
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // Controls: do not disturb, clear all.
    PanelItem {
        order: 6
        shown: rightHalf.shown
        x: 12
        y: rightHalf.height - 12 - 36
        width: rightHalf.inner
        height: 36

        Row {
            spacing: 8

            Rectangle {
                width: (rightHalf.inner - 8) / 2
                height: 36
                border.width: 1
                border.color: Notifs.quiet ? Theme.accent : (dndHover.hovered ? Theme.borderStrong : Theme.border)
                color: Notifs.quiet ? Theme.accentTint : "transparent"

                Behavior on border.color {
                    ColorAnimation { duration: Anim.base }
                }
                Behavior on color {
                    ColorAnimation { duration: Anim.base }
                }

                Text {
                    anchors.centerIn: parent
                    // on by the button, or by the schedule (Settings > Notifications) until its end
                    textFormat: Text.PlainText
                    text: Notifs.dnd ? "Do not disturb · on" : Notifs.quiet ? "Do not disturb · until " + Config.dndTo : "Do not disturb"
                    font.family: Theme.fontUi
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Theme.text
                }
                HoverHandler { id: dndHover }
                TapHandler { onTapped: Notifs.dnd = !Notifs.dnd }
            }

            Rectangle {
                width: (rightHalf.inner - 8) / 2
                height: 36
                border.width: 1
                border.color: clearHover.hovered ? Theme.borderStrong : Theme.border
                color: "transparent"

                Behavior on border.color {
                    ColorAnimation { duration: Anim.hover }
                }

                Text {
                    anchors.centerIn: parent
                    text: "Clear all"
                    font.family: Theme.fontUi
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: clearHover.hovered ? Theme.accent : Theme.text
                }
                HoverHandler { id: clearHover }
                TapHandler { onTapped: Notifs.clear() }
            }
        }
    }
}
