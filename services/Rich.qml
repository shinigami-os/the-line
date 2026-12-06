pragma Singleton

import QtQuick
import Quickshell

// Text that goes into a Text with textFormat StyledText next to markup of ours (a <font> around a time, a count).
// A file name, a player's name or a window title come from outside: `<img src="http://…">` in one would be fetched,
// `<font>` or `<h1>` would change what is on screen. safe() makes an outside string plain text again inside styled text.
Singleton {
    function safe(s) {
        return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
}
