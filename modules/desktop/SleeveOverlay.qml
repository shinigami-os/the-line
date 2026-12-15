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

    Item {
        id: box

        property var entries: []
        property point anchor
        property real draw: 0
        readonly property var picked: overlay.openHere && Sleeve.selected >= 0 ? entries[Sleeve.selected] ?? null : null

        anchors.fill: parent
        visible: entries.length > 0

        Connections {
            target: overlay

            function onOpenHereChanged() {
                if (overlay.openHere) {
                    closing.stop();
                    box.entries = Sleeve.entries;
                    box.anchor = Sleeve.anchor;
                    box.opacity = 1;
                    box.draw = 0;
                    opening.restart();
                } else if (box.entries.length > 0) {
                    opening.stop();
                    closing.restart();
                }
            }
        }

        // The lines draw themselves out of the pointer; the tiles arrive after them, one after the other.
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
            onFinished: box.entries = []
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
                readonly property var item: Sleeve.items[modelData.index] ?? null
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
            readonly property var item: e ? Sleeve.items[e.index] ?? null : null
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
                    const twins = Sleeve.items.filter(x => x.cls === item.cls).length > 1;
                    return twins && item.title !== "" ? app + "  " + (item.title.length > 40 ? item.title.slice(0, 39) + "…" : item.title) : app;
                }
                font.family: Theme.fontMono
                font.pixelSize: 10
                color: Theme.text
            }
        }
    }

    // The open container holds the pointer on this screen: its moves pick, a click on a tile brings that window back,
    // anywhere else closes.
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

    // ------------------------------------------------------------------ nothing put away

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
            text: "nothing put away"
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
