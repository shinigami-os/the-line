import QtQuick
import Quickshell
import TheLine.Ui
import QtQuick.Shapes
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import qs.services

// Top-right tile: a performance summary and the system status, both as labelled readings.
// The summary grows into the performance dashboard (PerformancePanel), the status into quick settings (QuickSettings).
Tile {
    id: tile

    required property string screenName

    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: battery?.isLaptopBattery ?? false
    readonly property int batteryPct: Math.round((battery?.percentage ?? 0) * 100)
    readonly property bool charging: battery?.state === UPowerDeviceState.Charging
    readonly property int volumePct: Math.round((Audio.muted ? 0 : Audio.volume) * 100)
    readonly property bool volumeHot: LineState.gaugeKind === "vol"
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property int btConnected: btAdapter ? btAdapter.devices.values.filter(d => d.connected).length : 0

    function timeLeft() {
        const secs = charging ? (battery?.timeToFull ?? 0) : (battery?.timeToEmpty ?? 0);
        if (secs <= 0)
            return "";
        const h = Math.floor(secs / 3600), m = Math.round((secs % 3600) / 60);
        return (h > 0 ? h + " h " : "") + m + " min";
    }

    // The view quick settings is showing: "" the toggles, "wifi" or "bt" the connections (right-click on the toggle),
    // "sound" the outputs and inputs (the "plays on" line, or a right-click on Volume).
    property string sub: ""
    property int powerHover: -1   // the cell of the power row under the pointer

    // Which panel is open on this screen: "tr" quick settings, "tp" performance.
    readonly property string kind: UiState.isOpen(screenName, "tr") ? "tr" : (UiState.isOpen(screenName, "tp") ? "tp" : "")

    onKindChanged: {
        if (kind !== "tr")
            sub = "";
        else {
            Updates.refresh();
            Brightness.refresh();
        }
    }

    anchorSide: "right"
    // Rest width from the compact readings, so it doesn't follow the expansion while closing.
    restW: 12 + 36 + 10 + cpuR.compactWidth + 10 + swapR.compactWidth + 10 + ramR.compactWidth + (tempR.available ? 10 + tempR.compactWidth : 0)
        + 12 + 1 + 12 + netR.compactWidth + 10 + volR.compactWidth + (hasBattery ? 10 + batR.compactWidth : 0) + 12
    openW: kind === "tp" ? 460 : 400
    // (the power modes' row, when there are modes, is 48 px more, and the updates' line 32)
    readonly property real quickH: 402 + (Power.modes.length > 0 ? 48 : 0) + (Updates.label !== "" ? 32 : 0)
    openH: Theme.tileHeight + (kind === "tp" ? 12 + performance.implicitHeight + 12 : quickH)
    mode: kind !== "" ? "open" : "rest"

    // Updates are waiting: a mark in the corner, over quick settings where they are.
    Rectangle {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 5
        visible: tile.kind === "" && Updates.label !== ""
        width: 4
        height: 4
        color: Theme.accent
    }

    // Top row: two groups of readings. The summary opens the performance dashboard, the status group opens
    // quick settings. While a panel is open, its group writes its readings out in full.
    Item {
        anchors.fill: parent

        MouseArea {
            id: perfArea
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: row.x + sep.x + sep.width / 2
            onClicked: UiState.toggle(tile.screenName, "tp")

            Rectangle {
                anchors.fill: parent
                z: -1
                color: perfArea.pressed ? Theme.surface2 : "transparent"

                Behavior on color {
                    ColorAnimation { duration: Anim.press }
                }
            }
        }
        MouseArea {
            id: statusArea
            anchors.left: perfArea.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            onClicked: UiState.toggle(tile.screenName, "tr")

            Rectangle {
                anchors.fill: parent
                z: -1
                color: statusArea.pressed ? Theme.surface2 : "transparent"

                Behavior on color {
                    ColorAnimation { duration: Anim.press }
                }
            }

            // Scrolling over the status group changes the volume.
            WheelHandler {
                onWheel: event => Audio.step((event.angleDelta.y > 0 ? 1 : -1) * Config.levelStep / 100)
            }
        }

        Row {
            id: row
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            // Performance: CPU graph, then CPU, swap and RAM.
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Shape {
                    id: cpuGraph

                    readonly property int samples: tile.kind === "tp" ? 48 : 24
                    readonly property var points: SystemStats.cpuHistory.slice(-samples).map((v, i) =>
                        Qt.point(i * width / (samples - 1), height - 1 - v * (height - 2)))

                    anchors.verticalCenter: parent.verticalCenter
                    width: tile.kind === "tp" ? 80 : 36
                    height: 14
                    preferredRendererType: Shape.CurveRenderer

                    Behavior on width {
                        NumberAnimation { duration: Anim.panel; easing.type: Anim.easing }
                    }

                    ShapePath {
                        strokeWidth: 1
                        strokeColor: Theme.accent
                        fillColor: "transparent"

                        PathPolyline {
                            path: cpuGraph.points
                        }
                    }
                }

                Reading {
                    id: cpuR
                    anchors.verticalCenter: parent.verticalCenter
                    label: "CPU"
                    value: Math.round(SystemStats.cpu * 100) + "%"
                    reserve: "100%"
                }
                Reading {
                    id: swapR
                    anchors.verticalCenter: parent.verticalCenter
                    label: "SWAP"
                    value: Math.round(SystemStats.swap * 100) + "%"
                    reserve: "100%"
                    wide: SystemStats.formatKiB(SystemStats.swapUsedKiB)
                    expanded: tile.kind === "tp"
                }
                Reading {
                    id: ramR
                    anchors.verticalCenter: parent.verticalCenter
                    label: "RAM"
                    value: Math.round(SystemStats.ram * 100) + "%"
                    reserve: "100%"
                    wide: SystemStats.formatKiB(SystemStats.ramUsedKiB) + " / " + SystemStats.formatKiB(SystemStats.ramTotalKiB)
                    expanded: tile.kind === "tp"
                }
                // The CPU's temperature (and the GPU's, where it can be read for free). The open dashboard lists them all,
                // so the tile leaves it to it.
                Reading {
                    id: tempR
                    readonly property bool available: !isNaN(SystemStats.cpuTemp)
                    readonly property bool hasGpu: !isNaN(SystemStats.gpuTemp)
                    anchors.verticalCenter: parent.verticalCenter
                    visible: available && tile.kind !== "tp"
                    label: "TEMP"
                    value: Math.round(SystemStats.cpuTemp) + "°" + (hasGpu ? "/" + Math.round(SystemStats.gpuTemp) + "°" : "")
                    reserve: hasGpu ? "100°/100°" : "100°"
                    valueColor: Math.max(SystemStats.cpuTemp, hasGpu ? SystemStats.gpuTemp : 0) >= 85 ? Theme.error : Theme.text
                }
            }

            Rectangle {
                id: sep
                anchors.verticalCenter: parent.verticalCenter
                width: 1
                height: 22
                color: Theme.border
            }

            // Status: network (signal drawn as ruler ticks), volume, battery.
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Reading {
                    id: netR
                    anchors.verticalCenter: parent.verticalCenter
                    label: "NET"
                    value: Network.wired ? "wired" : Network.wifiEnabled ? (Network.connected ? "" : "--") : "off"
                    wide: Network.netLabel
                    expanded: tile.kind === "tr"
                    valueColor: Network.online ? Theme.text : Theme.muted

                    Row {
                        visible: !Network.wired
                        width: visible ? implicitWidth : 0
                        spacing: 2

                        Repeater {
                            model: 4

                            // Bars the signal doesn't reach stay drawn, in the empty tone.
                            Rectangle {
                                required property int index

                                y: 10 - height
                                width: 2
                                height: 3 + index * 2
                                color: Network.connected && Network.signal > index * 25 ? Theme.text : Theme.borderStrong
                            }
                        }
                    }
                }
                Reading {
                    id: volR
                    anchors.verticalCenter: parent.verticalCenter
                    label: "VOL"
                    value: Audio.muted ? "mute" : tile.volumePct + "%"
                    reserve: "100%"
                    valueColor: tile.volumeHot ? Theme.accent : (Audio.muted ? Theme.muted : Theme.text)
                }
                Reading {
                    id: batR
                    visible: tile.hasBattery
                    anchors.verticalCenter: parent.verticalCenter
                    label: "BAT"
                    value: tile.batteryPct + "%"
                    reserve: "100%"
                    wide: tile.batteryPct + "%" + (tile.charging ? " · charging" : (tile.timeLeft() !== "" ? " · " + tile.timeLeft() : ""))
                    expanded: tile.kind === "tr"
                    valueColor: tile.charging ? Theme.accent : (tile.batteryPct <= 15 ? Theme.error : Theme.text)
                }
            }
        }
    }

    bodyData: [
        OnFirstUse {
            id: performance

            x: 13
            y: 12
            width: 434
            enabled: tile.kind === "tp"
            wanted: tile.kind === "tp"
            sourceComponent: PerformancePanel {
                shown: performance.open
            }
        },

        OnFirstUse {
            id: quick

            x: 13
            y: 12
            width: 374
            enabled: tile.kind === "tr" && tile.sub === ""
            wanted: tile.kind === "tr"
            sourceComponent: QuickSettings {
                status: tile
                shown: quick.open
            }
        },

        // Right-click on Wi-Fi or Bluetooth: that toggle grows over the whole panel and holds its connections. The sound
        // view grows the same way from the volume row.
        Rectangle {
            id: grow

            readonly property bool expanded: tile.sub !== ""
            property string view: "wifi"   // the last one opened, kept while it shrinks back
            readonly property bool wifiView: view === "wifi"
            readonly property bool viewOn: wifiView ? Network.wifiEnabled : view === "sound" ? !Audio.muted : (tile.btAdapter?.enabled ?? false)
            // where it starts from: the toggle, or the volume row and the line under it
            readonly property rect rest: wifiView ? Qt.rect(13, 12, 183, 48) : view === "sound" ? Qt.rect(13, 146, 374, 68) : Qt.rect(204, 12, 183, 48)

            // 0 at rest (the toggle's own rectangle), 1 over the whole panel: position and size follow it, so the
            // start is always the toggle that was clicked.
            property real grown: expanded ? 1 : 0

            x: rest.x + (13 - rest.x) * grown
            y: rest.y + (12 - rest.y) * grown
            width: rest.width + (374 - rest.width) * grown
            height: rest.height + (tile.quickH - 24 - rest.height) * grown
            visible: grown > 0
            color: Theme.surface
            clip: true

            Behavior on grown {
                NumberAnimation { duration: Anim.panel; easing.type: Anim.easing }
            }

            Connections {
                target: tile

                function onSubChanged() {
                    if (tile.sub !== "")
                        grow.view = tile.sub;
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: 1
                border.color: grow.viewOn ? Theme.accent : Theme.borderStrong
            }

            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: tile.sub = ""
            }

            OnFirstUse {
                id: wifiPart
                x: 12
                y: 8
                width: 350
                height: tile.quickH - 40
                enabled: open
                wanted: tile.kind === "tr" && tile.sub === "wifi"
                sourceComponent: PanelItem {
                    order: 1
                    shown: wifiPart.open

                    WifiPanel {
                        anchors.fill: parent
                        shown: parent.shown
                        onBack: tile.sub = ""
                    }
                }
            }

            OnFirstUse {
                id: btPart
                x: 12
                y: 8
                width: 350
                height: tile.quickH - 40
                enabled: open
                wanted: tile.kind === "tr" && tile.sub === "bt"
                sourceComponent: PanelItem {
                    order: 1
                    shown: btPart.open

                    BluetoothPanel {
                        anchors.fill: parent
                        shown: parent.shown
                        onBack: tile.sub = ""
                    }
                }
            }

            OnFirstUse {
                id: soundPart
                x: 12
                y: 8
                width: 350
                height: tile.quickH - 40
                enabled: open
                wanted: tile.kind === "tr" && tile.sub === "sound"
                sourceComponent: PanelItem {
                    order: 1
                    shown: soundPart.open

                    SoundPanel {
                        anchors.fill: parent
                        shown: parent.shown
                        onBack: tile.sub = ""
                    }
                }
            }
        }
    ]
}
