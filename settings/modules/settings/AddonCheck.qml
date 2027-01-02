import QtQuick
import TheLine.Ui
import qs.services

// Settings > Add-ons, the first row: Enter reads the list of the add-ons other people made, and says what is new in it.
Item {
    id: check

    property var setting
    property bool active: false

    signal picked

    implicitHeight: 24

    function key(event) {
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space)
            return false;
        AddonStore.check();
        return true;
    }

    Row {
        spacing: 18

        Text {
            textFormat: Text.PlainText
            text: AddonStore.checking ? "looking…" : "Check now"
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Theme.accent

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: {
                    check.picked();
                    AddonStore.check();
                }
            }
        }
        Text {
            visible: !AddonStore.checking && AddonStore.found !== ""
            textFormat: Text.PlainText
            text: AddonStore.found
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: AddonStore.fresh.length > 0 ? Theme.text : Theme.muted
        }
    }
}
