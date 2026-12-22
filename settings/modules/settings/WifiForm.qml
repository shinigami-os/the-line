pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// The fields a new network needs: a password, a hidden one's name too, and for one with accounts the user name, the
// server's domain and the way of signing in. Enter goes to the next field, and connects from the last; Esc gives up.
Item {
    id: form

    property var net: null
    property bool pap: false

    readonly property bool enterprise: net?.enterprise ?? false
    readonly property var fields: !net ? []
        : enterprise ? [{ id: "user", hint: "User name on " + net.ssid + "   (often name@school.edu)" }, { id: "password", hint: "Password", secret: true },
                        { id: "domain", hint: "Server's domain, if they gave one   (radius.school.edu)" }]
        : net.hidden ? [{ id: "ssid", hint: "The network's exact name" }, { id: "password", hint: "Password   (empty: an open network)", secret: true }]
        : [{ id: "password", hint: "Password for " + net.ssid + "   (Enter connects, Esc cancels)", secret: true }]

    signal done

    visible: net !== null
    height: net ? column.height + 8 : 0

    function start() {
        pap = false;
        Qt.callLater(() => inputs.itemAt(0)?.focusInput());
    }

    function text(id) {
        inputs.count;   // (the fields are made after the first reading)
        return inputs.itemAt(fields.findIndex(f => f.id === id))?.text ?? "";
    }

    function next(from) {
        const missing = fields.findIndex((f, i) => i <= from && inputs.itemAt(i).text === "" && f.id !== "domain" && !(net.hidden && f.secret));
        if (missing >= 0) {
            inputs.itemAt(missing).focusInput();
        } else if (from < fields.length - 1) {
            inputs.itemAt(from + 1).focusInput();
        } else {
            if (enterprise)
                Net.connectEnterprise(net, { user: text("user"), password: text("password"), domain: text("domain").trim(), pap: pap });
            else if (net.hidden)
                Net.connectHidden(text("ssid"), text("password"));
            else
                Net.connect(net, text("password"));
            done();
        }
    }

    Column {
        id: column
        y: 6
        width: parent.width
        spacing: 6

        Repeater {
            id: inputs
            model: form.fields

            SearchField {
                required property var modelData
                required property int index

                width: column.width
                echoMode: modelData.secret ? TextInput.Password : TextInput.Normal
                placeholder: modelData.hint
                onAccepted: form.next(index)
                onCancelled: form.done()
                onMoved: (dx, dy) => { if (dy) inputs.itemAt(index + dy)?.focusInput(); }
            }
        }

        // The way of signing in: PEAP nearly everywhere. The other sends the password itself, so it is never tried unasked.
        Row {
            visible: form.enterprise
            x: 12
            height: 20
            spacing: 16

            Repeater {
                model: ["PEAP · MSCHAPv2", "TTLS · PAP"]

                Text {
                    required property string modelData
                    required property int index

                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: modelData
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    color: form.pap === (index === 1) ? Theme.accent : Theme.muted

                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        onTapped: form.pap = index === 1
                    }
                }
            }
        }
        Text {
            visible: form.enterprise
            x: 12
            width: parent.width - 24
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: form.enterprise && form.text("domain").trim() !== "" ? "Your password is only given to a server that proves it is " + form.text("domain").trim() + "."
                : "Without the domain, a fake network with the same name can get your password. Ask for it if you can."
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: form.enterprise && form.text("domain").trim() !== "" ? Theme.muted : Theme.error
        }
    }
}
