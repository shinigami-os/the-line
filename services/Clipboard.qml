pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// The clipboard history, from cliphist (recorded by session/the-line-clipboard). Images get a thumbnail, decoded
// into the runtime directory.
Singleton {
    id: root

    property var entries: []   // newest first: { id, text, image: { format, w, h, size } | null, thumb }
    readonly property string thumbDir: Quickshell.env("XDG_RUNTIME_DIR") + "/the-line-clip"

    function refresh() {
        if (!lister.running)
            lister.running = true;
    }

    function copy(id) {
        Quickshell.execDetached(["sh", "-c", "cliphist decode " + Number(id) + " | wl-copy"]);
    }

    function remove(id) {
        const gone = entries.find(e => e.id === id);
        entries = entries.filter(e => e.id !== id);
        Quickshell.execDetached(["sh", "-c", "printf '%s\\t\\n' " + Number(id) + " | cliphist delete"]);
        // its picture goes with it
        if (gone?.image)
            Quickshell.execDetached(["rm", "-f", thumbDir + "/" + Number(id) + "." + gone.image.format]);
    }

    function wipe() {
        entries = [];
        Quickshell.execDetached(["cliphist", "wipe"]);
        Quickshell.execDetached(["sh", "-c", "rm -rf \"$1\"", "sh", thumbDir]);
    }

    Process {
        id: lister
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = [];
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab <= 0)
                        continue;
                    const id = Number(line.slice(0, tab));
                    const preview = line.slice(tab + 1);
                    const m = preview.match(/^\[\[ binary data (.+?) (png|jpe?g|webp|bmp|gif) (\d+)x(\d+) \]\]$/);
                    list.push({
                        id: id,
                        text: m ? "" : preview,
                        image: m ? { size: m[1], format: m[2], w: Number(m[3]), h: Number(m[4]) } : null,
                        thumb: m ? "file://" + root.thumbDir + "/" + id + "." + m[2] : ""
                    });
                }
                root.entries = list;
                // Thumbnails for the most recent images.
                // Anything in the folder that is no longer one of them is deleted (a removed or wiped entry, an old copy).
                const ids = list.filter(e => e.image).slice(0, 40).map(e => e.id + "." + e.image.format);
                thumbs.command = ["sh", "-c", "mkdir -p -m 700 \"$1\" && cd \"$1\" && shift && for f in *; do case \" $* \" in *\" $f \"*) ;; *) rm -f -- \"$f\" ;; esac; done; "
                    + "for f; do [ -s \"$f\" ] || cliphist decode \"${f%%.*}\" > \"$f\"; done", "sh", root.thumbDir].concat(ids);
                thumbs.running = true;
            }
        }
    }

    // When the thumbnails are written, re-announce the entries so the images load.
    Process {
        id: thumbs
        onExited: root.entries = root.entries.slice()
    }
}
