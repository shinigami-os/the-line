pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Every wallpaper to pick from: The Line's (assets/wallpapers), Kira's, and yours (Pictures/Wallpapers,
// ~/.local/share/wallpapers): pictures, animated GIFs and videos (mp4, webm, mkv, mov). Read again by refresh().
// Shared by Settings > Appearance and the shell's picker (SUPER+T).
Singleton {
    id: root

    property var files: []
    property bool loaded: false

    function refresh() {
        if (!proc.running)
            proc.running = true;
    }

    Component.onCompleted: refresh()

    Process {
        id: proc
        command: ["sh", "-c", "p=$(xdg-user-dir PICTURES 2>/dev/null); case \"$p\" in \"\" | \"$HOME\") p=\"$HOME/Pictures\" ;; esac; "
            + "for d in \"$1/assets/wallpapers\" /usr/share/kira/wallpapers /usr/share/backgrounds \"$p/Wallpapers\" \"$HOME/.local/share/wallpapers\"; do "
            + "find \"$d\" -maxdepth 1 -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.gif' "
            + "-o -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \\) 2>/dev/null | sort; done",
            "sh", Config.shellRoot]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = text.split("\n").filter(f => f !== "");
                if (JSON.stringify(list) !== JSON.stringify(root.files))
                    root.files = list;
                root.loaded = true;
                Frames.make(root.files.filter(f => Config.wallpaperKind(f) === "video"));
            }
        }
    }
}
