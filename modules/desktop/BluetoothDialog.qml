import QtQuick
import TheLine.Ui
import qs.services

// What a Bluetooth device asks while it is paired: is this code the same, what is its PIN, may it connect.
CenterDialog {
    id: dialog

    readonly property string kind: BluetoothAsk.kind
    // kept while the dialog folds away
    property string shownKind: ""
    property string device: ""
    property string code: ""

    readonly property bool types: shownKind === "pin" || shownKind === "passkey"
    readonly property bool hasCode: shownKind === "confirm" || shownKind === "show"
    // It can open under someone typing: an Enter meant for their window is not a yes.
    property bool ready: false

    boxWidth: 480
    boxHeight: types || hasCode ? 204 : 154

    function take() {
        if (kind === "")
            return;
        shownKind = kind;
        device = BluetoothAsk.agent.device;
        code = BluetoothAsk.agent.code;
        answer.text = "";
        ready = false;
        settle.restart();
        focusIt();
    }

    function focusIt() {
        if (contentShown)
            (types ? answer : keys).forceActiveFocus();
    }

    function yes() {
        if (ready)
            BluetoothAsk.accept(answer.text);
    }

    Component.onCompleted: take()
    onContentShownChanged: focusIt()
    Connections {
        target: BluetoothAsk.agent
        ignoreUnknownSignals: true

        function onRequestChanged() {
            dialog.take();
        }
    }
    Timer {
        id: settle
        interval: 700
        onTriggered: dialog.ready = true
    }

    Item {
        id: keys
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) dialog.yes(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) dialog.yes(); }
        Keys.onEscapePressed: BluetoothAsk.reject()
    }

    Column {
        x: 20
        y: 18
        width: dialog.boxWidth - 40
        spacing: 10

        PanelItem {
            order: 0
            shown: dialog.contentShown
            width: parent.width
            height: 16

            Text {
                text: "BLUETOOTH"
                font.family: Theme.fontUi
                font.pixelSize: 11
                font.weight: Font.DemiBold
                font.letterSpacing: 0.9
                color: Theme.muted
            }
        }

        PanelItem {
            order: 1
            shown: dialog.contentShown
            width: parent.width
            height: 52

            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: ({
                    confirm: "Does “%1” show this code too?",
                    authorize: "Pair with “%1”?",
                    service: "Let “%1” connect to this computer?",
                    pin: "What is the PIN of “%1”?",
                    passkey: "What number does “%1” show?",
                    show: "Type this code on “%1”, then Enter."
                })[dialog.shownKind]?.replace("%1", () => dialog.device) ?? ""
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                font.family: Theme.fontUi
                font.pixelSize: 14
                font.weight: Font.Medium
                color: Theme.text
            }
        }

        PanelItem {
            order: 2
            shown: dialog.contentShown
            visible: dialog.types || dialog.hasCode
            width: parent.width
            height: 40

            Text {
                visible: dialog.hasCode
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: dialog.code
                font.family: Theme.fontMono
                font.pixelSize: 28
                font.letterSpacing: 6
                color: Theme.accent
            }

            Rectangle {
                visible: dialog.types
                anchors.fill: parent
                color: Theme.bg
                border.width: 1
                border.color: answer.activeFocus ? Theme.accent : Theme.borderStrong

                Text {
                    id: prompt
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "›"
                    font.family: Theme.fontMono
                    font.pixelSize: 14
                    color: Theme.accent
                }
                TextInput {
                    id: answer

                    anchors.left: prompt.right
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    maximumLength: dialog.shownKind === "passkey" ? 6 : 16
                    font.family: Theme.fontMono
                    font.pixelSize: 14
                    color: Theme.text
                    selectionColor: Theme.accent
                    clip: true

                    Keys.onReturnPressed: dialog.yes()
                    Keys.onEnterPressed: dialog.yes()
                    Keys.onEscapePressed: BluetoothAsk.reject()
                }
            }
        }

        PanelItem {
            order: 3
            shown: dialog.contentShown
            width: parent.width
            height: 36

            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: ({ service: "It won't be asked again.", pin: "Often 0000 or 1234: its manual says." })[dialog.shownKind] ?? ""
                font.family: Theme.fontUi
                font.pixelSize: 12
                font.weight: Font.Medium
                color: Theme.muted
            }

            Row {
                anchors.right: parent.right
                spacing: 8

                DialogButton {
                    label: dialog.shownKind === "confirm" ? "No" : "Cancel"
                    key: "Esc"
                    onClicked: BluetoothAsk.reject()
                }
                DialogButton {
                    visible: dialog.shownKind !== "show"
                    label: dialog.shownKind === "confirm" ? "Yes" : dialog.shownKind === "service" ? "Connect" : "Pair"
                    key: "↵"
                    main: true
                    onClicked: dialog.yes()
                }
            }
        }
    }
}
