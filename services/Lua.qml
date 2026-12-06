pragma Singleton

import QtQuick
import Quickshell

// Text that goes into a Lua file Hyprland loads (apps.lua, floating.lua, monitors.lua). One escaper for all of them:
// a window class, an app name or an output name come from outside, and a quote or a line break in one must stay text.
Singleton {
    // A Lua string literal. Backslash and quote are escaped, every control character (a line break ends a `--` comment
    // and a statement alike, CR included) becomes \ddd, three digits so the next character can't join it.
    function str(s) {
        return "\"" + String(s).replace(/[\\"\u0000-\u001f\u007f]/g, c => c === "\\" ? "\\\\" : c === "\"" ? "\\\"" : "\\" + ("00" + c.charCodeAt(0)).slice(-3)) + "\"";
    }

    // What `str` made, read back: the inside of a literal, without its quotes.
    function unstr(s) {
        return s.replace(/\\(\d{1,3}|.)/g, (m, c) => {
            if (/^\d/.test(c))
                return String.fromCharCode(parseInt(c, 10));
            return c === "n" ? "\n" : c === "t" ? "\t" : c === "r" ? "\r" : c;
        });
    }

    // A window class as the exact-match regex of a window rule, as a Lua string literal.
    function classPattern(cls) {
        return str("^(" + cls.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + ")$");
    }
}
