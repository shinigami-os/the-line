pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import TheLine.Core

// The screens' brightness. The laptop's panel is read from sysfs by TheLine.Core's BacklightReader (a thread of its own, no
// process per second, and not at all while the screen is locked), so changes made elsewhere (media keys) also show on the
// line; setting goes through brightnessctl. An external monitor that speaks DDC/CI has its own level, through ddcutil: the
// slider is the one of the screen it is on, the keys act on the focused screen. One that doesn't leaves both to the panel.
Singleton {
    id: root

    property real value: 0   // 0..1, the laptop's panel
    property var monitors: ({})   // external monitors by screen name: { bus, max, value }
    property bool armed: false

    function level(screen) {
        return monitors[screen]?.value ?? value;
    }

    // Until a level is read, a key would count from 0, and one meant for an external monitor would go to the panel.
    function known(screen) {
        return !!monitors[screen] || (reader.available && (panelName.test(screen) || probed === externals));
    }

    function set(screen, level) {
        const v = Math.max(0.01, Math.min(1, level));
        if (monitors[screen]) {
            setMonitor(screen, v);
            return;
        }
        if (!known(screen))
            return;
        value = v;
        reader.expect(v);
        apply(v);
    }

    // One brightnessctl at a time. A key held down asks for a new level every few milliseconds: the ones asked while it runs
    // used to be dropped, now only the latest waits for it to finish.
    property real wanted: -1
    function apply(v) {
        if (setter.running) {
            wanted = v;
            return;
        }
        setter.command = ["brightnessctl", "-q", "set", Math.round(v * 100) + "%"];
        setter.running = true;
    }

    onValueChanged: if (armed) LineState.showGauge("bri", value)

    function step(direction) {
        const screen = Hyprland.focusedMonitor?.name ?? "";
        if (!known(screen))
            return;
        set(screen, level(screen) + direction * Config.levelStep / 100);
        LineState.showGauge("bri", level(screen));
    }

    // The laptop's own panel is one of the screens (with the lid closed and only external screens there is nothing to read).
    readonly property var panelName: /^(eDP|LVDS|DSI)/
    readonly property bool panelOn: Quickshell.screens.some(s => panelName.test(s.name))

    BacklightReader {
        id: reader
        active: !Lock.locked && root.panelOn
        // what the hardware says while a set is still on its way is the old level
        onValueChanged: if (!setter.running) root.value = reader.value
    }

    Process {
        id: setter
        onExited: {
            if (root.wanted >= 0) {
                const v = root.wanted;
                root.wanted = -1;
                root.apply(v);
            }
        }
    }

    // External monitors. A DDC write takes about 0.4 s: one at a time, and only the latest level of each screen waits.
    property var waiting: ({})

    function setMonitor(screen, v) {
        monitors = Object.assign({}, monitors, { [screen]: Object.assign({}, monitors[screen], { value: v }) });
        LineState.showGauge("bri", v);
        waiting[screen] = v;
        if (!writer.running)
            writeNext();
    }

    function writeNext() {
        const screen = Object.keys(waiting)[0];
        if (screen === undefined)
            return;
        const m = monitors[screen], v = waiting[screen];
        delete waiting[screen];
        if (!m)
            return writeNext();
        writer.command = ["ddcutil", "setvcp", "10", String(Math.round(v * m.max)), "--bus", String(m.bus), "--noverify", "--skip-ddc-checks"];
        writer.running = true;
    }

    Process {
        id: writer
        onExited: root.writeNext()
    }

    // Which ones answer, and their level: when a monitor comes or goes, and when quick settings opens (its own buttons
    // change it too, and it tells nobody).
    readonly property string externals: Quickshell.screens.map(s => s.name).filter(n => !panelName.test(n)).join(" ")
    onExternalsChanged: settle.restart()
    property string probing: ""
    property string probed: ""   // the external screens of the last look

    function refresh() {
        if (externals === "" || finder.running || writer.running)
            return;
        probing = externals;
        finder.running = true;
    }

    // a monitor just plugged in doesn't answer at once
    Timer {
        id: settle
        interval: 3000
        running: true
        onTriggered: {
            if (root.externals === "")
                root.monitors = {};
            else if (finder.running || writer.running)
                restart();
            else
                root.refresh();
        }
    }

    Process {
        id: finder
        // "Invalid display" (a laptop's panel, a monitor without DDC/CI) opens a block too, and is left out
        command: ["sh", "-c", `command -v ddcutil > /dev/null || exit 0
            ddcutil detect --terse 2> /dev/null | awk '
                /^[A-Z]/ { ok = $1 == "Display" }
                ok && /I2C bus:/ { bus = $NF; sub(".*i2c-", "", bus) }
                ok && /DRM connector:/ { name = $NF; sub("^card[0-9]+-", "", name); print name, bus }' |
            while read -r name bus; do
                echo "$name $bus $(ddcutil getvcp 10 --bus "$bus" --terse --skip-ddc-checks 2> /dev/null < /dev/null)"
            done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const next = {};
                for (const line of text.split("\n")) {
                    const m = line.match(/^(\S+) (\d+) VCP 10 C (\d+) (\d+)$/);
                    if (m && Number(m[4]) > 0)
                        next[m[1]] = { bus: Number(m[2]), max: Number(m[4]), value: Number(m[3]) / Number(m[4]) };
                }
                // moved while it was being read: what was asked is newer
                if (writer.running)
                    for (const name in next)
                        next[name].value = root.monitors[name]?.value ?? next[name].value;
                root.monitors = next;
                root.probed = root.probing;
            }
        }
    }

    // Ignore the first reading.
    Timer {
        running: true
        interval: 2500
        onTriggered: root.armed = true
    }
}
