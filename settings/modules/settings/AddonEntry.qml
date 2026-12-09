import QtQuick
import TheLine.Ui
import qs.services

// One add-on on the Add-ons page (under its name and what it does): whether it is here and its version, and what can be
// done. Enter does the first thing (Open its page or app, or Install); Delete removes it, once pressed again.
// Without flux (another distribution): the packages to install and the repo, nothing to click but the link.
Item {
    id: entry

    property var setting
    property bool active: false
    property bool confirming: false

    signal picked

    readonly property var addon: setting?.addon ?? ({})
    readonly property bool here: AddonStore.installed(addon)
    readonly property bool working: AddonStore.busy === addon.id
    readonly property bool canOpen: here && (addon.page !== undefined || addon.app !== undefined)

    implicitHeight: 24

    onActiveChanged: confirming = false

    function key(event) {
        const k = event.key;
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            confirming = false;
            if (canOpen)
                AddonStore.open(addon);
            else if (!here)
                AddonStore.run("install", addon);
            return true;
        }
        if ((k === Qt.Key_Delete || k === Qt.Key_Backspace) && AddonStore.removable(addon)) {
            if (confirming)
                AddonStore.run("remove", addon);
            confirming = !confirming;
            return true;
        }
        return false;
    }

    Row {
        spacing: 18

        Text {
            textFormat: Text.PlainText
            text: entry.working ? (AddonStore.doing === "install" ? "installing…" : "removing…")
                : entry.here ? "installed" + (AddonStore.version(entry.addon) !== "" ? "  " + AddonStore.version(entry.addon) : "")
                : "not installed"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: entry.working ? Theme.accent : entry.here ? Theme.text : Theme.muted
        }

        // what can be done: Open, Install, Remove (Kira); the packages and the repo elsewhere
        Text {
            visible: entry.canOpen && !entry.working
            textFormat: Text.PlainText
            text: entry.addon.app !== undefined ? "Open the app ↗" : "Open ›"
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Theme.text

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: {
                    entry.picked();
                    AddonStore.open(entry.addon);
                }
            }
        }
        Text {
            visible: AddonStore.flux && !entry.here && AddonStore.busy === ""
            textFormat: Text.PlainText
            text: "Install"
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Theme.accent

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: {
                    entry.picked();
                    AddonStore.run("install", entry.addon);
                }
            }
        }
        Text {
            visible: AddonStore.removable(entry.addon) && AddonStore.busy === ""
            textFormat: Text.PlainText
            text: entry.confirming ? "Remove it? Del again" : "Remove"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: entry.confirming ? Theme.error : Theme.muted

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: {
                    entry.picked();
                    if (entry.confirming)
                        AddonStore.run("remove", entry.addon);
                    entry.confirming = !entry.confirming;
                }
            }
        }
        Text {
            visible: !AddonStore.flux && !entry.here
            textFormat: Text.PlainText
            text: "install " + (entry.addon.packages ?? []).join(", ") + " from your distribution, or"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.muted
        }
        Text {
            visible: !AddonStore.flux && !entry.here
            textFormat: Text.PlainText
            text: "the repo ↗"
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: Theme.accent

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: Qt.openUrlExternally(entry.addon.repo)
            }
        }
        Text {
            visible: entry.active && !entry.working && (entry.canOpen || (AddonStore.flux && !entry.here) || AddonStore.removable(entry.addon))
            textFormat: Text.PlainText
            text: [entry.canOpen ? "↵ open" : AddonStore.flux && !entry.here ? "↵ install" : "",
                   AddonStore.removable(entry.addon) ? "Del remove" : ""].filter(t => t !== "").join("  ·  ")
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.muted
        }
    }
}
