import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../core" as Core
import "../../ui" as SharedUi

// Az AI-elofizetesek limitjei. Hogy mely szolgaltatok latszanak, a lekerdezes
// es a megjelenitett szovegek (szazalek, visszaallas helyi ideje) mind a daemon
// `ai` moduljaban keszulnek; ez a panel csak kot.
//
// Limitenkent egyetlen sor: cimke, csik, maradek, visszaallas. Igy sok
// szolgaltato is egy pillantasra atlathato, es oszloponkent ossze lehet vetni.
PanelWindow {
    id: aiWindow

    property var theme: null
    property var backend: null
    property bool opened: false
    property int barHeight: 26
    readonly property bool refreshing: usage.refreshing
    readonly property color panelFg: theme ? theme.foreground : "#f1e7d0"
    readonly property color panelAccent: theme ? theme.accent : "#d7472f"
    readonly property color mutedFg: theme && theme.muted ? theme.muted : "#9f8f7c"
    readonly property color warningFg: theme && theme.warning ? theme.warning : "#c9693f"
    // A limitsor oszlopai: minden szolgaltatonal ugyanott all a csik es a szam.
    readonly property int labelWidth: 84
    readonly property int percentWidth: 40
    readonly property int resetWidth: 64
    readonly property int segmentCount: 14

    signal settingsRequested()

    Core.AiUsageController {
        id: usage

        backend: aiWindow.backend
        active: aiWindow.opened
    }

    readonly property real panelContentHeight: panelColumn.implicitHeight + 32

    visible: opened || sheet.reveal > 0
    color: "transparent"
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell.ai-usage"
    WlrLayershell.exclusiveZone: -1

    anchors { top: true; bottom: true; left: true; right: true }

    MouseArea {
        anchors.fill: parent
        enabled: opened
        onClicked: opened = false
    }

    Item {
        id: content
        anchors.right: parent.right
        anchors.rightMargin: 0
        enabled: opened
        // A sav aljahoz tapad: a panel a savbol nyilik le, nem lebeg alatta.
        y: aiWindow.barHeight
        width: Math.min(420, parent.width - 20)
        height: Math.min(panelContentHeight, parent.height - aiWindow.barHeight - 12)
        clip: true

        SharedUi.PopupFrame {
            id: sheet
            rightEar: false
            squareRight: true
            shown: aiWindow.opened
            anchors.fill: parent
            theme: aiWindow.theme

            MouseArea { anchors.fill: parent; onClicked: mouse => mouse.accepted = true }

            Column {
                id: panelColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16

                SharedUi.PopupHeader {
                    width: parent.width
                    theme: aiWindow.theme
                    title: "AI Allowances"
                    subtitle: aiWindow.refreshing ? "Updating provider limits…" : ""
                    trailingWidth: 76

                    SharedUi.HeaderChip {
                        anchors.fill: parent
                        anchors.bottomMargin: 6
                        theme: aiWindow.theme
                        enabled: !aiWindow.refreshing && usage.available
                        label: "Refresh"
                        accessibleName: qsTr("Refresh AI usage")
                        onClicked: usage.refresh()
                    }
                }

                Item {
                    width: 1
                    height: 8
                }

                Text {
                    font.family: "OpenMono Kinky"
                    width: parent.width
                    visible: usage.shown.length === 0
                    bottomPadding: 12
                    text: usage.available
                        ? "No AI providers are selected."
                        : "The Vellum daemon is not running, so usage cannot be checked."
                    textFormat: Text.PlainText
                    color: aiWindow.mutedFg
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                // Szolgaltatonkent: nev es csomag egy sorban, alatta a limitek
                // soronkent; a szolgaltatok kozott hajszalvonal.
                Repeater {
                    model: usage.shown

                    delegate: Column {
                        id: providerBlock

                        required property int index
                        required property var modelData

                        width: parent.width
                        spacing: 4
                        topPadding: index > 0 ? 12 : 0
                        bottomPadding: 12

                        SharedUi.GroupDivider {
                            width: parent.width
                            height: 1
                            visible: providerBlock.index > 0
                            theme: aiWindow.theme
                        }

                        Item {
                            width: parent.width
                            height: 24

                            Text {
                                font.family: "OpenMono Kinky"
                                anchors.left: parent.left
                                anchors.right: planLabel.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: providerBlock.modelData.name
                                textFormat: Text.PlainText
                                color: aiWindow.panelFg
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            Text {
                                id: planLabel
                                font.family: "OpenMono Kinky"
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: providerBlock.modelData.plan || ""
                                textFormat: Text.PlainText
                                color: aiWindow.mutedFg
                                font.pixelSize: 10
                            }
                        }

                        Text {
                            font.family: "OpenMono Kinky"
                            width: parent.width
                            visible: text !== ""
                            text: providerBlock.modelData.status || ""
                            textFormat: Text.PlainText
                            color: aiWindow.mutedFg
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        Repeater {
                            model: providerBlock.modelData.limits

                            delegate: Item {
                                id: limitRow

                                required property var modelData
                                readonly property int remaining: modelData.remainingPercent || 0
                                readonly property color tone: modelData.low ? aiWindow.warningFg : aiWindow.panelAccent

                                width: parent.width
                                height: 24

                                Text {
                                    id: limitLabel
                                    font.family: "OpenMono Kinky"
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: aiWindow.labelWidth
                                    text: limitRow.modelData.label || "Limit"
                                    textFormat: Text.PlainText
                                    color: aiWindow.panelFg
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                Row {
                                    id: ruler

                                    anchors.left: limitLabel.right
                                    anchors.leftMargin: 8
                                    anchors.right: percentLabel.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 6
                                    spacing: 2

                                    Repeater {
                                        model: aiWindow.segmentCount

                                        Rectangle {
                                            required property int index

                                            width: (ruler.width - ruler.spacing * (aiWindow.segmentCount - 1)) / aiWindow.segmentCount
                                            height: ruler.height
                                            radius: 1.5
                                            color: limitRow.tone
                                            // Ugyanabbol az egesz szazalekbol, mint a felirat:
                                            // 100% mindig a teljes csik.
                                            opacity: (index + 1) * 100 <= limitRow.remaining * aiWindow.segmentCount ? 0.92 : 0.14
                                        }
                                    }
                                }

                                Text {
                                    id: percentLabel
                                    font.family: "OpenMono Kinky"
                                    anchors.right: resetLabel.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: aiWindow.percentWidth
                                    horizontalAlignment: Text.AlignRight
                                    text: limitRow.remaining + "%"
                                    color: limitRow.modelData.low ? aiWindow.warningFg : aiWindow.panelFg
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    font.features: { "tnum": 1 }
                                }

                                Text {
                                    id: resetLabel
                                    font.family: "OpenMono Kinky"
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: aiWindow.resetWidth
                                    horizontalAlignment: Text.AlignRight
                                    text: limitRow.modelData.resets || ""
                                    textFormat: Text.PlainText
                                    color: aiWindow.mutedFg
                                    font.pixelSize: 10
                                    font.features: { "tnum": 1 }
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }

                SharedUi.GroupDivider {
                    width: parent.width
                    visible: usage.shown.length > 0
                    theme: aiWindow.theme
                }

                Item {
                    width: parent.width
                    height: 36

                    Text {
                        font.family: "OpenMono Kinky"
                        anchors.left: parent.left
                        anchors.right: providersChip.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Resets in local time"
                        color: aiWindow.mutedFg
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }

                    SharedUi.HeaderChip {
                        id: providersChip

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 88
                        height: 28
                        theme: aiWindow.theme
                        label: "Providers"
                        accessibleName: qsTr("Choose AI providers")
                        onClicked: aiWindow.settingsRequested()
                    }
                }
            }
        }

        Behavior on height { NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
    }
}
