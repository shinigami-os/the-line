pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import qs.services

// Settings' search results, as the box shows them (SettingsView). `settingsView` is the settings view: the query, the selection.
Item {
    required property Item settingsView

    PanelItem {
        order: 0
        shown: settingsView.contentShown
        x: 28
        y: 22
        width: parent.width - 56
        height: 20

        Text {
            textFormat: Text.PlainText
            text: settingsView.results.length > 0 ? "RESULTS" : "NOTHING MATCHES"
            font.family: Theme.fontUi
            font.pixelSize: 10
            font.weight: Font.DemiBold
            font.letterSpacing: 0.9
            color: Theme.muted
        }
    }

    Column {
        x: 28
        y: 50
        width: parent.width - 56

        Repeater {
            model: settingsView.results

            PanelItem {
                id: result

                required property var modelData
                required property int index
                readonly property bool selected: index === settingsView.resultIndex

                order: 1 + index
                shown: settingsView.contentShown
                width: parent.width
                height: 48

                Rectangle {
                    anchors.fill: parent
                    color: result.selected ? Theme.surface2 : "transparent"

                    Behavior on color {
                        ColorAnimation { duration: Anim.hover }
                    }
                }
                Rectangle {
                    width: 2
                    height: parent.height
                    color: Theme.accent
                    opacity: result.selected ? 1 : 0
                }
                Text {
                    id: resultLabel
                    x: 18
                    y: resultSub.visible ? 7 : (parent.height - height) / 2
                    text: Registry.highlight(result.modelData.label, settingsView.query)
                    textFormat: Text.StyledText
                    font.family: Theme.fontUi
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: Theme.text
                }
                Text {
                    id: resultSub
                    x: 18
                    y: 27
                    visible: text !== ""
                    width: parent.width - 160
                    elide: Text.ElideRight
                    text: Registry.highlight(result.modelData.kind === "setting" ? (result.modelData.setting.sub ?? "") : (Registry.section(result.modelData.section)?.plan ?? ""), settingsView.query)
                    textFormat: Text.StyledText
                    font.family: Theme.fontUi
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Theme.muted
                }
                Text {
                    anchors.left: resultLabel.right
                    anchors.leftMargin: 14
                    anchors.baseline: resultLabel.baseline
                    textFormat: Text.PlainText
                    text: result.modelData.where
                    font.family: Theme.fontUi
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Theme.muted
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: result.modelData.kind === "setting" ? Registry.valueText(result.modelData.setting) : "›"
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    color: Theme.muted
                }

                HoverHandler {
                    readonly property bool pointed: hovered && Registry.mouse
                    onPointedChanged: if (pointed) settingsView.resultIndex = result.index
                }
                TapHandler {
                    onTapped: settingsView.jump(result.modelData)
                }
            }
        }
    }
}
