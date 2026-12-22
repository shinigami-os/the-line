import QtQuick
import Quickshell
import TheLine.Ui
import QtQuick.Shapes
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import qs.services

// The status tile's quick settings (the top-right tile grown into a panel, StatusTile): the readings, Wi-Fi, Bluetooth,
// night light and keep awake, volume and brightness, reduce motion, the session row and the battery line.
Column {
    id: panel

    required property Item status   // the status tile this panel is grown from
    required property bool shown

    spacing: 8

    PanelItem {
        order: 0
        shown: panel.shown
        width: panel.width
        height: 104

        Grid {
            columns: 2
            spacing: 8

            Toggle {
                width: (panel.width - 8) / 2
                label: "Wi-Fi"
                sub: Network.label + (Network.vpnOn ? " · VPN" : "")
                on: Network.wifiEnabled
                onClicked: Network.setWifi(!Network.wifiEnabled)

                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: status.sub = "wifi"
                }
            }
            Toggle {
                width: (panel.width - 8) / 2
                label: "Bluetooth"
                sub: !status.btAdapter ? "no adapter" : (status.btAdapter.enabled ? (status.btConnected > 0 ? "on · " + status.btConnected + (status.btConnected === 1 ? " device" : " devices") : "on · no device") : "off")
                on: status.btAdapter?.enabled ?? false
                onClicked: if (status.btAdapter) status.btAdapter.enabled = !status.btAdapter.enabled

                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: status.sub = "bt"
                }
            }
            Toggle {
                width: (panel.width - 8) / 2
                label: "Night light"
                sub: NightLight.label
                on: NightLight.on
                onClicked: NightLight.toggle()
            }
            Toggle {
                width: (panel.width - 8) / 2
                label: "Keep awake"
                sub: Power.keepAwake ? "on · never sleeps" : "off"
                on: Power.keepAwake
                onClicked: Power.keepAwake = !Power.keepAwake
            }
        }
    }

    PanelItem {
        order: 1
        shown: panel.shown
        width: panel.width
        height: 14

        Text {
            x: 4
            text: "right-click Wi-Fi or Bluetooth to manage connections"
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.muted
        }
    }

    PanelItem {
        order: 2
        shown: panel.shown
        width: panel.width
        height: 36

        Text {
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            text: "Volume"
            font.family: Theme.fontUi
            font.pixelSize: 13
            font.weight: Font.Medium
            color: Theme.text
        }
        LineSlider {
            x: 94
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 94 - 44
            value: Audio.muted ? 0 : Audio.volume
            onMoved: v => Audio.setVolume(v)
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: status.volumePct
            font.family: Theme.fontMono
            font.pixelSize: 12
            color: Theme.text
        }

        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: status.sub = "sound"
        }
    }

    // Where the sound goes; a click opens the outputs and inputs (SoundPanel).
    PanelItem {
        order: 3
        shown: panel.shown
        width: panel.width
        height: 24

        Rectangle {
            anchors.fill: parent
            color: outHover.hovered ? Theme.surface2 : "transparent"

            Behavior on color {
                ColorAnimation { duration: Anim.hover }
            }
        }
        Text {
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            text: "plays on"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
        Text {
            x: 94
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 94 - 24
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: Audio.sink ? Audio.label(Audio.sink) : "no output"
            font.family: Theme.fontUi
            font.pixelSize: 12
            color: Theme.text
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: "›"
            font.family: Theme.fontMono
            font.pixelSize: 14
            color: outHover.hovered ? Theme.accent : Theme.muted
        }
        HoverHandler {
            id: outHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: status.sub = "sound"
        }
    }

    PanelItem {
        order: 4
        shown: panel.shown
        width: panel.width
        height: 36

        Text {
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            text: "Brightness"
            font.family: Theme.fontUi
            font.pixelSize: 13
            font.weight: Font.Medium
            color: Theme.text
        }
        LineSlider {
            x: 94
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 94 - 44
            value: Brightness.level(status.screenName)
            onMoved: v => Brightness.set(status.screenName, v)
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Math.round(Brightness.level(status.screenName) * 100)
            font.family: Theme.fontMono
            font.pixelSize: 12
            color: Theme.text
        }
    }

    // The power modes (Power.modes, power-profiles-daemon): the one in use lit, a click switches. No daemon, no row.
    PanelItem {
        order: 5
        shown: panel.shown
        visible: Power.modes.length > 0
        width: panel.width
        height: 40

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: Theme.border

            Row {
                anchors.fill: parent

                Repeater {
                    model: Power.modes

                    Rectangle {
                        id: modeCell

                        required property string modelData
                        required property int index
                        readonly property bool active: Power.mode === modelData

                        width: parent.width / Power.modes.length
                        height: parent.height
                        color: active ? Theme.accentTint : modeHover.hovered ? Theme.surface2 : "transparent"

                        Behavior on color {
                            ColorAnimation { duration: Anim.hover }
                        }

                        Rectangle {
                            visible: modeCell.index > 0
                            width: 1
                            height: parent.height
                            color: Theme.border
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 2
                            color: Theme.accent
                            visible: modeCell.active
                        }
                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: Power.modeNames[modeCell.modelData]
                            font.family: Theme.fontUi
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: modeCell.active ? Theme.accentSoft : Theme.text
                        }
                        HoverHandler {
                            id: modeHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            onTapped: Power.setMode(modeCell.modelData)
                        }
                    }
                }
            }
        }
    }

    PanelItem {
        order: 6
        shown: panel.shown
        width: panel.width
        height: 44

        Toggle {
            width: parent.width
            compact: true
            label: "Reduce motion"
            sub: Config.reduceMotion ? "on" : "off"
            on: Config.reduceMotion
            onClicked: Config.setReduceMotion(!Config.reduceMotion)
        }
    }

    // Lock is a tap; logging out, restarting and powering off are held, like in the power menu (Super+Alt+Delete).
    PanelItem {
        order: 7
        shown: panel.shown
        width: panel.width
        height: 40

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: Theme.border

            Row {
                anchors.fill: parent

                Repeater {
                    model: [
                        { label: "Lock", danger: false },
                        { label: "Log out", danger: false },
                        { label: "Restart", danger: false },
                        { label: "Power off", danger: true }
                    ]

                    Rectangle {
                        id: cell

                        required property var modelData
                        required property int index

                        width: parent.width / 4
                        height: parent.height
                        color: cellHover.hovered ? Theme.surface2 : "transparent"

                        readonly property bool held: cell.index > 0
                        property real fill: 0   // 0..1, while a held action is being held

                        Behavior on color {
                            ColorAnimation { duration: Anim.hover }
                        }

                        Rectangle {
                            visible: cell.index > 0
                            width: 1
                            height: parent.height
                            color: Theme.border
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width * cell.fill
                            height: 2
                            color: cell.modelData.danger ? Theme.error : Theme.accent
                        }
                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: cell.modelData.label
                            font.family: Theme.fontUi
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: cell.modelData.danger ? Theme.error : Theme.text
                        }
                        HoverHandler {
                            id: cellHover
                            onHoveredChanged: {
                                if (hovered)
                                    status.powerHover = cell.index;
                                else if (status.powerHover === cell.index)
                                    status.powerHover = -1;
                            }
                        }
                        NumberAnimation {
                            id: fillUp
                            target: cell
                            property: "fill"
                            to: 1
                            easing.type: Easing.Linear
                            onFinished: {
                                cell.fill = 0;
                                [Power.lock, Power.logout, Power.restart, Power.poweroff][cell.index]();
                            }
                        }
                        NumberAnimation {
                            id: drain
                            target: cell
                            property: "fill"
                            to: 0
                            duration: Anim.base
                            easing.type: Anim.easing
                        }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: if (!cell.held) Power.lock()
                            onPressedChanged: {
                                if (!cell.held)
                                    return;
                                if (pressed) {
                                    drain.stop();
                                    fillUp.duration = Math.max(1, Math.round(Geometry.confirmHoldMs * (1 - cell.fill)));
                                    fillUp.restart();
                                } else if (fillUp.running) {
                                    fillUp.stop();
                                    drain.restart();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Something to install, a restart that finishes it, or a changelog you haven't read: a click opens Settings there.
    PanelItem {
        order: 8
        shown: panel.shown
        visible: Updates.label !== ""
        width: panel.width
        height: 24

        Rectangle {
            anchors.fill: parent
            color: updatesHover.hovered ? Theme.surface2 : "transparent"

            Behavior on color {
                ColorAnimation { duration: Anim.hover }
            }
        }
        Text {
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            text: "updates"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
        Text {
            x: 94
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Updates.label
            font.family: Theme.fontUi
            font.pixelSize: 12
            color: Theme.text
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: "›"
            font.family: Theme.fontMono
            font.pixelSize: 14
            color: updatesHover.hovered ? Theme.accent : Theme.muted
        }
        HoverHandler {
            id: updatesHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: {
                Quickshell.execDetached([Config.session("the-line-settings"), "updates"]);
                UiState.toggle(panel.status.screenName, "tr");
            }
        }
    }

    PanelItem {
        order: 9
        shown: panel.shown
        width: panel.width
        height: 20

        Text {
            x: 4
            visible: status.hasBattery
            textFormat: Text.PlainText
            text: "battery " + status.batteryPct + "%" + (status.timeLeft() !== "" ? " · " + status.timeLeft() + (status.charging ? " to full" : " left") : (status.charging ? " · charging" : ""))
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            textFormat: Text.PlainText
            text: status.powerHover > 0 ? "hold to confirm" : "Super A"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
    }
}
