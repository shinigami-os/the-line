pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import TheLine.Ui
import qs.services

// The status panel's Bluetooth view (right-click on Bluetooth): the adapter, its devices (connected first, then paired,
// then the ones met while looking), connect or disconnect with a click, forget a paired one. It looks for new devices
// while it is shown.
Item {
    id: bt

    required property bool shown

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool powered: adapter?.enabled ?? false
    readonly property var devices: !adapter ? [] : adapter.devices.values.slice()
        .filter(d => d.paired || d.connected || d.name !== "")
        .sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || a.name.localeCompare(b.name))

    // A device paired from here connects once the pairing is done.
    property var pairing: null
    property bool pairableBefore: false

    signal back

    height: 330

    onShownChanged: {
        if (adapter && (!shown || powered))
            adapter.discovering = shown;
    }
    onPoweredChanged: if (shown && adapter && powered) adapter.discovering = true

    function toggle(device) {
        if (device.connected) {
            device.disconnect();
        } else if (device.paired) {
            device.connect();
        } else {
            device.trusted = true;
            pairing = device;
            // BlueZ keeps the keys (a bond) only while the adapter is pairable, and without an agent it is not: a pairing
            // without a bond is gone at the first disconnect. Pairable for this pairing only (always would let anything
            // nearby pair without asking).
            pairableBefore = adapter.pairable;
            adapter.pairable = true;
            device.pair();
        }
    }

    // Connect once BlueZ has finished pairing: a connect asked while the pairing call still runs is refused, and the idle
    // link is dropped a few seconds later. The pairing leaves the link up with no profile on it, and Quickshell's connect()
    // refuses a device whose link is up ("already connected"): BlueZ is asked directly then.
    function pairingDone() {
        const d = pairing;
        if (!d || d.pairing)
            return;
        pairing = null;
        if (adapter)
            adapter.pairable = pairableBefore;
        if (d.paired && d.connected)
            Quickshell.execDetached(["bluetoothctl", "connect", d.address]);
        else if (d.paired)
            d.connect();
    }

    function stateOf(d) {
        if (d.pairing)
            return "pairing…";
        if (d.state === 2 || d.state === 3)   // BluetoothDeviceState.Connecting / Disconnecting
            return d.connected ? "disconnecting…" : "connecting…";
        const parts = [d.connected ? "connected" : (d.paired ? "paired" : "nearby")];
        if (d.batteryAvailable)
            parts.push(Math.round(d.battery * 100) + " %");
        return parts.join("  ·  ");
    }

    Connections {
        target: bt.pairing
        ignoreUnknownSignals: true

        function onPairingChanged() {
            bt.pairingDone();
        }
        function onPairedChanged() {
            bt.pairingDone();
        }
    }

    SubHeader {
        id: head
        width: parent.width
        title: "Bluetooth"
        available: bt.adapter !== null
        on: bt.powered
        onBack: bt.back()
        onSwitched: bt.adapter.enabled = !bt.adapter.enabled
    }

    Rectangle {
        y: head.height + 4
        width: parent.width
        height: 1
        color: Theme.border
    }

    Text {
        visible: bt.devices.length === 0
        x: 4
        y: head.height + 16
        textFormat: Text.PlainText
        text: !bt.adapter ? "No Bluetooth adapter" : !bt.powered ? "Bluetooth is off" : "Looking for devices…"
        font.family: Theme.fontMono
        font.pixelSize: 11
        color: Theme.muted
    }

    ListView {
        id: view
        y: head.height + 6
        width: parent.width
        height: panelFooter.y - y - 4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: bt.devices

        delegate: DeviceRow {
            id: entry

            required property var modelData

            width: view.width
            name: modelData.name || modelData.address
            detail: modelData.address
            status: bt.stateOf(modelData)
            statusColor: modelData.connected ? Theme.accent : Theme.muted
            lit: modelData.connected
            action: modelData.paired && !modelData.pairing ? "forget" : ""
            onClicked: bt.toggle(modelData)
            onActionClicked: modelData.forget()
        }
    }

    Text {
        id: panelFooter
        x: 4
        y: parent.height - height
        width: parent.width - 8
        elide: Text.ElideRight
        text: "click to connect · ‹ or right-click goes back"
        font.family: Theme.fontMono
        font.pixelSize: 11
        color: Theme.muted
    }
}
