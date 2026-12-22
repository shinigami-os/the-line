pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Updates: looking for updates now, installing them, and the base's daily look. The work is root's
// (`the-line-settings-admin updates ...`), and goes on when Settings is closed: its last line and how it ended are read from
// /var/lib/the-line-updates, so a Settings opened again in the middle shows it too.
Singleton {
    id: root

    readonly property string admin: "/usr/libexec/the-line/the-line-settings-admin"
    property bool flux: true
    property bool canDaily: false   // the base has the daily look
    property bool daily: false
    property string looked: ""      // when it was last looked for: "today 14:02"
    property string doing: ""       // "look", "install", "" when idle
    property string line: ""        // the last thing flux said
    property string error: ""
    property bool wanted: false     // the page is on screen: follow the work
    property bool asking: false     // the password dialog is up

    function run(args) {
        if (work.running || doing !== "")
            return;
        error = "";
        asking = true;
        work.command = ["pkexec", admin, "updates"].concat(args);
        work.running = true;
    }

    // The Settings row reads and writes this backend (Registry: source "updates").
    function set(key, value) {
        if (key === "daily")
            run(["daily", value ? "on" : "off"]);
    }

    onWantedChanged: if (wanted) poll()

    function poll() {
        if (!reader.running)
            reader.running = true;
    }

    Process {
        id: work
        stderr: StdioCollector {
            id: workErr
        }
        onExited: code => {
            root.asking = false;
            if (code === 127 && workErr.text.includes("No such file"))
                root.error = "The part that installs isn't here: reinstall The Line (from its sources: sudo ./install.sh)";
            else if (code === 126 || code === 127)
                root.error = "Not done: the password was cancelled or refused";
            else if (code !== 0)
                root.error = workErr.text.trim().split("\n").pop() || "That didn't work";
            root.poll();
            Updates.refresh();
        }
    }

    Process {
        id: reader
        command: ["sh", "-c", `
            command -v flux >/dev/null && echo flux
            [ -d /etc/sv/periodic ] && { [ -e /var/lib/kira/periodic/updates.off ] && echo daily=off || echo daily=on; }
            echo "looked=$(stat -c %Y /var/lib/flux/sys-updates 2>/dev/null)"
            d=/var/lib/the-line-updates
            state=$(cat "$d/state" 2>/dev/null)
            if [ -e "$d/lock" ] && ! flock -n -s "$d/lock" true; then
                echo "doing=$state"
            elif [ "$state" = install ]; then
                echo cut
            elif [ "$state" = failed ]; then
                echo failed
            fi
            echo "line=$(tail -c 2000 "$d/log" 2>/dev/null | tr '\\r' '\\n' | sed 's/\x1b\\[[0-9;]*m//g' | grep -v '^ *$' | tail -n 1)"`]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = {};
                for (const l of text.split("\n")) {
                    const eq = l.indexOf("=");
                    v[eq > 0 ? l.slice(0, eq) : l] = eq > 0 ? l.slice(eq + 1).trim() : true;
                }
                root.flux = v.flux === true;
                root.canDaily = v.daily !== undefined;
                root.daily = v.daily === "on";
                root.looked = v.looked ? root.when(new Date(Number(v.looked) * 1000)) : "";
                const was = root.doing;
                root.doing = v.doing ?? "";
                root.line = v.line ?? "";
                if (v.cut && root.error === "")
                    root.error = "The last update was cut off before its end: run it again";
                if (root.doing === "" && v.failed && root.error === "" && (was !== "" || root.asking))
                    root.error = root.line || "That didn't work";
                if (was !== "" && root.doing === "")
                    Updates.refresh();
            }
        }
    }

    function when(date) {
        const days = Math.round((new Date().setHours(0, 0, 0, 0) - new Date(date).setHours(0, 0, 0, 0)) / 86400000);
        return (days <= 0 ? "today" : days === 1 ? "yesterday" : days + " days ago") + " at " + Config.timeLabel(date);
    }

    Timer {
        running: root.wanted && (root.doing !== "" || root.asking)
        repeat: true
        interval: 700
        onTriggered: root.poll()
    }
}
