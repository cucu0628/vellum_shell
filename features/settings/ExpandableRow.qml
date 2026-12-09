pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// Lenyithato beallitassor: a sor vegen egy nyil, es az egesz sor is
// kattinthato. A lenyitott tartalom (pl. egy szerkeszto) a hivo dolga, a sor
// csak a `toggleRequested` jelet adja. A sor sajat gombjai (`actions`) a nyil
// elott allnak, es a sajat kattintasukat elnyelik.
Item {
    id: expandable

    property var theme: null
    property string label: ""
    property string detail: ""
    property string description: ""
    property bool expanded: false
    property bool canExpand: true
    // A gombok szelessege a nyil nelkul.
    property int actionsWidth: 120
    default property alias actions: actionRow.data

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"

    signal toggleRequested()

    width: parent ? parent.width : 0
    height: row.height

    // Az egesz sor kattinthato; billentyuzetrol a nyil gomb ugyanezt adja,
    // ezert ez nem kap Tab-fokuszt.
    SharedUi.Pressable {
        id: rowPress

        anchors.fill: parent
        anchors.leftMargin: -8
        anchors.rightMargin: -8
        enabled: expandable.canExpand
        activeFocusOnTab: false
        theme: expandable.theme
        onClicked: expandable.toggleRequested()

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: 2
            radius: 8
            color: Qt.rgba(1, 1, 1, rowPress.containsMouse ? 0.03 : 0)

            Behavior on color { ColorAnimation { duration: 120 } }
        }
    }

    SharedUi.SettingRow {
        id: row

        theme: expandable.theme
        label: expandable.label
        detail: expandable.detail
        description: expandable.description
        controlWidth: expandable.actionsWidth + (expandable.canExpand ? 40 : 0)

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Row {
                id: actionRow

                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
            }

            SharedUi.Pressable {
                id: chevron

                anchors.verticalCenter: parent.verticalCenter
                width: 32
                height: 32
                visible: expandable.canExpand
                theme: expandable.theme
                focusRadius: 8
                accessibleName: (expandable.expanded ? "Collapse " : "Expand ") + expandable.label
                onClicked: expandable.toggleRequested()

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: Qt.rgba(1, 1, 1, chevron.containsMouse ? 0.1 : 0.06)

                    Behavior on color { ColorAnimation { duration: 120 } }
                }

                SharedUi.IconGlyph {
                    anchors.centerIn: parent
                    text: "󰅀"
                    iconSize: 14
                    color: expandable.expanded ? expandable.accent : expandable.foreground
                    rotation: expandable.expanded ? 180 : 0

                    Behavior on rotation {
                        NumberAnimation {
                            duration: 180
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }
        }
    }
}
