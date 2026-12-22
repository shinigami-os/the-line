import QtQuick
import TheLine.Ui
import qs.services

// The clock tile's panel (the top-centre tile grown, ClockTile): the clock and the calendar on the left, the
// notification centre on the right.
Item {
    id: panel

    required property Item clock   // the clock tile this panel belongs to
    required property bool shown

    // The calendar comes back to the current month every time the panel closes.
    onShownChanged: if (!shown) calendar.monthOffset = 0

    // Left half: analog clock, calendar under it.
    Item {
        id: leftHalf
        width: 300
        height: parent.height

        PanelItem {
            order: 0
            shown: panel.shown
            x: (leftHalf.width - width) / 2
            y: 12
            width: 140
            height: 140

            // Analog by default; today's date in the calendar swaps in the binary clock.
            AnalogClock {
                size: 140
                live: panel.shown && !ClockFace.binary
                opacity: ClockFace.binary ? 0 : 1

                Behavior on opacity {
                    NumberAnimation { duration: Anim.base }
                }
            }
            BinaryClock {
                size: 140
                live: panel.shown && ClockFace.binary
                opacity: ClockFace.binary ? 1 : 0

                Behavior on opacity {
                    NumberAnimation { duration: Anim.base }
                }
            }
        }

        PanelItem {
            order: 2
            shown: panel.shown
            x: 12
            y: 164
            width: leftHalf.width - 24
            height: calendar.implicitHeight + 18

            Rectangle {
                y: 0
                width: parent.width
                height: 1
                color: Theme.border
            }
            Calendar {
                id: calendar
                x: 4
                y: 10
                width: parent.width - 8
            }
        }
    }

    // The cut: a vertical divider between the two halves.
    PanelItem {
        order: 1
        shown: panel.shown
        x: 300
        width: 1
        height: parent.height

        Rectangle {
            anchors.fill: parent
            color: Theme.border
        }
    }

    // Right half: notification centre, controls at the bottom.
    NotificationList {
        clock: panel.clock
        shown: panel.shown
    }
}
