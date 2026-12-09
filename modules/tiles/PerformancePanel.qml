import QtQuick
import TheLine.Ui
import QtQuick.Shapes
import qs.services

// The performance dashboard: CPU graph and per-core load, memory, temperatures, busiest processes.
Column {
    id: panel

    required property bool shown

    spacing: 8

    component Label: Text {
        font.family: Theme.fontUi
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 0.9
        color: Theme.muted
    }

    // Header.
    PanelItem {
        order: 0
        shown: panel.shown
        width: panel.width
        height: 24

        Label {
            x: 4
            y: 4
            text: "PERFORMANCE"
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            y: 4
            textFormat: Text.PlainText
            text: "load " + SystemStats.load
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
    }

    // CPU: graph over the last minute, then one bar per core.
    PanelItem {
        id: cpuItem

        order: 1
        shown: panel.shown
        width: panel.width
        height: 16 + 4 + 56 + 6 + 24

        Label {
            x: 4
            text: "CPU"
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            textFormat: Text.PlainText
            text: Math.round(SystemStats.cpu * 100) + "%"
            font.family: Theme.fontMono
            font.pixelSize: 12
            color: Theme.text
        }

        Rectangle {
            y: 20
            width: parent.width
            height: 56
            color: "transparent"
            border.width: 1
            border.color: Theme.border

            Shape {
                id: graph

                // not recomputed every second while the panel is closed (and kept through its fade-out)
                readonly property var points: cpuItem.opacity === 0 ? [] : SystemStats.cpuHistory.map((v, i) =>
                    Qt.point(1 + i * (width - 2) / (SystemStats.historyLength - 1), height - 2 - v * (height - 4)))

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeWidth: 1
                    strokeColor: Theme.accent
                    fillColor: "transparent"

                    PathPolyline {
                        path: graph.points
                    }
                }
            }
        }

        Row {
            y: 82
            width: parent.width
            spacing: 3

            Repeater {
                model: SystemStats.cores.length

                Item {
                    id: core

                    required property int index
                    readonly property real load: SystemStats.cores[index] ?? 0

                    width: (panel.width - (SystemStats.cores.length - 1) * 3) / Math.max(1, SystemStats.cores.length)
                    height: 24

                    Rectangle {
                        width: parent.width
                        height: 1
                        y: 23
                        color: Theme.borderStrong
                    }
                    Rectangle {
                        width: parent.width
                        height: Math.max(1, core.load * 23)
                        y: 24 - height
                        color: core.load > 0.8 ? Theme.accent : Theme.muted
                    }
                }
            }
        }
    }

    // Memory: RAM and swap, each a line gauge like the one on the screen's line.
    Repeater {
        model: ["RAM", "Swap"]

        PanelItem {
            id: mem

            required property string modelData
            required property int index

            readonly property real used: index === 0 ? SystemStats.ramUsedKiB : SystemStats.swapUsedKiB
            readonly property real total: index === 0 ? SystemStats.ramTotalKiB : SystemStats.swapTotalKiB

            order: 2 + index
            shown: panel.shown
            width: panel.width
            height: 20

            Text {
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: mem.modelData
                font.family: Theme.fontUi
                font.pixelSize: 12
                font.weight: Font.Medium
                color: Theme.text
            }
            Rectangle {
                x: 54
                y: 9
                width: parent.width - 54 - 130
                height: 1
                color: Theme.borderStrong

                Rectangle {
                    y: -1
                    width: mem.total > 0 ? parent.width * mem.used / mem.total : 0
                    height: 3
                    color: Theme.accent
                }
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: mem.total > 0 ? SystemStats.formatKiB(mem.used) + " / " + SystemStats.formatKiB(mem.total) : "none"
                font.family: Theme.fontMono
                font.pixelSize: 11
                color: Theme.muted
            }
        }
    }

    // Temperatures: every sensor, grouped (CPU, GPU, disks, board, Wi-Fi), warm ones in the accent, hot ones in coral.
    PanelItem {
        id: temps
        readonly property var groups: {
            const out = [];
            for (const t of SystemStats.temps) {
                if (!out.length || out[out.length - 1].name !== t.group)
                    out.push({ name: t.group, items: [] });
                out[out.length - 1].items.push(t);
            }
            return out;
        }
        visible: groups.length > 0
        order: 4
        shown: panel.shown
        width: panel.width
        height: tempCol.y + tempCol.implicitHeight

        Label {
            x: 4
            text: "TEMPERATURES"
        }
        Column {
            id: tempCol
            y: 18
            width: parent.width
            spacing: 4

            Repeater {
                model: temps.groups

                Row {
                    id: group
                    required property var modelData
                    width: tempCol.width
                    spacing: 0

                    Text {
                        width: 54
                        leftPadding: 4
                        textFormat: Text.PlainText
                        text: group.modelData.name
                        font.family: Theme.fontUi
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Theme.text
                    }
                    Flow {
                        width: group.width - 54
                        spacing: 0

                        Repeater {
                            model: group.modelData.items

                            Item {
                                id: cell
                                required property var modelData
                                readonly property bool hot: modelData.c >= (isNaN(modelData.crit) ? 90 : modelData.crit - 10)
                                width: Math.floor((tempCol.width - 54) / 4)
                                height: 18

                                Text {
                                    width: parent.width - 34
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.PlainText
                                    text: cell.modelData.label
                                    elide: Text.ElideRight
                                    font.family: Theme.fontUi
                                    font.pixelSize: 11
                                    color: Theme.muted
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.PlainText
                                    text: cell.modelData.c + "°"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    color: cell.hot ? Theme.error : cell.modelData.c >= 70 ? Theme.accent : Theme.text
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Busiest processes.
    PanelItem {
        order: 5
        shown: panel.shown
        width: panel.width
        height: 16 + 5 * 22

        Label {
            x: 4
            text: "BUSIEST"
        }
        Column {
            y: 18
            width: parent.width

            Repeater {
                model: SystemStats.processes

                Item {
                    id: proc

                    required property var modelData

                    width: panel.width
                    height: 22

                    Text {
                        x: 4
                        width: parent.width - 150
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: proc.modelData.name
                        elide: Text.ElideRight
                        font.family: Theme.fontUi
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Theme.text
                    }
                    Text {
                        x: parent.width - 140
                        width: 50
                        horizontalAlignment: Text.AlignRight
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: proc.modelData.cpu.toFixed(1) + "%"
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: proc.modelData.cpu > 50 ? Theme.accent : Theme.text
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        width: 80
                        horizontalAlignment: Text.AlignRight
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: SystemStats.formatKiB(proc.modelData.mem)
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.muted
                    }
                }
            }
        }
    }

    // The add-ons' figures (their manifest's `dashboard`), under the machine's.
    Repeater {
        model: Addons.list.filter(m => typeof m.dashboard === "string" && m.dashboard !== "" && !Addons.unloaded.includes(m.id))

        PanelItem {
            id: addon

            required property var modelData
            required property int index

            order: 6 + index
            shown: panel.shown
            width: panel.width
            height: figures.item ? figures.item.implicitHeight : 0
            visible: figures.item !== null

            Loader {
                id: figures
                width: parent.width
                sourceComponent: Addons.component(addon.modelData.id, "dashboard")
                onLoaded: {
                    item.shell = Addons.api;
                    item.shown = Qt.binding(() => panel.shown);
                }
            }
        }
    }

    // Footer.
    PanelItem {
        order: 9
        shown: panel.shown
        width: panel.width
        height: 20

        Text {
            x: 4
            textFormat: Text.PlainText
            text: "up " + SystemStats.formatUptime(SystemStats.uptime)
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            textFormat: Text.PlainText
            text: SystemStats.cores.length + " cores"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
    }
}
