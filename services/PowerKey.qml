import QtQuick
import Quickshell
import Quickshell.Io

// The power button belongs to The Line (its power menu asks first), but logind sees the key before the compositor and
// acts on it: with systemd it powers off at once (its HandlePowerKey), whatever Settings says. Holding an inhibitor for
// that key from the session makes logind leave it alone, on systemd and on elogind alike. The inhibitor is held by a
// process that reads the shell's stdin: when the shell ends, however it ends, the pipe closes and the inhibitor goes.
Scope {
    Process {
        running: true
        stdinEnabled: true
        command: ["sh", "-c", "inhibit=$(command -v systemd-inhibit || command -v elogind-inhibit) || exit 0; "
            + "exec \"$inhibit\" --what=handle-power-key --who=\"The Line\" --why=\"The power button opens The Line's power menu\" --mode=block cat"]
    }
}
