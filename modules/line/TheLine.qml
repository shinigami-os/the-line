import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.modules.desktop
import qs.modules.lock
import qs.modules.welcome
import qs.modules.tiles
import qs.services

// One screen: the strut that keeps windows below the tiles, and the surface that holds the line and the tiles.
Scope {
    id: root

    required property ShellScreen modelData

    readonly property string screenName: modelData.name
    readonly property bool panelHere: UiState.openScreen === screenName && UiState.openPanel !== ""
    // A panel open on any screen: a click on this one closes it too.
    readonly property bool panelAnywhere: UiState.openPanel !== ""
    readonly property bool bluetoothHere: BluetoothAsk.active && BluetoothAsk.screen === screenName
    // A dialog from the line (polkit) is open on this screen: it takes the keyboard and every click.
    readonly property bool dialogHere: (Polkit.active && Polkit.screen === screenName) || bluetoothHere || UiState.sheetScreen === screenName
        || UiState.powerScreen === screenName || UiState.clipScreen === screenName || UiState.emojiScreen === screenName
        || UiState.appsScreen === screenName || UiState.wallScreen === screenName
    // The welcome story: on every screen it runs on (all of them on a first login), and on its own screen the story
    // itself is told (Welcome).
    readonly property bool storyHere: Welcome.active && (Welcome.scope === "all" || Welcome.screen === screenName)
    readonly property bool storyScreen: Welcome.active && Welcome.screen === screenName
    // Sleeve (services/Sleeve.qml): its container open here, or a window going into it or coming back on this screen.
    readonly property bool sleeveHere: Sleeve.openScreen === screenName
    readonly property bool sleeveMoving: (Sleeve.flight?.screen ?? "") === screenName
    // It takes the pointer: open here (not while a file is dragged out of it: the drop must reach the window below), a
    // key press looking for a drag on this screen, or a file being caught (every screen, so it can be dropped anywhere).
    readonly property bool sleeveInput: (sleeveHere && !Sleeve.dragOut) || Sleeve.probeScreen === screenName || Sleeve.catchScreen !== ""
    // This screen's surface wants the keyboard (a panel or a dialog open here, the story, or Sleeve opened by a tap:
    // held open, the key's own release closes it).
    readonly property bool keysHere: panelHere || dialogHere || storyScreen || (sleeveHere && Sleeve.mode === "tap")
    // An add-on's overlay here (Rinne's editor) takes every click of the screen, or the keyboard too (through the shell's
    // one grab over all such screens, not this screen's own).
    readonly property bool overlayInput: {
        overlays.count;
        for (let i = 0; i < overlays.count; ++i)
            if (overlays.itemAt(i)?.item?.wantsInput ?? false)
                return true;
        return false;
    }
    readonly property bool overlayKeys: {
        overlays.count;
        for (let i = 0; i < overlays.count; ++i)
            if (overlays.itemAt(i)?.item?.wantsKeys ?? false)
                return true;
        return false;
    }
    onOverlayKeysChanged: Addons.wantKeys(screenName, win, overlayKeys)

    // A fullscreen window on this screen's workspace. Going fullscreen runs in stages, one after the other:
    //   1. the music part leaves the workspace tile,  2. the three tiles fold up into the line,
    //   3. the line withdraws into the screen edges.
    // Leaving fullscreen runs them backwards. `stage` is where the screen is now (0 = everything shown).
    // The shell also starts hidden (stage 3) and plays the way back in as its intro, once the wallpaper is up.
    // Only a real fullscreen (mode 2): Hyprland also counts a maximized window (mode 1) as "fullscreen", and Electron
    // apps leave F11 maximized; a maximized window fits under the line, so the line stays.
    readonly property bool fullscreen: {
        const ws = Hyprland.monitorFor(modelData)?.activeWorkspace;
        if (!ws?.hasFullscreen)
            return false;
        return ws.toplevels.values.some(t => (t.lastIpcObject?.fullscreen ?? 2) === 2);
    }
    readonly property int lineDraw: Math.round(Anim.panel * 1.6)
    property int stage: 3
    property bool introDone: false
    // Where the stages head: 3 (withdrawn) in fullscreen and before the intro, 2 (the tiles folded into the line) while
    // the music visualiser plays on it, 0 otherwise. Two ways to get the tiles back meanwhile:
    //   edgePeek  fullscreen: the pointer pushed against the top edge for 400 ms, until it leaves the tiles' band
    //             (read from Pointer: over a fullscreen window the surface gets clicks but no pointer motion)
    //   reveal    visualiser: the pointer over the tiles' band
    property bool edgePeek: false
    property bool reveal: false
    // The story drives the screens it runs on: the story screen follows its beats, the others stay out until the finale.
    readonly property int target: storyHere ? (storyScreen || Welcome.finale ? Welcome.stage : 3)
        : !introDone || (fullscreen && !edgePeek) ? 3
        : Lock.locked || UiState.unlocking ? 2
        : Visualiser.on && !edgePeek && !reveal && !panelHere ? 2 : 0

    // React to `target` itself: a handler on what it reads can run before it has caught up.
    onTargetChanged: scheduleStage()


    // A wallpaper that never becomes ready (a video that stalls, a file that can't be read) must not hold the line and the
    // welcome cover back for ever: after a few seconds the screen goes on without it.
    property bool wallpaperLate: false
    Timer {
        running: !root.wallpaperLate
        interval: 4000
        onTriggered: root.wallpaperLate = true
    }

    // Intro: a moment after this screen's wallpaper is shown (or right away without one).
    Timer {
        id: introTimer
        interval: 700
        running: !root.introDone && !Welcome.holdWallpaper && (Config.wallpaperFor(root.screenName) === "" || (wallpaper.item?.ready ?? false) || root.wallpaperLate)
        onTriggered: root.introDone = true
    }

    // The story's finale is this screen's intro: the line and the tiles are already coming back, don't play it twice.
    Connections {
        target: Welcome

        function onFinaleChanged() {
            if (Welcome.finale && root.storyHere)
                root.introDone = true;
        }
    }

    // While the line is withdrawn, a notification or a level change draws it back for the event (peek).
    readonly property bool lineEvent: (LineState.pulseActive && LineState.pulseOn(screenName)) || LineState.gaugeKind !== ""
    readonly property bool peek: stage >= 3 && (lineEvent || peekLinger.running)

    // How long the current stage's animation needs before the next one starts.
    function stageDelay() {
        if (stage < target)
            return [0, Media.active ? Anim.closeLead + Anim.panel : 0, Anim.closeLead + Anim.panel][stage];
        return [0, Anim.panel + Anim.fillLag, root.lineDraw, 0][stage];
    }

    function scheduleStage() {
        if (stage !== target) {
            stageTimer.interval = Math.max(1, stageDelay());
            stageTimer.restart();
        } else {
            stageTimer.stop();
        }
    }

    onFullscreenChanged: {
        if (fullscreen && UiState.openScreen === screenName)
            UiState.close();
        edgePeek = false;
    }

    readonly property bool pointerHere: Pointer.x >= modelData.x && Pointer.x < modelData.x + modelData.width
        && Pointer.y >= modelData.y && Pointer.y < modelData.y + modelData.height
    readonly property bool pointerAtEdge: pointerHere && Pointer.y - modelData.y < 2
    readonly property bool pointerInBand: pointerHere && Pointer.y - modelData.y < edgeY + 10 + Theme.tileHeight + 16

    // A TV or a projector that cuts off the picture's edges (Settings > Displays > Hidden edges): the line, the tiles and
    // the dialogs keep that far in; Hyprland keeps the windows inside too (session/hyprland.lua). Each change shows the
    // frame for a few seconds, to raise it until the frame shows whole.
    readonly property real edgePct: Config.edgesOf(screenName)
    readonly property int edgeX: Math.round(modelData.width * edgePct / 100)
    readonly property int edgeY: Math.round(modelData.height * edgePct / 100)
    property bool edgesReady: false   // not for the value read at start
    onEdgePctChanged: if (edgesReady) edgeFrame.restart()
    Timer {
        interval: 3000
        running: true
        onTriggered: root.edgesReady = true
    }
    Timer {
        id: edgeFrame
        interval: 5000
    }

    Timer {
        id: edgeHold
        interval: 400
        running: root.fullscreen && !root.edgePeek && root.pointerAtEdge
        onTriggered: root.edgePeek = true
    }
    // The pointer is in the tiles' band. A click in it takes the hover away until the pointer moves again (Qt), so
    // the band also counts as held for a moment after a press: clicking play and keeping still doesn't fold the tiles.
    readonly property bool inBand: bandHover.hovered || bandPress.active || clickHold.running

    // The peek ends once the pointer has left the band a moment (not while a panel opened from it is open).
    Timer {
        interval: 500
        running: root.edgePeek && !root.inBand && !root.pointerInBand && !root.panelHere
        onTriggered: root.edgePeek = false
    }
    Timer {
        interval: root.reveal ? 500 : 120
        running: Visualiser.on && root.reveal !== root.inBand
        onTriggered: root.reveal = root.inBand
    }
    Timer {
        id: clickHold
        interval: 3000
    }
    onStageChanged: {
        scheduleStage();
        LineState.setWithdrawn(screenName, stage >= 3);
    }
    // (a screen unplugged while its line was withdrawn: its name would delay every pulse by a moment, for ever)
    Component.onDestruction: {
        LineState.setWithdrawn(screenName, false);
        Addons.wantKeys(screenName, win, false);
    }
    onLineEventChanged: if (!lineEvent && stage >= 3) peekLinger.restart()

    Timer {
        id: stageTimer
        onTriggered: root.stage += root.stage < root.target ? 1 : -1
    }

    // Keeps the line out a moment after the event, so the gauge fades before the line withdraws.
    Timer {
        id: peekLinger
        interval: Anim.base
    }

    // No window on this screen's workspace: Kira's voice shows.
    readonly property bool desktopEmpty: (Hyprland.monitorFor(modelData)?.activeWorkspace?.toplevels?.values?.length ?? 1) === 0

    readonly property int workspace: {
        const ws = Hyprland.monitorFor(modelData)?.activeWorkspace?.id ?? 1;
        return ws;
    }

    Loader {
        id: wallpaper
        active: Config.wallpaperFor(root.screenName) !== "" && !Welcome.holdWallpaper
        sourceComponent: Wallpaper {
            screen: root.modelData
            paused: root.fullscreen || Lock.locked || (Config.wallpaperStillOnBattery && UPower.onBattery)
            covered: root.fullscreen
        }
    }

    Freeze {
        screen: root.modelData
    }

    // Kira's voice on an empty workspace, behind the windows. It steps aside while a one-off line plays here.
    DesktopVoice {
        screen: root.modelData
        active: Config.kiraVoice && root.desktopEmpty && root.stage < 3 && !root.fullscreen && !(Voice.eventActive && Voice.eventScreen === root.screenName)
    }

    // Reserves the top of the screen (line at 10 + tile height) so tiled windows start under the tiles.
    PanelWindow {
        screen: root.modelData
        anchors {
            top: true
            left: true
            right: true
        }
        implicitHeight: 1
        exclusiveZone: 10 + Theme.tileHeight
        color: "transparent"
        mask: Region {}
        WlrLayershell.namespace: "the-line-strut"
    }

    // Fullscreen (or before the intro) and nothing to show: the surface isn't there. A transparent surface across a fullscreen
    // film or game still costs a blend on every frame, keeps the compositor from putting the window straight on the screen,
    // and its tiles went on changing a second at a time underneath. It comes back, mapped, as soon as the line is wanted:
    // a peek, a pulse or a gauge (these start a moment late meanwhile, see LineState.lead), a dialog, a flash, keep awake
    // (an idle inhibitor needs a surface), the story, the lock.
    readonly property bool needed: stage < 3 || target < 3 || peek || lineEvent || keysHere || storyHere || overlayInput || overlayKeys
        || sleeveHere || sleeveMoving || sleeveInput
        || Power.keepAwake || LineState.flashOn || LineState.alertName !== "" || edgeFrame.running

    PanelWindow {
        id: win

        visible: root.needed
        screen: root.modelData
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "the-line"
        // Hyprland draws fullscreen windows over the top layer, so the line moves to the overlay layer meanwhile.
        WlrLayershell.layer: root.fullscreen || root.stage > 0 || UiState.unlocking || root.storyHere ? WlrLayer.Overlay : WlrLayer.Top
        // The keyboard of a panel or a dialog comes from the focus grab below, not from an exclusive layer: Hyprland
        // hands the window that had it back by itself when the grab ends, without moving the pointer or picking
        // another window. Only the welcome story takes the keyboard for good (Hyprland sends the keys to the
        // pointer's screen: every story screen takes it).
        WlrLayershell.keyboardFocus: root.storyHere ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // Same as the launcher and the overview of Sleex: while a panel or a dialog is open here, the surface holds the
        // keyboard and the clicks; a click anywhere else (another screen) ends it, and closes the panel.
        // A click elsewhere ends the grab: a panel closes, and so does a dialog (it would be left without a keyboard, and
        // without Esc). The password dialog (polkit) and the Bluetooth one must stay: they take the grab again, by turning
        // `active` off and on (the grab is over, but `active` is still true, so nothing else would ever ask for it again).
        HyprlandFocusGrab {
            windows: [win]
            active: root.keysHere && !root.storyHere && !regrab.running
            onCleared: {
                if (root.sleeveHere)
                    Sleeve.close();
                else if (root.panelHere)
                    UiState.close();
                else if ((Polkit.active && Polkit.screen === root.screenName) || root.bluetoothHere)
                    regrab.start();
                else if (root.dialogHere)
                    UiState.closeDialogs(root.screenName);
            }
        }
        Timer {
            id: regrab
            interval: 80
        }

        IdleInhibitor {
            window: win
            enabled: Power.keepAwake
        }

        // Input only where something is: the tiles, or the whole surface while a panel is open on any screen
        // (so a click outside closes it without reaching the window below). While peeking or visualising, the
        // tiles' whole band (to know when the pointer leaves it).
        mask: root.panelAnywhere || root.dialogHere || root.storyHere || root.overlayInput || root.sleeveInput ? fullMask
            : root.edgePeek || (Visualiser.on && !root.fullscreen) ? bandMask
            : root.stage > 0 ? noMask : tilesMask
        // A new input region reaches Hyprland with the next frame: on a still screen there may be none for a long
        // while, so one is drawn.
        onMaskChanged: nudge.opacity = nudge.opacity > 0 ? 0 : 0.01

        Region {
            id: fullMask
            item: content
        }
        Region {
            id: noMask
        }
        Region {
            id: bandMask
            item: band
        }
        Region {
            id: tilesMask
            regions: [
                Region { item: workspaceTile },
                Region { item: clockTile },
                Region { item: statusTile }
            ]
        }

        Rectangle {
            id: nudge
            width: 1
            height: 1
            color: "black"
            opacity: 0
        }

        Item {
            id: content
            anchors.fill: parent
            focus: true

            // Black, for the welcome story: under the line and tiles on the story screen, over everything elsewhere.
            WelcomeCover {
                anchors.fill: parent
                z: root.storyScreen || Welcome.finale ? -1 : 1000
                visible: root.storyHere || opacity > 0
                lifted: !Welcome.checking && (!Welcome.active || (Welcome.finale && (Config.wallpaperFor(root.screenName) === "" || (wallpaper.item?.ready ?? false) || root.wallpaperLate)))
            }

            // (a specific handler runs before the generic one below and would swallow Esc: the story gets it first)
            Keys.onEscapePressed: event => {
                if (root.storyHere)
                    Welcome.key(event);
                else if (root.sleeveHere)
                    Sleeve.close();
                else
                    UiState.close();
            }
            // Keys typed while the launcher's screen is still taking the keyboard land here: they go on to it.
            Keys.onPressed: event => {
                // the story takes every key, on whichever screen the keyboard is (it follows the pointer)
                if (root.storyHere) {
                    Welcome.key(event);
                    event.accepted = true;
                    return;
                }
                if (root.sleeveHere) {
                    event.accepted = Sleeve.key(event);
                    return;
                }
                if (!root.panelHere && UiState.openPanel === "tl" && event.text !== "" && event.text.charCodeAt(0) >= 32)
                    UiState.launcherQuery += event.text;
            }

            // The story's keys. Something else can hold the keyboard focus (the launcher's field, when the story was
            // started from it), so while the story runs this item takes it back whenever it is lost.
            Item {
                id: storyKeys

                Keys.onEscapePressed: event => Welcome.key(event)
                Keys.onPressed: event => {
                    Welcome.key(event);
                    event.accepted = true;
                }

                Timer {
                    interval: 250
                    repeat: true
                    running: root.storyHere
                    triggeredOnStart: true
                    onTriggered: if (!storyKeys.activeFocus) storyKeys.forceActiveFocus()
                }
            }
            Connections {
                target: root

                function onStoryHereChanged() {
                    if (!root.storyHere)
                        content.forceActiveFocus();
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.panelAnywhere
                onClicked: UiState.close()
            }

            // The wallpaper picker's preview: behind the line and the tiles.
            WallpaperPreview {
                anchors.fill: parent
                screenName: root.screenName
                open: wallStrip.item?.open ?? false
                path: wallStrip.item?.picked ?? ""
            }

            // Add-ons' overlays (services/Addons.qml): over the wallpaper's preview, under the tiles.
            Repeater {
                id: overlays
                model: Addons.overlays

                Loader {
                    required property var modelData
                    anchors.fill: parent
                    sourceComponent: Addons.component(modelData.id, "overlay")
                    onLoaded: {
                        item.shell = Addons.api;
                        item.screenName = root.screenName;
                    }
                }
            }

            // Kira's voice on top of the windows, for one-off lines (power plugged / unplugged).
            KiraVoice {
                x: 16
                y: parent.height - 22 - height
                text: Voice.eventText
                decode: Voice.eventDecode
                shown: Voice.eventActive && Voice.eventScreen === root.screenName && root.stage < 3 && !root.fullscreen
            }

            // What the screen really shows (all of it, unless its edges are hidden)
            Item {
                id: safe
                anchors.fill: parent
                anchors.leftMargin: root.edgeX
                anchors.rightMargin: root.edgeX
                anchors.topMargin: root.edgeY
                anchors.bottomMargin: root.edgeY
            }

            // The three tiles. In fullscreen they fold up into the line (stage 2).
            Item {
                id: tiles

                anchors.fill: safe
                enabled: root.stage === 0

                WorkspaceTile {
                    id: workspaceTile
                    screenName: root.screenName
                    workspace: root.workspace
                    musicHidden: root.stage >= 1
                    collapsed: root.stage >= 2 || (root.storyHere && !Welcome.shown.left)
                }

                ClockTile {
                    id: clockTile
                    screenName: root.screenName
                    fullscreen: root.fullscreen
                    collapsed: root.stage >= 2 || (root.storyHere && !Welcome.shown.center)
                }

                StatusTile {
                    id: statusTile
                    screenName: root.screenName
                    collapsed: root.stage >= 2 || (root.storyHere && !Welcome.shown.right)
                }
            }

            ResizeRing {
                anchors.fill: parent
                screen: root.modelData
            }

            Line {
                // on the screens the story doesn't tell itself on, nothing of it may show (the pulse, the gauge)
                visible: !(root.storyHere && !root.storyScreen && !Welcome.finale)
                anchors.fill: safe
                screenName: root.screenName
                quietDesktop: root.desktopEmpty
                workspace: root.workspace
                musicShown: root.stage < 1
                markerShown: root.stage < 2 && (!root.storyHere || Welcome.shown.marker)
                tileShown: root.stage < 2 && (!root.storyHere || Welcome.shown.center)
                spectrumShown: root.stage === 2
                reach: root.stage >= 3 && !root.peek ? 0 : 1

                Behavior on reach {
                    NumberAnimation { duration: root.lineDraw; easing.type: Anim.easing }
                }
            }


            SleeveOverlay {
                anchors.fill: parent
                screen: root.modelData
            }

            OnFirstUse {
                id: sheetPart
                anchors.fill: safe
                wanted: UiState.sheetScreen === root.screenName
                sourceComponent: CheatSheet {
                    screenName: root.screenName
                    open: sheetPart.open
                }
            }

            OnFirstUse {
                id: powerPart
                anchors.fill: safe
                wanted: UiState.powerScreen === root.screenName
                sourceComponent: PowerMenu {
                    screenName: root.screenName
                    open: powerPart.open
                }
            }

            OnFirstUse {
                id: clipPart
                anchors.fill: safe
                wanted: UiState.clipScreen === root.screenName
                sourceComponent: ClipboardDialog {
                    screenName: root.screenName
                    open: clipPart.open
                }
            }

            OnFirstUse {
                id: emojiPart
                anchors.fill: safe
                wanted: UiState.emojiScreen === root.screenName
                sourceComponent: EmojiDialog {
                    screenName: root.screenName
                    open: emojiPart.open
                }
            }

            OnFirstUse {
                id: appsPart
                anchors.fill: safe
                wanted: UiState.appsScreen === root.screenName
                sourceComponent: AppsDialog {
                    screenName: root.screenName
                    open: appsPart.open
                }
            }

            // The tiles' band (the strut's height; a little more while peeking over a fullscreen window, so the
            // pointer can wander under the tiles). Over everything, so nothing appearing under a still pointer takes
            // its hover.
            Item {
                id: band
                width: parent.width
                height: root.edgeY + 10 + Theme.tileHeight + (root.edgePeek ? 16 : 0)

                HoverHandler {
                    id: bandHover
                }
                // sees presses on the tiles too (a passive grab), without taking them
                PointHandler {
                    id: bandPress
                    acceptedButtons: Qt.AllButtons
                    onActiveChanged: if (!active) clickHold.restart()
                }
            }

            UnlockCurtain {
                anchors.fill: parent
                screenName: root.screenName
            }

            Story {
                visible: root.storyScreen
                z: 2000
            }

            OnFirstUse {
                id: wallStrip
                anchors.fill: safe
                wanted: UiState.wallScreen === root.screenName
                sourceComponent: WallpaperStrip {
                    screenName: root.screenName
                    open: wallStrip.open
                }
            }

            OnFirstUse {
                id: bluetoothPart
                anchors.fill: safe
                wanted: root.bluetoothHere
                sourceComponent: BluetoothDialog {
                    open: bluetoothPart.open
                }
            }

            OnFirstUse {
                id: polkitPart
                anchors.fill: safe
                wanted: Polkit.active && Polkit.screen === root.screenName
                sourceComponent: PolkitDialog {
                    screenName: root.screenName
                    open: polkitPart.open
                }
            }

            Rectangle {
                anchors.fill: safe
                visible: edgeFrame.running
                color: "transparent"
                border.width: 3
                border.color: Theme.accent

                Rectangle {
                    anchors.centerIn: parent
                    width: edgeLabel.implicitWidth + 40
                    height: edgeLabel.implicitHeight + 28
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.accent

                    Text {
                        id: edgeLabel
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Hidden edges " + root.edgePct + " %\nRaise it until this frame shows whole"
                        horizontalAlignment: Text.AlignHCenter
                        lineHeight: 1.4
                        font.family: Theme.fontMono
                        font.pixelSize: 15
                        color: Theme.accent
                    }
                }
            }
        }
    }
}
