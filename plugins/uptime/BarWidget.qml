import QtQuick
import "../../ui" as SharedUi

// One instance per monitor. `barScreen` is the bar's screen; the shared
// value comes from Main.qml through `api.main`.
Item {
    id: root

    property var api: null
    property var barScreen: null

    readonly property var theme: api ? api.theme : null
    readonly property string label: api && api.main ? api.main.label : "…"

    implicitWidth: content.implicitWidth + 12
    height: parent ? parent.height : 0

    SharedUi.BarPill {
        theme: root.theme
        hovered: press.containsMouse
        z: -1
    }

    Row {
        id: content

        anchors.centerIn: parent
        spacing: 4

        SharedUi.IconGlyph {
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -1
            text: "󰔟"
            color: root.theme ? root.theme.foreground : "#e8ddc7"
            iconSize: 14
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            textFormat: Text.PlainText
            color: root.theme ? root.theme.foreground : "#e8ddc7"
            font.family: "OpenMono Kinky"
            font.pixelSize: 10
            font.weight: Font.DemiBold
        }
    }

    SharedUi.Pressable {
        id: press

        anchors.fill: parent
        theme: root.theme
        accessibleName: "Uptime " + root.label + ". Open plugin settings"
        onClicked: if (root.api) root.api.openSettings()
    }
}
