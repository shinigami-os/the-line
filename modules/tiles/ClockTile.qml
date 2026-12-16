import QtQuick
import TheLine.Ui
import qs.services

// Top-centre tile: clock and date. Notifications arrive here (toast) and it grows into the notifications panel.
Tile {
    id: tile

    required property string screenName
    property bool fullscreen: false

    // A toast shows on this screen only if it started while the tiles were here (not in fullscreen),
    // so leaving fullscreen never reveals a toast that nothing drew.
    property bool toastHere: false

    Connections {
        target: Notifs

        function onToastChanged() {
            tile.toastHere = Notifs.toast !== null && !tile.fullscreen && LineState.pulseOn(tile.screenName);
            // add-ons hear of each toast shown here (Rinne sends a glider in under the line)
            if (tile.toastHere)
                Addons.api.toastShown(tile.screenName);
        }
    }

    anchorSide: "center"
    // While the line shows a level (volume, brightness, keyboard backlight), the clock gives way to its name and
    // exact value, so you know which one the line is showing.
    // An alert (LineState.alert) takes the same place: what is wrong, and its value, in the alert's colour.
    readonly property bool alertShown: LineState.alertOn(screenName) && mode === "rest"
    readonly property bool levelShown: (LineState.gaugeKind !== "" || alertShown) && mode === "rest"
    // An add-on's readout (LineState.showReadout) takes it too: its name and value.
    readonly property string levelName: alertShown ? LineState.alertName : LineState.gaugeKind === "addon" ? LineState.readoutName
        : ({ "vol": "Volume", "bri": "Brightness", "kbd": "Keyboard backlight" })[LineState.gaugeKind] ?? ""
    readonly property string levelValue: alertShown ? LineState.alertDetail : LineState.gaugeKind === "addon" ? LineState.readoutText
        : LineState.gaugeKind === "vol" && Audio.muted ? "muted" : Math.round(LineState.gaugeValue * 100) + "%"

    readonly property bool badgeShown: Notifs.unread > 0 && !open
    restW: levelShown ? Math.max(152, levelRow.implicitWidth + 40)
        : (ClockFace.binary ? 176 : Config.clock12h ? 172 : 152) + (tile.badgeShown ? badge.width + 10 : 0)
    toastW: LineState.toastW
    toastH: LineState.toastH
    openW: 720
    openH: Theme.tileHeight + 380

    // While the pulse draws this tile, the frame is exactly where the dashes are: the width grows as they run out
    // along the line, the height as they run down the sides. The fill follows fillLag behind.
    function frameW(ms) {
        const r = Math.max(0, ms - Anim.pulse) / Anim.pulseWrap * LineState.wrapTotal;
        return 2 * Math.min(toastW / 2, Math.max(restW / 2, 56 + r));
    }

    function frameH(ms) {
        const r = Math.max(0, ms - Anim.pulse) / Anim.pulseWrap * LineState.wrapTotal;
        return Math.min(toastH, Math.max(restH, r - (toastW / 2 - 56.5) + 1));
    }

    driven: LineState.pulseActive && LineState.pulseAround && mode !== "open" && !fullscreen && LineState.pulseOn(screenName)
    drivenW: frameW(LineState.pulseMs)
    drivenH: frameH(LineState.pulseMs)
    drivenFillW: frameW(LineState.pulseMs - Anim.fillLag)
    drivenFillH: frameH(LineState.pulseMs - Anim.fillLag)

    // The calendar comes back to the current month every time the panel closes.
    onOpenChanged: if (!open) calendar.monthOffset = 0

    mode: UiState.isOpen(screenName, "tc") ? "open" : (toastHere ? "toast" : "rest")

    // Top row: the clock is a button.
    Rectangle {
        anchors.fill: parent
        color: press.pressed ? Theme.surface2 : "transparent"

        Behavior on color {
            ColorAnimation { duration: Anim.press }
        }

        MouseArea {
            id: press
            anchors.fill: parent
            onClicked: UiState.toggle(tile.screenName, "tc")
        }

        Row {
            id: levelRow
            anchors.centerIn: parent
            spacing: 10
            opacity: tile.levelShown ? 1 : 0

            Behavior on opacity {
                NumberAnimation { duration: Anim.base }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: tile.levelName
                font.family: Theme.fontUi
                font.pixelSize: 13
                font.weight: Font.Medium
                color: Theme.text
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: tile.levelValue
                visible: text !== ""
                font.family: Theme.fontMono
                font.pixelSize: 15
                color: tile.alertShown ? LineState.alertColor : Theme.accent
            }
        }

        Row {
            anchors.centerIn: parent
            opacity: tile.levelShown ? 0 : 1

            Behavior on opacity {
                NumberAnimation { duration: Anim.base }
            }
            spacing: 10

            // HH:mm with the seconds as a small accent superscript (13:49²²). The ticking part is the tile's accent,
            // like the active workspace on the left and the CPU graph on the right. With the binary face: Unix time,
            // its last two digits as the superscript.
            Row {
                id: clockRow

                // (the 12-hour clock: 1:49 + the seconds + a small muted pm; Config.clockText)
                readonly property string unix: String(Math.floor(Time.now.getTime() / 1000))
                readonly property string main: ClockFace.binary ? unix.slice(0, unix.length - 2) : Config.clockText(Time.now, false)
                readonly property string secs: ClockFace.binary ? unix.slice(-2) : Qt.formatTime(Time.now, "ss")

                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    id: mainTime
                    textFormat: Text.PlainText
                    text: clockRow.main
                    font.family: ClockFace.binary ? Theme.fontMono : Theme.fontUi
                    font.pixelSize: ClockFace.binary ? 15 : 17
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
                Text {
                    anchors.top: mainTime.top
                    anchors.topMargin: 1
                    visible: Time.seconds
                    textFormat: Text.PlainText
                    text: clockRow.secs
                    font.family: Theme.fontMono
                    font.pixelSize: 9
                    font.weight: Font.Medium
                    color: Theme.accent
                }
                Text {
                    anchors.bottom: mainTime.bottom
                    anchors.bottomMargin: 3
                    visible: Config.clock12h && !ClockFace.binary
                    textFormat: Text.PlainText
                    text: Config.meridiem(Time.now)
                    font.family: Theme.fontMono
                    font.pixelSize: 9
                    font.weight: Font.Medium
                    color: Theme.muted
                }
            }
            // Short date at rest; written out in full while the panel is open.
            Item {
                id: dateBox

                anchors.verticalCenter: parent.verticalCenter
                width: tile.open ? longDate.implicitWidth : shortDate.implicitWidth
                height: shortDate.implicitHeight
                clip: true

                Behavior on width {
                    NumberAnimation { duration: Anim.panel; easing.type: Anim.easing }
                }

                Text {
                    id: shortDate
                    textFormat: Text.PlainText
                    text: { Time.today; return Qt.formatDate(new Date(), "ddd d MMM"); }
                    font.family: Theme.fontUi
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Theme.muted
                    opacity: tile.open ? 0 : 1

                    Behavior on opacity {
                        NumberAnimation { duration: Anim.base }
                    }
                }
                Text {
                    id: longDate
                    textFormat: Text.PlainText
                    text: { Time.today; return Qt.formatDate(new Date(), "dddd d MMMM yyyy"); }
                    font.family: Theme.fontUi
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Theme.muted
                    opacity: tile.open ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: Anim.base }
                    }
                }
            }
            Rectangle {
                id: badge
                anchors.verticalCenter: parent.verticalCenter
                visible: tile.badgeShown
                width: Math.max(16, badgeText.implicitWidth + 8)
                height: 16
                color: Theme.accent

                Text {
                    id: badgeText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: Notifs.unread
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    color: Theme.accentText
                }
            }
        }
    }

    bodyData: [
        // Toast: one block, fades in after the tile starts dropping.
        Item {
            id: toastBlock
            x: (tile.openW - tile.toastW) / 2
            width: tile.toastW
            opacity: tile.mode === "toast" ? 1 : 0

            Behavior on opacity {
                SequentialAnimation {
                    PauseAnimation { duration: tile.mode === "toast" ? Anim.toastContent : 0 }
                    NumberAnimation {
                        duration: tile.mode === "toast" ? Anim.base : Anim.exitFade
                        easing.type: tile.mode === "toast" ? Anim.easing : Easing.Linear
                    }
                }
            }

            Column {
                x: 16
                y: 12
                width: parent.width - 32
                spacing: 3

                Item {
                    width: parent.width
                    height: 14

                    Text {
                        textFormat: Text.PlainText
                        text: Notifs.lastToast?.app ?? ""
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.muted
                    }
                    Text {
                        anchors.right: parent.right
                        textFormat: Text.PlainText
                        text: Notifs.lastToast?.time ?? ""
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.muted
                    }
                }
                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: Notifs.lastToast?.title ?? ""
                    font.family: Theme.fontUi
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: Theme.text
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: Notifs.lastToast?.body ?? ""
                    font.family: Theme.fontUi
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Theme.muted
                    elide: Text.ElideRight
                }
            }
        },

        // Left half: analog clock, calendar under it.
        Item {
            id: leftHalf
            width: 300
            height: parent.height

            PanelItem {
                order: 0
                shown: tile.open
                x: (leftHalf.width - width) / 2
                y: 12
                width: 140
                height: 140

                // Analog by default; today's date in the calendar swaps in the binary clock.
                AnalogClock {
                    size: 140
                    live: tile.open && !ClockFace.binary
                    opacity: ClockFace.binary ? 0 : 1

                    Behavior on opacity {
                        NumberAnimation { duration: Anim.base }
                    }
                }
                BinaryClock {
                    size: 140
                    live: tile.open && ClockFace.binary
                    opacity: ClockFace.binary ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: Anim.base }
                    }
                }
            }

            PanelItem {
                order: 2
                shown: tile.open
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
        },

        // The cut: a vertical divider between the two halves.
        PanelItem {
            order: 1
            shown: tile.open
            x: 300
            width: 1
            height: parent.height

            Rectangle {
                anchors.fill: parent
                color: Theme.border
            }
        },

        // Right half: notification centre, controls at the bottom.
        NotificationList {
            clock: tile
        }
    ]
}
