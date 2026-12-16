pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// The cheat sheet's fish tab (services/Cheatsheet.qml), when fish is the login shell: its key bindings (`bind`), for
// the editing commands worth knowing. fish 4 names keys like ctrl-a, alt-left, shift-tab, ctrl-x,ctrl-e.
Singleton {
    id: root

    property var groups: []   // [{ group, rows: [{ keys: [[cap, ...], ...], text }] }]

    function refresh() {
        if (!bind.running)
            bind.running = true;
    }

    readonly property var fishCommands: ({
        "beginning-of-line": ["Moving", "Start of the line"], "end-of-line": ["Moving", "End of the line"],
        "backward-word": ["Moving", "One word back"], "forward-word": ["Moving", "One word forward"],
        "backward-token": ["Moving", "One argument back"], "forward-token": ["Moving", "One argument forward"],
        "prevd-or-backward-word": ["Moving", "One word back (empty line: the previous folder)"],
        "nextd-or-forward-word": ["Moving", "One word forward (empty line: the next folder)"],
        "prevd-or-backward-token": ["Moving", "One argument back (empty line: the previous folder)"],
        "nextd-or-forward-token": ["Moving", "One argument forward (empty line: the next folder)"],
        "backward-kill-word": ["Editing", "Delete the previous word"], "kill-word": ["Editing", "Delete the next word"],
        "backward-kill-path-component": ["Editing", "Delete the previous part of the path"],
        "backward-kill-token": ["Editing", "Delete the previous argument"], "kill-token": ["Editing", "Delete the next argument"],
        "kill-line": ["Editing", "Delete to the end of the line"], "backward-kill-line": ["Editing", "Delete to the start of the line"],
        "kill-whole-line": ["Editing", "Delete the whole line"], "yank": ["Editing", "Paste what was deleted"],
        "yank-pop": ["Editing", "Paste an older deletion instead"], "undo": ["Editing", "Undo"], "redo": ["Editing", "Redo"],
        "transpose-chars": ["Editing", "Swap two letters"], "transpose-words": ["Editing", "Swap two words"],
        "upcase-word": ["Editing", "Upper-case the word"], "downcase-word": ["Editing", "Lower-case the word"],
        "capitalize-word": ["Editing", "Capitalise the word"],
        "history-pager": ["History", "Search the history"],
        "up-or-search": ["History", "Previous command (one containing what is typed)"],
        "down-or-search": ["History", "Next command (one containing what is typed)"],
        "history-prefix-search-backward": ["History", "Previous command starting the same"],
        "history-prefix-search-forward": ["History", "Next command starting the same"],
        "history-token-search-backward": ["History", "An argument of an older command"],
        "accept-autosuggestion": ["History", "Take the grey suggestion"],
        "forward-char": ["History", "At the end of the line: take the grey suggestion"],
        "complete": ["Line", "Complete"], "complete-and-search": ["Line", "Complete, searching the choices"],
        "clear-screen": ["Line", "Clear the screen"], "cancel-commandline": ["Line", "Drop the line"],
        "edit_command_buffer": ["Line", "Edit the line in your editor"],
        "fish_commandline_prepend sudo": ["Line", "Put sudo in front"],
        "__fish_man_page": ["Line", "The command's manual page"],
        "__fish_whatis_current_token": ["Line", "What the command is"],
        "__fish_list_current_token": ["Line", "List the folder under the cursor"],
        "__fish_paginate": ["Line", "Send the output to a pager"],
        "fish_clipboard_copy": ["Line", "Copy the line"], "fish_clipboard_paste": ["Line", "Paste"]
    })

    readonly property var keyNames: ({
        "up": "↑", "down": "↓", "left": "←", "right": "→", "home": "Home", "end": "End", "delete": "Delete",
        "backspace": "Backspace", "tab": "Tab", "enter": "Enter", "escape": "Esc", "space": "Space", "pageup": "PgUp",
        "pagedown": "PgDn", "insert": "Insert"
    })
    readonly property var modNames: ({ "ctrl": "Ctrl", "alt": "Alt", "shift": "Shift", "super": "Super" })

    function fishKey(name) {
        if (name.includes("\\"))
            return null;   // a raw escape sequence: too obscure for a cheat sheet
        const caps = [];
        for (const part of name.split(",")) {
            const m = part.match(/^((?:(?:ctrl|alt|shift|super)-)*)(.+)$/);
            if (!m)
                return null;
            for (const mod of m[1].split("-").filter(s => s !== ""))
                caps.push(modNames[mod]);
            const key = keyNames[m[2]] ?? (m[2].length === 1 ? m[2].toUpperCase() : /^f\d+$/.test(m[2]) ? m[2].toUpperCase() : null);
            if (!key)
                return null;
            caps.push(key);
        }
        return caps;
    }

    Process {
        id: bind
        command: ["sh", "-c", "s=$(awk -F: -v u=\"$(id -un)\" '$1 == u { print $7 }' /etc/passwd); case \"${s:-$SHELL}\" in */fish) command -v fish >/dev/null && fish -ic bind 2>/dev/null ;; esac"]
        stdout: StdioCollector {
            onStreamFinished: {
                const groups = {};
                const order = [];
                const byCommand = {};
                for (const line of text.split("\n")) {
                    // the emacs-style bindings fish starts with (no mode), or vi's insert mode
                    const m = line.match(/^bind (?:--preset )?(?:-M insert )?(\S+) (.+)$/);
                    if (!m)
                        continue;
                    const command = m[2].replace(/^'(.*)'$/, "$1");
                    if (!root.fishCommands[command])
                        continue;
                    const caps = root.fishKey(m[1]);
                    if (!caps)
                        continue;
                    const [g, t] = root.fishCommands[command];
                    if (!groups[g]) {
                        groups[g] = [];
                        order.push(g);
                    }
                    if (byCommand[command] === undefined) {
                        byCommand[command] = groups[g].length;
                        groups[g].push({ keys: [], text: t });
                    }
                    if (!groups[g][byCommand[command]].keys.some(k => k.join("+") === caps.join("+")))
                        groups[g][byCommand[command]].keys.push(caps);
                }
                const preferred = ["Moving", "Editing", "History", "Line"];
                order.sort((a, b) => preferred.indexOf(a) - preferred.indexOf(b));
                root.groups = order.map(g => ({ group: g, rows: groups[g] }));
            }
        }
    }
}
