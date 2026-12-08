import QtQuick
import TheLine.Ui
import qs.services

// While the wallpaper picker is open on this screen, the wallpaper under its marker covers the screen behind the
// line and the tiles, so it is seen with the shell on it before it is set. Each picture fades in over the last (two
// layers: the new one on top, the last one under it until then); a video shows its still frame, an add-on's wallpaper
// runs live under them (the add-on counts this screen as showing it meanwhile). A moment's wait while the strip slides,
// so a held arrow key doesn't decode every picture on the way.
Item {
    id: preview

    property string screenName
    property bool open: false
    property string path: ""
    property string shown: ""   // the path the layers show, once the strip has settled on it
    readonly property string addonShown: open ? Config.addonOf(shown) : ""
    readonly property var addon: addonShown !== "" ? Addons.wallpaper(addonShown) : null

    // the add-on counts this screen as showing its wallpaper while the preview shows it
    readonly property string previewing: addon ? addonShown : ""
    onPreviewingChanged: Addons.preview(screenName, previewing)
    Component.onDestruction: Addons.preview(screenName, "")

    property bool frontA: true

    visible: open || a.opacity > 0 || b.opacity > 0

    function sourceOf(p) {
        if (p === "")
            return "";
        if (Config.wallpaperKind(p) === "video")
            return Frames.have[p] ? "file://" + Frames.of(p) : "";
        return "file://" + p;
    }

    // faded out: let go of the two screen-sized textures
    onVisibleChanged: {
        if (!visible) {
            settle.stop();
            a.source = "";
            b.source = "";
        }
    }

    onPathChanged: settle.restart()
    onOpenChanged: {
        if (open) {
            // the last picture shown, from the time before, must not come back for a frame
            settle.stop();
            a.source = "";
            b.source = "";
            show();
        }
    }

    Timer {
        id: settle
        interval: Anim.d(140)
        onTriggered: preview.show()
    }

    function show() {
        shown = path;
        // an add-on's: both pictures go, the live one under them shows
        if (Config.wallpaperKind(path) === "addon") {
            a.source = "";
            b.source = "";
            return;
        }
        const src = sourceOf(path);
        const front = frontA ? a : b;
        if (front.source.toString() === src && front.opacity > 0)
            return;
        const back = frontA ? b : a;
        back.source = src;
        frontA = !frontA;
    }

    // an add-on's wallpaper: under the two layers, which fade out over it
    Loader {
        anchors.fill: parent
        z: -1
        sourceComponent: preview.addon
        onLoaded: {
            item.shell = Addons.api;
            item.screenName = preview.screenName;
        }
    }

    Image {
        id: a
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        sourceSize.width: preview.width
        sourceSize.height: preview.height
        z: preview.frontA ? 1 : 0
        // hidden once the picture over it is fully in: no second full-screen layer drawn under it
        visible: opacity > 0 && (preview.frontA || b.opacity < 1)
        opacity: preview.open && status === Image.Ready ? 1 : 0

        Behavior on opacity {
            NumberAnimation { duration: Anim.panel; easing.type: Anim.easing }
        }
    }
    Image {
        id: b
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        sourceSize.width: preview.width
        sourceSize.height: preview.height
        z: preview.frontA ? 0 : 1
        visible: opacity > 0 && (!preview.frontA || a.opacity < 1)
        opacity: preview.open && status === Image.Ready ? 1 : 0

        Behavior on opacity {
            NumberAnimation { duration: Anim.panel; easing.type: Anim.easing }
        }
    }
}
