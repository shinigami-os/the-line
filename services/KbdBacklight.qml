pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The keyboard backlight, if the laptop exposes one (a "*kbd_backlight*" LED for brightnessctl).
// Its keys (XF86KbdBrightnessUp/Down) step it and show it on the line; without one they do nothing.
Singleton {
    id: root

    property string device: ""
    property real value: 0   // 0..1
    property int max: 0

    readonly property bool available: device !== ""

    // One step = one level on keyboards with a few levels, else the level step from the config.
    function step(direction) {
        if (!available)
            return;
        // the level as it is now: Fn+Space on the keyboard changes it without telling anyone
        level.reload();
        const now = Number(level.text().trim());
        if (!isNaN(now) && max > 0)
            value = now / max;
        const stepValue = max <= 10 ? 1 / max : Config.levelStep / 100;
        value = Math.max(0, Math.min(1, value + direction * stepValue));
        apply(Math.round(value * max));
        LineState.showGauge("kbd", value);
    }

    // One brightnessctl at a time: only the latest level asked for while one runs is set after it.
    property int wanted: -1
    function apply(raw) {
        if (setter.running) {
            wanted = raw;
            return;
        }
        setter.command = ["brightnessctl", "-q", "-d", device, "set", raw.toString()];
        setter.running = true;
    }

    FileView {
        id: level
        path: root.device === "" ? "" : "/sys/class/leds/" + root.device + "/brightness"
        blockAllReads: true
        printErrors: false
    }

    Process {
        id: finder
        running: true
        command: ["brightnessctl", "-l", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                // device,class,current,percent,max
                const line = text.split("\n").find(l => /kbd_backlight/.test(l.split(",")[0] ?? ""));
                if (!line)
                    return;
                const f = line.split(",");
                root.device = f[0];
                root.max = Number(f[4]) || 0;
                root.value = root.max > 0 ? Number(f[2]) / root.max : 0;
            }
        }
    }

    Process {
        id: setter
        onExited: {
            if (root.wanted >= 0) {
                const raw = root.wanted;
                root.wanted = -1;
                root.apply(raw);
            }
        }
    }
}
