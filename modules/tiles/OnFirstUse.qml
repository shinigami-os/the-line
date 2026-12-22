import QtQuick

// A part of a screen built the first time it is wanted there, then kept. It is made closed and opens right after
// (`open`), so its opening animation plays like any later one.
Loader {
    property bool wanted: false
    property bool built: false
    readonly property bool open: wanted && built

    active: false
    onWantedChanged: if (wanted) active = true
    onLoaded: built = true
}
