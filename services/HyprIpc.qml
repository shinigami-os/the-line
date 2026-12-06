pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Hyprland's own socket, the one hyprctl talks to, without a process for every question (hyprctl is a fork and an exec
// each time). One connection at a time: questions wait their turn, and Hyprland hangs up after each answer.
Singleton {
    id: root

    // Asks `command` ("j/clients", "j/monitors all", "j/binds", "j/activewindow"...) and calls done(reply) with the
    // parsed JSON, or with null when Hyprland doesn't answer in time or answers with something else.
    function json(command, done) {
        _queue.push({ command: command, done: done, wantsJson: true });
        _next();
    }

    // A command that isn't a question: "reload", "dispatch ...". done(reply) is optional: Hyprland's answer as text
    // ("ok", or what went wrong), null when it doesn't answer.
    function send(command, done) {
        _queue.push({ command: command, done: done ?? null, wantsJson: false });
        _next();
    }

    property var _queue: []
    property var _current: null
    property string _reply: ""

    function _next() {
        if (_current || _queue.length === 0)
            return;
        _current = _queue.shift();
        _reply = "";
        timeout.restart();
        sock.connected = true;
    }

    function _finish(value) {
        const cur = _current;
        if (!cur)
            return;
        _current = null;
        timeout.stop();
        lost.stop();
        if (sock.connected)
            sock.connected = false;
        if (cur.done)
            cur.done(value);
        pump.restart();   // the next question once this connection is closed
    }

    Timer {
        id: pump
        interval: 1
        onTriggered: root._next()
    }

    // The connection ended without a complete answer. Handled after the socket's own signal has returned: closing the
    // socket from inside it crashes Quickshell.
    Timer {
        id: lost
        interval: 1
        onTriggered: root._finish(null)
    }

    Timer {
        id: timeout
        interval: 2500
        onTriggered: root._finish(null)
    }

    Socket {
        id: sock

        path: Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") + "/.socket.sock"
        onConnectedChanged: {
            if (connected && root._current) {
                write(root._current.command);
                flush();
            } else if (!connected && root._current) {
                lost.restart();
            }
        }
        onError: lost.restart()
        // chunks as they arrive: the end of an answer has no newline after it
        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                const cur = root._current;
                if (!cur)
                    return;
                root._reply += data;
                if (!cur.wantsJson) {
                    root._finish(root._reply);
                    return;
                }
                // a JSON answer ends with a closing bracket; only then is it worth parsing
                const t = root._reply.replace(/\s+$/, "");
                if (!t.endsWith("}") && !t.endsWith("]"))
                    return;
                try {
                    root._finish(JSON.parse(t));
                } catch (e) {}
            }
        }
    }
}
