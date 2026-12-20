pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../ui" as SharedUi

// A talcamenu teljes kepernyos PanelWindow-ja csak nyitaskor peldanyosul:
// nyugalomban nem tart fenn Wayland-feluletet es PopupFrame Canvas-okat.
Item {
    id: trayMenu

    property var theme: null
    property int barHeight: 26
    property var screen: null
    property var menu: null
    property int menuX: 0

    width: 0
    height: 0
    visible: false

    function openFor(targetScreen, targetMenu, globalX) {
        screen = targetScreen
        menu = targetMenu
        menuX = globalX
        visible = true
    }

    function close() {
        visible = false
        menu = null
    }

    Loader {
        active: trayMenu.visible
        sourceComponent: Component {
            PanelWindow {
                id: menuWindow

                readonly property string panelFg: trayMenu.theme ? trayMenu.theme.foreground : "#f1e7d0"

                screen: trayMenu.screen
                visible: trayMenu.visible
                color: "transparent"

                anchors { top: true; bottom: true; left: true; right: true }
                WlrLayershell.layer: WlrLayershell.Overlay
                WlrLayershell.namespace: "quickshell.menu"
                WlrLayershell.exclusiveZone: -1

                QsMenuOpener {
                    id: menuOpener
                    menu: trayMenu.menu
                }

                MouseArea { anchors.fill: parent; onClicked: trayMenu.close() }

                Item {
                    x: Math.max(10, Math.min(menuWindow.width - width - 10, trayMenu.menuX - width / 2 + 8))
                    y: trayMenu.barHeight
                    width: 260
                    height: menuColumn.implicitHeight + 16
                    clip: true

                    SharedUi.PopupFrame {
                        anchors.fill: parent
                        theme: trayMenu.theme
                        shown: trayMenu.visible

                        MouseArea { anchors.fill: parent; onClicked: (mouse) => mouse.accepted = true }

                        Column {
                            id: menuColumn
                            anchors { fill: parent; margins: 8 }
                            spacing: 2

                            Repeater {
                                model: trayMenu.visible ? menuOpener.children : null

                                Rectangle {
                                    required property var modelData

                                    width: parent.width
                                    height: modelData.isSeparator ? 8 : 32
                                    color: !modelData.isSeparator && itemMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                                    radius: 6
                                    opacity: modelData.enabled === false ? 0.45 : 1

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Rectangle {
                                        visible: modelData.isSeparator
                                        width: parent.width - 16
                                        height: 1
                                        color: Qt.rgba(1, 1, 1, 0.06)
                                        anchors.centerIn: parent
                                    }

                                    Text {
                                        font.family: "Inter"
                                        visible: !modelData.isSeparator
                                        text: modelData.text ? modelData.text.replace(/&/g, "") : ""
                                        textFormat: Text.PlainText
                                        color: menuWindow.panelFg
                                        font.pixelSize: 12
                                        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                                        elide: Text.ElideRight
                                        width: parent.width - 24
                                    }

                                    MouseArea {
                                        id: itemMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: modelData.isSeparator || modelData.enabled === false ? Qt.ArrowCursor : Qt.PointingHandCursor
                                        onClicked: {
                                            if (!modelData.isSeparator && modelData.enabled !== false) {
                                                modelData.triggered()
                                                trayMenu.close()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
