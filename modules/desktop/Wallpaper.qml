import QtQuick
import TheLine.Ui
import QtMultimedia
import Quickshell
import Quickshell.Wayland
import qs.services

// The wallpaper of one screen, on the background layer: a picture, an animated GIF, a video (mp4, webm, mkv,
// mov; looped, without sound, decoded by Qt's ffmpeg), or an add-on's (services/Addons.qml; its picture from before
// when the add-on is gone). Black while it loads, or if there is none.
// It fades in slowly at login; `ready` tells the line when it has, so the shell's intro starts after it.
// `paused` stills an animated one (a fullscreen window over it, or on battery). An add-on's gets `covered` (a fullscreen
// window over it) and handles the lock and the battery itself.
PanelWindow {
    id: win

    property bool paused: false
    property bool covered: false
    readonly property string screenName: screen?.name ?? ""
    readonly property var addon: Config.wallpaperKind(Config.wallpaperFor(screenName)) === "addon"
        ? Addons.wallpaper(Config.addonOf(Config.wallpaperFor(screenName))) : null
    readonly property string path: addon ? "" : Config.pictureFor(screenName)
    readonly property string kind: Config.wallpaperKind(path)
    readonly property bool ready: loader.item?.ready ?? false

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    color: Theme.bg
    // A click on the bare desktop gives the desktop the keyboard: Hyprland otherwise keeps it on the last window, still
    // shown on another screen, while the line says "Desktop". So the wallpaper takes every click that reaches it (where no
    // window and no tile is) and the keyboard on demand; an add-on's wallpaper may use the clicks (Rinne draws with them).
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "the-line-wallpaper"

    // While this wallpaper has the keyboard, the desktop does (Hyprland still names the last window as the active one,
    // and says nothing when a surface like this one takes the keys): the line asks here (UiState.desktopKeys).
    Item {
        readonly property bool keys: Window.active
        onKeysChanged: UiState.setDesktopKeys(win.screen?.name ?? "", keys)
        Component.onDestruction: UiState.setDesktopKeys(win.screen?.name ?? "", false)
    }

    Loader {
        id: loader
        anchors.fill: parent
        sourceComponent: win.addon ?? (win.kind === "video" ? video : win.kind === "gif" ? gif : still)
        onLoaded: {
            if (!win.addon)
                return;
            item.shell = Addons.api;
            item.screenName = Qt.binding(() => win.screenName);
            item.paused = Qt.binding(() => win.covered);
        }
    }

    Component {
        id: still

        Image {
            readonly property bool ready: status === Image.Error || (status === Image.Ready && opacity === 1)

            source: win.path !== "" ? "file://" + win.path : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize.width: width
            sourceSize.height: height
            opacity: status === Image.Ready ? 1 : 0

            Behavior on opacity {
                NumberAnimation { duration: Anim.d(600) }
            }
        }
    }

    Component {
        id: gif

        AnimatedImage {
            readonly property bool ready: status === AnimatedImage.Error || (status === AnimatedImage.Ready && opacity === 1)

            source: "file://" + win.path
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            paused: win.paused
            opacity: status === AnimatedImage.Ready ? 1 : 0

            Behavior on opacity {
                NumberAnimation { duration: Anim.d(600) }
            }
        }
    }

    // No AudioOutput: the player opens no sound stream at all.
    Component {
        id: video

        Item {
            property bool framed: false
            readonly property bool loaded: player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia
                || player.mediaStatus === MediaPlayer.BufferingMedia || player.mediaStatus === MediaPlayer.EndOfMedia
            readonly property bool ready: player.error !== MediaPlayer.NoError || (loaded && out.opacity === 1)

            MediaPlayer {
                id: player
                source: "file://" + win.path
                loops: MediaPlayer.Infinite
                videoOutput: out
                onMediaStatusChanged: if (mediaStatus === MediaPlayer.LoadedMedia) play()
                onErrorOccurred: (error, message) => console.warn("wallpaper:", message)
            }

            // paused from the start (on battery): play up to the first frame, or there is nothing to hold
            Connections {
                target: out.videoSink
                enabled: !framed || win.paused

                function onVideoFrameChanged() {
                    framed = true;
                    if (win.paused)
                        player.pause();
                }
            }

            Connections {
                target: win

                function onPausedChanged() {
                    if (win.paused)
                        player.pause();
                    else
                        player.play();
                }
            }

            VideoOutput {
                id: out
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
                opacity: parent.loaded ? 1 : 0

                Behavior on opacity {
                    NumberAnimation { duration: Anim.d(600) }
                }
            }
        }
    }
}
