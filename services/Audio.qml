pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Default sink volume. Any change after startup is shown on the line. The devices, for the status panel's sound view.
Singleton {
    id: root

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false

    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property var outputs: Pipewire.nodes.values.filter(n => n.audio && n.isSink && !n.isStream)
    readonly property var inputs: Pipewire.nodes.values.filter(n => n.audio && !n.isSink && !n.isStream)

    property bool armed: false

    function setMuted(value) {
        if (sink?.audio)
            sink.audio.muted = value;
    }

    function setDefault(node) {
        if (node.isSink)
            Pipewire.preferredDefaultAudioSink = node;
        else
            Pipewire.preferredDefaultAudioSource = node;
    }

    // A device's name as people know it, and what it is plugged into (from PipeWire's node name).
    function label(node) {
        return node.description || node.nickname || node.name;
    }
    function kind(node) {
        const n = node.name ?? "";
        return n.startsWith("bluez") ? "Bluetooth" : n.includes(".usb-") ? "USB" : /hdmi|\.dp-|displayport/i.test(n) ? "HDMI / DP" : "built in";
    }

    function setVolume(value) {
        if (sink?.audio) {
            sink.audio.muted = false;
            sink.audio.volume = Math.max(0, Math.min(1, value));
        }
    }

    function step(delta) {
        setVolume(volume + delta);
    }

    PwObjectTracker {
        objects: [root.sink]
    }

    onVolumeChanged: if (armed) LineState.showGauge("vol", muted ? 0 : volume)
    onMutedChanged: if (armed) LineState.showGauge("vol", muted ? 0 : volume)

    // Ignore the values PipeWire reports while it connects.
    Timer {
        running: true
        interval: 1500
        onTriggered: root.armed = true
    }
}
