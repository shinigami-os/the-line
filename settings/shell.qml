//@ pragma AppId the-line-settings

import QtQuick
import TheLine.Ui 1.1
import Quickshell
import Quickshell.Io
import qs.modules.settings
import qs.services

// The Line's settings app: its own process and window (app-id "the-line-settings"), sharing Theme, Anim, Config and
// the common components with the shell. Started by session/the-line-settings (SUPER+I, the launcher).
ShellRoot {

    // The design language (TheLine.Ui) follows this user's choices.
    Binding { target: Theme; property: "accent"; value: Config.accent }
    Binding { target: Anim; property: "scale"; value: Config.motionScale }
    Binding { target: Anim; property: "reduce"; value: Config.reduceMotion }
    // The screens just changed: the window comes forward to ask whether to keep them (it may have moved with them).
    Connections {
        target: Displays

        function onPendingChanged() {
            if (Displays.pending)
                HyprIpc.send("dispatch hl.dsp.focus({ window = \"class:the-line-settings\" })");
        }
    }

    // Created up front: it watches the "accent from the wallpaper" setting.
    readonly property var accent: Accent

    FloatingWindow {
        id: win

        title: "Settings"
        implicitWidth: 1120
        implicitHeight: 740
        color: Theme.bg

        // Closing the window ends the app; with screen changes not applied, it comes back to ask first.
        onVisibleChanged: {
            if (visible)
                return;
            // a screen change waiting to be kept or not: the window stays until it is answered
            if (Displays.pending) {
                visible = true;
                return;
            }
            if (Displays.dirty && !Displays.pending) {
                visible = true;
                view.quit();
            } else {
                view.readChanges();
                Config.flush();
                Qt.quit();
            }
        }

        SettingsView {
            id: view
            anchors.fill: parent
            Component.onCompleted: {
                const section = Quickshell.env("THE_LINE_SETTINGS_SECTION");
                if (section)
                    view.open(section);
            }
        }
    }

    IpcHandler {
        target: "settings"

        // Brings the window forward, on a section if one is given.
        function open(section: string): void {
            if (section !== "")
                view.open(section);
            HyprIpc.send("dispatch hl.dsp.focus({ window = \"class:the-line-settings\" })");
        }
    }
}
