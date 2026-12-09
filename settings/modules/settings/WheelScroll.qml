import QtQuick
import TheLine.Ui
import qs.services

// The wheel and the touchpad of a Flickable. Qt's own step is under half of what other apps scroll and has no setting for
// it, so this takes them over: a wheel notch glides, a touchpad follows the finger.
// Declare it inside the Flickable, so the rows are above it.
MouseArea {
    id: root

    required property Flickable view

    y: view.originY
    z: -1
    width: view.width
    height: view.contentHeight
    acceptedButtons: Qt.NoButton

    function glideTo(y) {
        glide.stop();
        glide.to = y;
        glide.start();
    }

    onWheel: wheel => {
        const angle = wheel.angleDelta.y;
        const pixel = wheel.pixelDelta.y;
        // Wayland: a notch is 120 of angle for some 15 pixels, a finger is 12 of angle per pixel
        const notch = pixel === 0 || Math.abs(angle) < Math.abs(pixel) * 10;
        const step = notch ? angle / 120 * 130 : pixel * 2.5;
        const from = glide.running ? glide.to : view.contentY;
        const end = view.originY + Math.max(0, view.contentHeight - view.height);
        const to = Math.max(view.originY, Math.min(end, from - step));
        // at either end the list around this one takes it
        if (to === from) {
            wheel.accepted = false;
            return;
        }
        // rows passing under a still pointer must not select themselves and pull the page back
        Registry.keyAt = Date.now();
        if (notch) {
            glideTo(to);
        } else {
            glide.stop();
            view.contentY = to;
        }
    }

    Connections {
        target: root.view

        function onMovementStarted() {
            glide.stop();
        }
    }

    NumberAnimation {
        id: glide
        target: root.view
        property: "contentY"
        duration: Anim.base
        easing.type: Anim.easing
    }
}
