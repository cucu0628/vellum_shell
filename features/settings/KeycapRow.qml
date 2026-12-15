pragma ComponentBehavior: Bound

import QtQuick

// Egy billentyukombinacio billentyusapkakkent: "Super + Shift + T" -> harom
// kis kartya. A Keybindings oldal mindket listaja ezt hasznalja.
Row {
    id: caps

    property string shortcut: ""
    property string foreground: "#e8ddc7"

    spacing: 4

    Repeater {
        model: caps.shortcut === "" ? [] : caps.shortcut.split(" + ")

        Rectangle {
            id: keycap

            required property string modelData

            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(24, keyLabel.implicitWidth + 14)
            height: 24
            radius: 6
            color: Qt.rgba(1, 1, 1, 0.06)
            border.color: Qt.rgba(1, 1, 1, 0.08)
            border.width: 1

            Text {
                id: keyLabel

                anchors.centerIn: parent
                text: keycap.modelData
                textFormat: Text.PlainText
                color: caps.foreground
                font.family: "OpenMono Kinky"
                font.pixelSize: 11
            }
        }
    }
}
