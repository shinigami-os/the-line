pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// The cheat sheet's zsh tab (services/Cheatsheet.qml): the shell's key bindings (bindkey), for the editing commands
// worth knowing. Not for a fish user (CheatsheetFish).
Singleton {
    id: root

    property var groups: []   // [{ group, rows: [{ keys: [[cap, ...], ...], text }] }]

    function refresh() {
        if (!bindkey.running)
            bindkey.running = true;
    }

    readonly property var zshWidgets: ({
        "beginning-of-line": ["Moving", "Start of the line"], "end-of-line": ["Moving", "End of the line"],
        "backward-word": ["Moving", "One word back"], "forward-word": ["Moving", "One word forward"],
        "accept-suggestion-or-forward-word": ["Moving", "One word forward (or take the suggestion's next word)"],
        "backward-kill-word": ["Editing", "Delete the previous word"], "kill-word": ["Editing", "Delete the next word"],
        "kill-line": ["Editing", "Delete to the end of the line"], "backward-kill-line": ["Editing", "Delete to the start of the line"],
        "kill-whole-line": ["Editing", "Delete the whole line"], "yank": ["Editing", "Paste what was deleted"],
        "undo": ["Editing", "Undo"], "transpose-chars": ["Editing", "Swap two letters"],
        "history-incremental-search-backward": ["History", "Search the history"],
        "history-search-backward": ["History", "Previous command starting the same"],
        "history-search-forward": ["History", "Next command starting the same"],
        "autosuggest-accept": ["History", "Take the grey suggestion"],
        "push-line": ["Line", "Set the line aside, type another, get it back"],
        "clear-screen": ["Line", "Clear the screen"], "expand-or-complete": ["Line", "Complete"],
        "edit-command-line": ["Line", "Edit the line in your editor"]
    })

    readonly property var zshSequences: ({
        "^[[A": "↑", "^[[B": "↓", "^[[C": "→", "^[[D": "←", "^[OA": "↑", "^[OB": "↓", "^[OC": "→", "^[OD": "←",
        "^[[1;5A": "Ctrl+↑", "^[[1;5B": "Ctrl+↓", "^[[1;5C": "Ctrl+→", "^[[1;5D": "Ctrl+←",
        "^[[3~": "Delete", "^[[3;5~": "Ctrl+Delete", "^[[H": "Home", "^[[F": "End", "^[OH": "Home", "^[OF": "End",
        "^@": "Ctrl+Space", "^?": "Backspace", "^I": "Tab", "^H": "Ctrl+Backspace"
    })

    function zshKey(seq) {
        if (zshSequences[seq])
            return zshSequences[seq].split("+");
        if (/^\^[A-Z]$/.test(seq))
            return ["Ctrl", seq[1]];
        if (/^\^\[[a-z]$/.test(seq))
            return ["Alt", seq[2].toUpperCase()];
        if (/^\^X\^[A-Z]$/.test(seq))
            return ["Ctrl", "X", "Ctrl", seq[3]];
        return null;   // anything else is too obscure for a cheat sheet
    }

    Process {
        id: bindkey
        command: ["sh", "-c", "s=$(awk -F: -v u=\"$(id -un)\" '$1 == u { print $7 }' /etc/passwd); case \"${s:-$SHELL}\" in */fish) ;; *) command -v zsh >/dev/null && zsh -ic 'bindkey' 2>/dev/null ;; esac"]
        stdout: StdioCollector {
            onStreamFinished: {
                const groups = {};
                const order = [];
                const byWidget = {};
                for (const line of text.split("\n")) {
                    const m = line.match(/^"(.*)" (\S+)$/);
                    if (!m || !root.zshWidgets[m[2]])
                        continue;
                    const caps = root.zshKey(m[1]);
                    if (!caps)
                        continue;
                    const [g, t] = root.zshWidgets[m[2]];
                    if (!groups[g]) {
                        groups[g] = [];
                        order.push(g);
                    }
                    if (byWidget[m[2]] === undefined) {
                        byWidget[m[2]] = groups[g].length;
                        groups[g].push({ keys: [], text: t });
                    }
                    groups[g][byWidget[m[2]]].keys.push(caps);
                }
                const preferred = ["Moving", "Editing", "History", "Line"];
                order.sort((a, b) => preferred.indexOf(a) - preferred.indexOf(b));
                root.groups = order.map(g => ({ group: g, rows: groups[g] }));
            }
        }
    }
}
