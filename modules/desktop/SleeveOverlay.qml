pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs.services

// One screen's part of Sleeve (services/Sleeve.qml): the container when it is open here, and the moves that start
// here (a window running into the pointer, a window growing back out to its place). Drawn on the line's surface, over
// the windows.
Item {
    id: overlay

    required property var screen   // this surface's ShellScreen

    readonly property string screenName: screen.name
    readonly property bool openHere: Sleeve.openScreen === screenName
    readonly property var flight: (Sleeve.flight?.screen ?? "") === screenName ? Sleeve.flight : null

    function lerp(a, b, t) {
        return a + (b - a) * t;
    }

    function lerpRect(a, b, t) {
        return { x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t), w: lerp(a.w, b.w, t), h: lerp(a.h, b.h, t) };
    }

    function toplevel(address) {
        return Hyprland.toplevels.values.find(t => t.address === address)?.wayland ?? null;
    }

    function appName(cls) {
        return cls === "" ? "window" : (DesktopEntries.heuristicLookup(cls)?.name ?? cls);
    }

    function appIcon(cls) {
        const name = cls === "" ? "" : (DesktopEntries.heuristicLookup(cls)?.icon ?? "");
        return name !== "" ? Quickshell.iconPath(name, true) : "";
    }

    // A 1 px line from (x1, y1) to (x2, y2).
    component Ray: Rectangle {
        property real x1
        property real y1
        property real x2
        property real y2

        x: x1
        y: y1 - 0.5
        width: Math.hypot(x2 - x1, y2 - y1)
        height: 1
        transformOrigin: Item.Left
        rotation: Math.atan2(y2 - y1, x2 - x1) * 180 / Math.PI
        antialiasing: true
    }

    // A rectangle given as { x, y, w, h }.
    component Box: Rectangle {
        property var r: ({ x: 0, y: 0, w: 0, h: 0 })

        x: r.x
        y: r.y
        width: r.w
        height: r.h
    }

    // ------------------------------------------------------------------ the container

    // The open container holds the pointer on this screen: its moves pick, a click on a tile brings that window back,
    // anywhere else closes, the wheel moves along the files' thread. (Under the files' tags, which take their own clicks.)
    MouseArea {
        anchors.fill: parent
        enabled: overlay.openHere
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onPositionChanged: mouse => Sleeve.pointerAt(mouse.x, mouse.y)
        onPressed: mouse => {
            if (mouse.button === Qt.LeftButton)
                Sleeve.clickAt(mouse.x, mouse.y);
            else
                Sleeve.close();
        }
        onWheel: wheel => Sleeve.scroll(wheel.angleDelta.y < 0 === (Sleeve.threadDir > 0) ? 1 : -1)
    }

    Item {
        id: box

        property bool live: false
        property var entries: []
        property point anchor
        property int dir: 1
        property int side: 1
        property real draw: 0
        readonly property var picked: overlay.openHere && Sleeve.selected >= 0 ? entries[Sleeve.selected] ?? null : null
        readonly property int shownFiles: Math.max(0, Math.min(Sleeve.maxShown, Sleeve.files.length - Sleeve.offset))
        readonly property real threadLen: Sleeve.threadLead + Sleeve.threadStep * shownFiles

        anchors.fill: parent
        visible: live

        Connections {
            target: overlay

            function onOpenHereChanged() {
                if (overlay.openHere) {
                    closing.stop();
                    box.entries = Sleeve.entries;
                    box.anchor = Sleeve.anchor;
                    box.dir = Sleeve.threadDir;
                    box.side = Sleeve.threadSide;
                    box.opacity = 1;
                    box.draw = 0;
                    box.live = true;
                    opening.restart();
                } else if (box.live) {
                    opening.stop();
                    closing.restart();
                }
            }
        }

        // The lines draw themselves out of the pointer, the thread drops; the tiles and tags arrive after them, one after
        // the other.
        NumberAnimation {
            id: opening
            target: box
            property: "draw"
            to: 1
            duration: Anim.base
            easing.type: Anim.easing
        }
        // Back in, all at once.
        ParallelAnimation {
            id: closing

            NumberAnimation {
                target: box
                property: "draw"
                to: 0
                duration: Anim.exitFade
            }
            NumberAnimation {
                target: box
                property: "opacity"
                to: 0
                duration: Anim.exitFade
            }
            onFinished: {
                box.live = false;
                box.entries = [];
            }
        }

        Repeater {
            model: box.entries

            Ray {
                required property var modelData
                required property int index

                x1: box.anchor.x
                y1: box.anchor.y
                x2: overlay.lerp(box.anchor.x, modelData.x, box.draw)
                y2: overlay.lerp(box.anchor.y, modelData.y, box.draw)
                color: overlay.openHere && Sleeve.selected === index ? Theme.text : Theme.borderStrong
            }
        }

        // The pick's old place, outlined, and the line going on from its tile to it.
        Box {
            visible: box.picked !== null
            r: box.picked?.rect ?? ({ x: 0, y: 0, w: 0, h: 0 })
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.45)
        }
        Ray {
            readonly property var e: box.picked
            readonly property var hit: {
                if (!e)
                    return null;
                const r = e.rect;
                if (e.x >= r.x && e.x <= r.x + r.w && e.y >= r.y && e.y <= r.y + r.h)
                    return null;
                const dx = r.x + r.w / 2 - e.x, dy = r.y + r.h / 2 - e.y;
                const tx = e.x >= r.x && e.x <= r.x + r.w ? 0 : ((dx > 0 ? r.x : r.x + r.w) - e.x) / dx;
                const ty = e.y >= r.y && e.y <= r.y + r.h ? 0 : ((dy > 0 ? r.y : r.y + r.h) - e.y) / dy;
                const t = Math.max(tx, ty);
                return Qt.point(e.x + dx * t, e.y + dy * t);
            }

            visible: hit !== null
            x1: e?.x ?? 0
            y1: e?.y ?? 0
            x2: hit?.x ?? 0
            y2: hit?.y ?? 0
            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.45)
        }

        Repeater {
            model: box.entries

            Rectangle {
                id: tile

                required property var modelData
                required property int index
                readonly property var item: modelData.item ?? null
                readonly property bool lit: overlay.openHere && Sleeve.selected === index
                readonly property string icon: overlay.appIcon(item?.cls ?? "")
                property real shown: 0

                x: modelData.x - 16 - Math.cos(modelData.a) * 4 * (1 - shown)
                y: modelData.y - 16 - Math.sin(modelData.a) * 4 * (1 - shown)
                width: 32
                height: 32
                opacity: shown
                color: Theme.surface
                border.width: 1
                border.color: lit ? Theme.text : Theme.borderStrong

                Component.onCompleted: arrive.start()

                SequentialAnimation {
                    id: arrive

                    PauseAnimation {
                        duration: Anim.itemStart + tile.index * Anim.stagger
                    }
                    NumberAnimation {
                        target: tile
                        property: "shown"
                        to: 1
                        duration: Anim.base
                        easing.type: Anim.easing
                    }
                }

                IconImage {
                    visible: tile.icon !== ""
                    anchors.centerIn: parent
                    implicitSize: 20
                    source: tile.icon
                }
                Text {
                    visible: tile.icon === ""
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: (tile.item?.cls ?? "?").replace(/^.*\./, "").slice(0, 3).toUpperCase()
                    font.family: Theme.fontMono
                    font.pixelSize: 8
                    font.weight: Font.Medium
                    font.letterSpacing: 0.5
                    color: Theme.muted
                }
                // the accent marker of the pick
                Rectangle {
                    visible: tile.lit
                    x: -1
                    y: -2
                    width: 14
                    height: 3
                    color: Theme.accent
                }
            }
        }

        // The pick's name, beside its tile, away from the pointer, on a strip of surface (it lands on any window).
        Rectangle {
            readonly property var e: box.picked
            readonly property var item: e?.item ?? null
            readonly property bool toRight: (e?.x ?? 0) >= box.anchor.x

            visible: e !== null
            x: toRight ? (e?.x ?? 0) + 22 : (e?.x ?? 0) - 22 - width
            y: (e?.y ?? 0) - height / 2
            width: name.implicitWidth + 14
            height: 20
            color: Theme.surface

            Text {
                id: name

                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: {
                    const item = parent.item;
                    if (!item)
                        return "";
                    const app = overlay.appName(item.cls);
                    // two windows of one app: their titles tell them apart
                    const twins = Sleeve.windows.filter(x => x.cls === item.cls).length > 1;
                    return twins && item.title !== "" ? app + "  " + (item.title.length > 40 ? item.title.slice(0, 39) + "…" : item.title) : app;
                }
                font.family: Theme.fontMono
                font.pixelSize: 10
                color: Theme.text
            }
        }

        // ---- the files' thread: straight down from the pointer (up near the bottom edge), newest first

        Rectangle {
            visible: Sleeve.files.length > 0
            x: box.anchor.x
            y: box.dir > 0 ? box.anchor.y : box.anchor.y - height
            width: 1
            height: box.threadLen * box.draw
            color: Sleeve.threadLit && overlay.openHere ? Theme.text : Theme.borderStrong

            Behavior on height {
                enabled: box.draw >= 1
                NumberAnimation { duration: Anim.base; easing.type: Anim.easing }
            }
        }

        // more further down: a few dots after the last tag
        Column {
            visible: Sleeve.offset + box.shownFiles < Sleeve.files.length
            x: box.anchor.x
            y: box.dir > 0 ? box.anchor.y + box.threadLen + 3 : box.anchor.y - box.threadLen - 3 - height
            spacing: 2
            opacity: box.draw

            Repeater {
                model: 4

                Rectangle {
                    width: 1
                    height: 2
                    color: Theme.borderStrong
                }
            }
        }

        // where the thread is: "1–5 of 8", or how many files (on a strip of surface, like the names)
        Rectangle {
            visible: Sleeve.files.length > 0
            x: box.side > 0 ? box.anchor.x + 8 : box.anchor.x - 8 - width
            y: box.dir > 0 ? box.anchor.y + box.threadLen + 2 : box.anchor.y - box.threadLen - 2 - height
            width: count.implicitWidth + 14
            height: 18
            opacity: box.draw
            color: Theme.surface

            Text {
                id: count

                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: {
                    const n = Sleeve.files.length;
                    if (n > Sleeve.maxShown)
                        return (Sleeve.offset + 1) + "–" + (Sleeve.offset + box.shownFiles) + " of " + n;
                    return n === 1 ? "1 file" : n + " files";
                }
                font.family: Theme.fontMono
                font.pixelSize: 10
                color: Theme.muted
            }
        }

        Repeater {
            model: box.live ? Sleeve.files : []

            Item {
                id: tag

                required property var modelData
                required property int index
                readonly property int k: index - Sleeve.offset
                readonly property bool inView: k >= 0 && k < Sleeve.maxShown
                // above the first shown: back in the pointer; past the last: down the thread, out of sight
                readonly property real slot: k < 0 ? -0.9 : k >= Sleeve.maxShown ? Sleeve.maxShown - 0.3 : k
                readonly property bool lit: overlay.openHere && Sleeve.pickedFile === modelData.id
                property real shown: 0

                x: box.side > 0 ? box.anchor.x - 13 : box.anchor.x + 14 - width
                y: box.anchor.y + box.dir * (Sleeve.threadLead + Sleeve.threadStep * slot + Sleeve.threadStep / 2 - 4 * (1 - shown)) - 13
                width: row.implicitWidth
                height: 26
                opacity: inView ? shown : 0

                Behavior on y {
                    enabled: tag.shown >= 1
                    NumberAnimation { duration: Anim.base; easing.type: Anim.easing }
                }
                Behavior on opacity {
                    enabled: tag.shown >= 1
                    NumberAnimation { duration: Anim.base }
                }

                Component.onCompleted: tagArrive.start()

                SequentialAnimation {
                    id: tagArrive

                    PauseAnimation {
                        duration: Anim.itemStart + Math.max(0, tag.k) * Anim.stagger
                    }
                    NumberAnimation {
                        target: tag
                        property: "shown"
                        to: 1
                        duration: Anim.base
                        easing.type: Anim.easing
                    }
                }

                // Hover picks it; drag it off the thread into any app; the middle button takes it off.
                MouseArea {
                    id: grab

                    property point at
                    property bool dragging: false

                    anchors.fill: parent
                    enabled: tag.inView && overlay.openHere && !Sleeve.dragOut
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onEntered: Sleeve.pickFile(tag.modelData.id)
                    onPressed: mouse => {
                        if (mouse.button === Qt.MiddleButton) {
                            Sleeve.removeFile(tag.modelData.id);
                            return;
                        }
                        at = Qt.point(mouse.x, mouse.y);
                        dragging = false;
                        // the picture that follows the pointer during the drag
                        square.grabToImage(result => dragger.grab = result);
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || dragging || Math.hypot(mouse.x - at.x, mouse.y - at.y) < 6)
                            return;
                        dragging = true;
                        overlay.dragOut(tag.modelData);
                    }
                }

                Row {
                    id: row

                    layoutDirection: box.side > 0 ? Qt.LeftToRight : Qt.RightToLeft
                    spacing: 6

                    Rectangle {
                        id: square

                        width: 26
                        height: 26
                        color: Theme.surface
                        border.width: 1
                        border.color: tag.lit ? Theme.text : Theme.borderStrong

                        IconImage {
                            anchors.centerIn: parent
                            implicitSize: 16
                            source: overlay.fileIcon(tag.modelData)
                            opacity: tag.modelData.gone ? 0.4 : 1
                        }
                        Rectangle {
                            visible: tag.lit
                            x: -1
                            y: -2
                            width: 14
                            height: 3
                            color: Theme.accent
                        }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: words.implicitWidth + 14
                        height: 20
                        color: Theme.surface

                        Row {
                            id: words

                            anchors.centerIn: parent
                            layoutDirection: Qt.LeftToRight
                            spacing: 8

                            Text {
                                textFormat: Text.PlainText
                                text: tag.modelData.name.length > 34 ? tag.modelData.name.slice(0, 33) + "…" : tag.modelData.name
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.strikeout: tag.modelData.gone
                                color: tag.modelData.gone ? Theme.muted : Theme.text
                            }
                            Text {
                                textFormat: Text.PlainText
                                text: overlay.sizeText(tag.modelData)
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: Theme.muted
                            }
                            Text {
                                visible: tag.modelData.link
                                textFormat: Text.PlainText
                                text: tag.modelData.gone ? "gone" : "link"
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: tag.modelData.gone ? Theme.muted : Theme.accent
                            }
                            Text {
                                visible: tag.lit
                                textFormat: Text.PlainText
                                text: "×"
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                color: cross.containsMouse ? Theme.error : Theme.muted

                                MouseArea {
                                    id: cross
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    onClicked: Sleeve.removeFile(tag.modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- dragging a file out: a normal drag, the line's surface lets go of the pointer meanwhile (Sleeve.dragOut)

    Item {
        id: dragger

        property var grab: null

        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
        Drag.hotSpot: Qt.point(13, 13)
        Drag.onDragFinished: Sleeve.dragOut = false
    }

    function dragOut(file) {
        Sleeve.startDragOut();
        dragger.Drag.mimeData = { "text/uri-list": Sleeve.urlOf(file) + "\r\n" };
        dragger.Drag.imageSource = dragger.grab?.url ?? "";
        dragger.Drag.active = true;
    }

    function sizeText(file) {
        if (file.pending)
            return "…";
        const b = file.bytes;
        if (b < 0)
            return "folder";
        const mb = 1024 * 1024;
        return b >= 1024 * mb ? (b / 1024 / mb).toFixed(1) + " GB" : b >= mb ? (b / mb).toFixed(1) + " MB" : Math.max(1, Math.round(b / 1024)) + " KB";
    }

    // The icon theme's picture for a kind of file, by its extension.
    function fileIcon(file) {
        if (file.bytes < 0)
            return Quickshell.iconPath("folder", true);
        const ext = file.name.includes(".") ? file.name.replace(/^.*\./, "").toLowerCase() : "";
        const kinds = [
            [["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "avif", "heic", "tif", "tiff"], "image-x-generic"],
            [["mp4", "mkv", "webm", "mov", "avi", "m4v"], "video-x-generic"],
            [["mp3", "flac", "ogg", "opus", "wav", "m4a"], "audio-x-generic"],
            [["pdf"], "application-pdf"],
            [["ods", "xlsx", "xls", "csv"], "x-office-spreadsheet"],
            [["odt", "docx", "doc", "rtf"], "x-office-document"],
            [["odp", "pptx", "ppt"], "x-office-presentation"],
            [["zip", "tar", "gz", "xz", "zst", "7z", "rar", "bz2"], "package-x-generic"],
            [["sh", "py", "js", "qml", "lua", "c", "cpp", "rs", "go"], "text-x-script"]
        ];
        const hit = kinds.find(k => k[0].includes(ext));
        return Quickshell.iconPath(hit ? hit[1] : "text-x-generic", true) || Quickshell.iconPath("text-x-generic", true);
    }

    // ---- catching a file: a thread drops from the pointer, its hook waits for the drop

    DropArea {
        anchors.fill: parent
        enabled: Sleeve.probeScreen === overlay.screenName || Sleeve.catchScreen !== ""
        onEntered: drag => {
            if (!Sleeve.dragEntered(overlay.screenName, drag.hasUrls))
                drag.accepted = false;
        }
        onExited: Sleeve.dragLeft(overlay.screenName)
        onDropped: drop => {
            if (Sleeve.catchScreen === "")
                return;
            drop.accept(Qt.CopyAction);
            Sleeve.dropped(overlay.screenName, drop.urls);
        }
    }

    Item {
        id: hook

        readonly property point tip: Qt.point(Sleeve.pointer.x - overlay.screen.x, Sleeve.pointer.y - overlay.screen.y)
        readonly property bool here: Sleeve.catchScreen !== "" && tip.x >= 0 && tip.y >= 0 && tip.x < overlay.width && tip.y < overlay.height
        property real len: 0

        anchors.fill: parent
        visible: len > 0

        onHereChanged: {
            if (here)
                hookDrop.restart();
            else
                len = 0;
        }

        NumberAnimation {
            id: hookDrop
            target: hook
            property: "len"
            from: 0
            to: 40
            duration: Anim.base
            easing.type: Anim.easing
        }

        Rectangle {
            x: hook.tip.x
            y: hook.tip.y
            width: 1
            height: hook.len
            color: Theme.text
        }
        // an open hook: a cup of three sides
        Item {
            x: hook.tip.x - 7
            y: hook.tip.y + hook.len
            width: 14
            height: 10
            opacity: hook.len >= 30 ? 1 : 0

            Rectangle { width: 1; height: parent.height; color: Theme.accent }
            Rectangle { x: parent.width - 1; width: 1; height: parent.height; color: Theme.accent }
            Rectangle { y: parent.height - 1; width: parent.width; height: 1; color: Theme.accent }
        }
    }

    // ------------------------------------------------------------------ away: into the pointer

    Item {
        id: away

        readonly property var f: overlay.flight?.kind === "away" ? overlay.flight : null
        property var rect: ({ x: 0, y: 0, w: 0, h: 0 })
        readonly property var dotRect: ({ x: rect.x + rect.w / 2 - 3, y: rect.y + rect.h / 2 - 3, w: 6, h: 6 })
        property real frameT: 0
        property real fillT: 0
        property real snapOpacity: 1
        property real run: 0
        property real lineOpacity: 1
        property bool waiting: false
        property bool running: false
        property var address: ""

        anchors.fill: parent
        visible: running

        // the pointer on this screen, live: the line ends where it is now, not where it was
        readonly property point tip: Qt.point(Sleeve.pointer.x - overlay.screen.x, Sleeve.pointer.y - overlay.screen.y)
        readonly property point centre: Qt.point(rect.x + rect.w / 2, rect.y + rect.h / 2)
        readonly property point dot: Qt.point(overlay.lerp(centre.x, tip.x, run), overlay.lerp(centre.y, tip.y, run))

        onFChanged: {
            if (!f || f.id === undefined || running)
                return;
            rect = f.rect;
            address = f.item.address;
            frameT = 0;
            fillT = 0;
            snapOpacity = 1;
            run = 0;
            lineOpacity = 1;
            running = true;
            waiting = true;
            captureLimit.restart();
        }

        Timer {
            id: drawn
            interval: 40
            onTriggered: away.go()
        }

        // The window's picture is up (or it is late): the real one leaves under it.
        function go() {
            if (!waiting)
                return;
            waiting = false;
            captureLimit.stop();
            drawn.stop();
            Sleeve.hideNow(f.id);
            seq.restart();
        }

        Timer {
            id: captureLimit
            interval: 250
            onTriggered: away.go()
        }

        // It collapses to its centre (the frame leads, the fill follows, the picture leaves first), then a point runs
        // along a line into the pointer.
        SequentialAnimation {
            id: seq

            ParallelAnimation {
                NumberAnimation {
                    target: away
                    property: "snapOpacity"
                    to: 0
                    duration: Anim.exitFade
                }
                SequentialAnimation {
                    PauseAnimation {
                        duration: Anim.closeLead
                    }
                    NumberAnimation {
                        target: away
                        property: "frameT"
                        to: 1
                        duration: Anim.d(220)
                        easing.type: Anim.easing
                    }
                }
                SequentialAnimation {
                    PauseAnimation {
                        duration: Anim.closeLead + Anim.fillLag
                    }
                    NumberAnimation {
                        target: away
                        property: "fillT"
                        to: 1
                        duration: Anim.d(220)
                        easing.type: Anim.easing
                    }
                }
            }
            NumberAnimation {
                target: away
                property: "run"
                to: 1
                duration: Anim.d(260)
                easing.type: Anim.easing
            }
            NumberAnimation {
                target: away
                property: "lineOpacity"
                to: 0
                duration: Anim.exitFade
            }
            ScriptAction {
                script: {
                    const id = away.f?.id;
                    away.running = false;
                    away.address = "";
                    if (id !== undefined)
                        Sleeve.landed(id);
                }
            }
        }

        // (only once the window has left: until then its picture alone covers it)
        Box {
            visible: !away.waiting && away.fillT < 1
            r: overlay.lerpRect(away.rect, away.dotRect, away.fillT)
            color: Theme.surface
        }
        ScreencopyView {
            id: snap

            x: away.rect.x
            y: away.rect.y
            width: away.rect.w
            height: away.rect.h
            // never quite 1: Qt then blends the picture, and a see-through window (a terminal) stays see-through over
            // what is under it instead of punching its alpha into the surface
            opacity: Math.min(away.snapOpacity, 0.999)
            visible: away.snapOpacity > 0
            captureSource: away.running && away.address !== "" ? overlay.toplevel(away.address) : null
            live: false
            // drawn a frame or two after it arrives: the window leaves once its picture is on the screen
            onHasContentChanged: if (hasContent) drawn.restart()
        }
        Box {
            visible: !away.waiting && away.frameT < 1
            r: {
                const q = overlay.lerpRect(away.rect, away.dotRect, away.frameT);
                return { x: q.x - 1, y: q.y - 1, w: q.w + 2, h: q.h + 2 };
            }
            color: "transparent"
            border.width: 1
            border.color: Theme.borderStrong
        }
        Ray {
            visible: away.frameT >= 1
            x1: away.centre.x
            y1: away.centre.y
            x2: away.dot.x
            y2: away.dot.y
            opacity: away.lineOpacity
            color: Theme.text
        }
        Rectangle {
            visible: away.frameT >= 1 && away.run < 1
            x: away.dot.x - 3
            y: away.dot.y - 3
            width: 6
            height: 6
            color: Theme.text
        }
    }

    // ------------------------------------------------------------------ back: out to its place

    Item {
        id: back

        readonly property var f: overlay.flight?.kind === "back" ? overlay.flight : null
        property var from: ({ x: 0, y: 0, w: 0, h: 0 })
        property var to: ({ x: 0, y: 0, w: 0, h: 0 })
        property real frameT: 0
        property real fillT: 0
        property real cover: 1
        property bool running: false

        anchors.fill: parent
        visible: running

        onFChanged: {
            if (!f || running)
                return;
            from = f.from;
            to = f.rect;
            frameT = 0;
            fillT = 0;
            cover = 1;
            running = true;
            grow.restart();
        }

        // The frame leads from the tile to the old place, the fill follows; the window is put there under it, and the
        // cover leaves once Hyprland has drawn it.
        SequentialAnimation {
            id: grow

            ParallelAnimation {
                NumberAnimation {
                    target: back
                    property: "frameT"
                    to: 1
                    duration: Anim.panel
                    easing.type: Anim.easing
                }
                SequentialAnimation {
                    PauseAnimation {
                        duration: Anim.fillLag
                    }
                    NumberAnimation {
                        target: back
                        property: "fillT"
                        to: 1
                        duration: Anim.panel
                        easing.type: Anim.easing
                    }
                }
            }
            ScriptAction {
                script: Sleeve.placeNow(back.f?.id)
            }
            PauseAnimation {
                duration: 80
            }
            NumberAnimation {
                target: back
                property: "cover"
                to: 0
                duration: Anim.exitFade
            }
            ScriptAction {
                script: {
                    const id = back.f?.id;
                    back.running = false;
                    if (id !== undefined)
                        Sleeve.landed(id);
                }
            }
        }

        Box {
            r: overlay.lerpRect(back.from, back.to, back.fillT)
            color: Theme.surface
            opacity: back.cover
        }
        Box {
            r: {
                const q = overlay.lerpRect(back.from, back.to, back.frameT);
                return { x: q.x - 1, y: q.y - 1, w: q.w + 2, h: q.h + 2 };
            }
            color: "transparent"
            border.width: 1
            border.color: Theme.borderStrong
            opacity: back.cover
        }
    }

    // ------------------------------------------------------------------ caught: the file climbs the thread

    Item {
        id: caught

        readonly property var f: overlay.flight?.kind === "caught" ? overlay.flight : null
        readonly property point tip: Qt.point(Sleeve.pointer.x - overlay.screen.x, Sleeve.pointer.y - overlay.screen.y)
        property real climb: 0
        property real fade: 1
        property bool running: false
        property var file: ({ name: "", bytes: 0 })

        anchors.fill: parent
        visible: running

        onFChanged: {
            if (!f || running)
                return;
            file = { name: f.name, bytes: 0 };
            climb = 0;
            fade = 1;
            running = true;
            climbing.restart();
        }

        // From the hook up the thread into the pointer; the thread shortens behind it.
        SequentialAnimation {
            id: climbing

            NumberAnimation {
                target: caught
                property: "climb"
                to: 1
                duration: Anim.d(260)
                easing.type: Anim.easing
            }
            NumberAnimation {
                target: caught
                property: "fade"
                to: 0
                duration: Anim.exitFade
            }
            ScriptAction {
                script: {
                    const id = caught.f?.id;
                    caught.running = false;
                    if (id !== undefined)
                        Sleeve.landed(id);
                }
            }
        }

        readonly property real tagY: tip.y + 42 * (1 - climb)

        Rectangle {
            x: caught.tip.x
            y: caught.tip.y
            width: 1
            height: Math.max(0, caught.tagY - caught.tip.y)
            color: Theme.text
            opacity: caught.fade
        }
        Rectangle {
            x: caught.tip.x - 13
            y: caught.tagY
            width: 26
            height: 26
            color: Theme.surface
            border.width: 1
            border.color: Theme.accent
            opacity: caught.fade

            IconImage {
                anchors.centerIn: parent
                implicitSize: 16
                source: overlay.fileIcon(caught.file)
            }
        }
        // how many came, when several
        Text {
            visible: (caught.f?.count ?? 1) > 1
            x: caught.tip.x + 18
            y: caught.tagY + 6
            opacity: caught.fade
            textFormat: Text.PlainText
            text: "+" + ((caught.f?.count ?? 1) - 1)
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.muted
        }
    }

    // ------------------------------------------------------------------ nothing put away (or a word near the pointer)

    Rectangle {
        id: empty

        readonly property var f: overlay.flight?.kind === "empty" ? overlay.flight : null
        property point at: Qt.point(0, 0)

        visible: opacity > 0
        opacity: 0
        x: at.x + 14
        y: at.y + 18
        width: emptyText.implicitWidth + 14
        height: 20
        color: Theme.surface

        Text {
            id: emptyText

            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: empty.f?.text ?? "nothing put away"
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.muted
        }

        onFChanged: {
            if (!f)
                return;
            at = f.at;
            say.restart();
        }

        SequentialAnimation {
            id: say

            NumberAnimation {
                target: empty
                property: "opacity"
                from: 0
                to: 1
                duration: Anim.base
                easing.type: Anim.easing
            }
            PauseAnimation {
                duration: 700
            }
            NumberAnimation {
                target: empty
                property: "opacity"
                to: 0
                duration: Anim.exitFade
            }
            ScriptAction {
                script: Sleeve.landed(empty.f?.id)
            }
        }
    }
}
