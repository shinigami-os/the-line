import QtQuick
import TheLine.Ui
import QtQuick.Effects
import qs.services

// Behind the lock: the screen's wallpaper (a video's still frame, an add-on's still form), softened and dimmed. The
// unlock curtain draws the same one, so the handover from the lock to the desktop doesn't show a seam.
Item {
    id: backdrop

    required property string screenName

    readonly property var addon: Config.wallpaperKind(Config.wallpaperFor(screenName)) === "addon"
        ? Addons.wallpaper(Config.addonOf(Config.wallpaperFor(screenName))) : null
    readonly property string path: addon ? "" : Config.pictureFor(screenName)

    Rectangle {
        anchors.fill: parent
        color: Theme.bg
    }

    Image {
        id: picture
        anchors.fill: parent
        visible: false
        source: backdrop.path === "" ? "" : Config.wallpaperKind(backdrop.path) === "video"
            ? (Frames.have[backdrop.path] ? "file://" + Frames.of(backdrop.path) : "") : "file://" + backdrop.path
        sourceSize.width: Math.round(backdrop.width / 2)
        sourceSize.height: Math.round(backdrop.height / 2)
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: true
    }

    Loader {
        id: still
        anchors.fill: parent
        visible: false
        sourceComponent: backdrop.addon
        onLoaded: {
            item.shell = Addons.api;
            item.screenName = backdrop.screenName;
            item.still = true;
        }
    }

    MultiEffect {
        anchors.fill: parent
        source: backdrop.addon ? still : picture
        visible: backdrop.addon ? still.status === Loader.Ready : picture.status === Image.Ready
        blurEnabled: true
        blurMax: 28
        blur: 1
        saturation: -0.1
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.45
    }
}
