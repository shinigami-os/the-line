pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Add-ons > Kagemusha: kagemusha (`kage`), which makes every app see a bigger screen than the real one and
// scales it down onto the panel. Off unless the user turns it on; it is not saved: `kage up` is a session thing.
Singleton {
    id: root

    property bool installed: false
    property string size: "off"       // "off", or the decoy's size as kage reports it: "2560x1440@60"
    property string screen: Displays.main   // the real screen it shows on
    property bool busy: false
    property string error: ""

    function refresh() {
        status.running = true;
    }

    // Registry rows: "screen", then "size" (`kage up` wants a real output to mirror).
    function set(key, v) {
        if (key === "screen") {
            screen = v;
            return;
        }
        if (busy)
            return;
        if (!installed) {
            error = "kagemusha is not installed (Settings > Add-ons installs it)";
            return;
        }
        busy = true;
        error = "";
        run.command = v === "off" ? ["kage", "down"] : ["kage", "up", String(v), "--on", screen || Displays.main];
        run.running = true;
    }

    Component.onCompleted: which.running = true

    Process {
        id: which
        command: ["sh", "-c", "command -v kage"]
        onExited: code => {
            root.installed = code === 0;
            if (root.installed)
                root.refresh();
        }
    }

    Process {
        id: status
        command: ["kage", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/^up: (\S+)/);
                root.size = m ? m[1] : "off";
            }
        }
    }

    Process {
        id: run
        stderr: StdioCollector {
            onStreamFinished: root.error = text.trim() !== "" ? text.trim().split("\n").pop() : ""
        }
        onExited: {
            root.busy = false;
            root.refresh();
        }
    }
}
