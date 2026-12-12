import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Wayland
import "../../core" as Core
import "../../ui" as SharedUi

PanelWindow {
    id: bluetoothWindow

    property var theme: null
    property var statusController: null
    property bool opened: false
    property int barHeight: 26
    property string errorMessage: ""
    // A parositas allapota a kozos agenttol (core/BluetoothPairingAgent).
    readonly property string pairingAddress: pairingAgent.pairingAddress
    readonly property string pairingLabel: pairingAgent.pairingLabel
    readonly property string pairingPasskey: pairingAgent.pairingPasskey
    readonly property string pairingPrompt: pairingAgent.pairingPrompt
    readonly property bool pairingWaiting: pairingAgent.pairingWaiting
    readonly property bool pairingBusy: pairingAgent.pairingBusy
    readonly property string agentStatus: pairingAgent.agentStatus

    signal advancedRequested()

    readonly property string panelFg: theme ? theme.foreground : "#e8ddc7"
    readonly property string panelAccent: theme ? theme.accent : "#b7372f"
    readonly property string mutedFg: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string inkBg: theme && theme.surface ? theme.surface : "#191b16"
    readonly property bool showDevices: adapterAvailable && adapterEnabled
    readonly property int listHeight: Math.max(64, Math.min(deviceList.length, 6) * 56)
    // Fejlec alcimmel (44); bekapcsolva a csoportcim (12 + 28 + 12) es a lista,
    // alatta a parositas es a hibasor.
    readonly property int contentHeight: 44 + (showDevices ? 52 + listHeight : 0)
        + (pairingBusy ? 84 : 0) + (errorMessage !== "" ? 26 : 0)
    readonly property int connectedCount: statusController ? statusController.connectedDevices.length : 0

    readonly property var adapter: statusController ? statusController.adapter : null
    readonly property bool adapterAvailable: statusController ? statusController.available : false
    readonly property bool adapterEnabled: statusController ? statusController.adapterEnabled : false
    readonly property bool discovering: statusController ? statusController.discovering : false
    readonly property var primaryDevice: statusController ? statusController.primaryDevice : null

    // Paired devices first, then anything discovered nearby; connected on top.
    readonly property var deviceList: {
        if (!statusController) return []
        var all = statusController.devices.slice()
        all.sort((a, b) => {
            var rank = (device) => (device.connected ? 0 : (device.paired || device.bonded ? 1 : 2))
            return rank(a) - rank(b) || bluetoothWindow.deviceName(a).localeCompare(bluetoothWindow.deviceName(b))
        })
        return all
    }

    function deviceName(device) {
        if (!device) return ""
        return device.name || device.deviceName || device.address || "Unknown device"
    }

    function deviceIcon(device) {
        var icon = device && device.icon ? device.icon.toLowerCase() : ""
        if (icon.indexOf("headset") !== -1 || icon.indexOf("headphone") !== -1) return "󰋋"
        if (icon.indexOf("audio") !== -1 || icon.indexOf("speaker") !== -1) return "󰓃"
        if (icon.indexOf("phone") !== -1) return "󰄜"
        if (icon.indexOf("mouse") !== -1) return "󰍽"
        if (icon.indexOf("keyboard") !== -1) return "󰌌"
        if (icon.indexOf("computer") !== -1) return "󰍹"
        return "󰂯"
    }

    function deviceStatus(device) {
        if (!device) return ""
        if (device.pairing) return "Pairing..."
        if (device.connected) {
            if (device.batteryAvailable) return "Connected, battery " + Math.round(device.battery * 100) + "%"
            return "Connected"
        }
        if (device.paired || device.bonded) return "Paired"
        return "Not paired"
    }

    function startPairing(device) {
        if (!device) return
        errorMessage = ""
        pairingAgent.startPairing(device.address, deviceName(device))
    }

    function confirmPairing(accept) {
        pairingAgent.confirmPairing(accept)
    }

    function cancelPairing() {
        pairingAgent.cancelPairing()
    }

    function resetPairing() {
        pairingAgent.resetPairing()
    }

    function toggleAdapter() {
        errorMessage = ""
        if (!adapter) {
            errorMessage = "No Bluetooth adapter found"
            return
        }
        adapter.enabled = !adapter.enabled
    }

    function toggleScan() {
        errorMessage = ""
        if (!adapter || !adapter.enabled) return
        adapter.discovering = !adapter.discovering
    }

    function activate(device) {
        if (!device) return
        errorMessage = ""
        if (device.connected) device.disconnect()
        else if (device.paired || device.bonded) device.connect()
        else startPairing(device)
    }

    function forget(device) {
        if (!device) return
        errorMessage = ""
        device.forget()
    }

    // A reszletes beallitasok a Settings app Bluetooth oldalan vannak.
    function openAdvancedSettings() {
        opened = false
        advancedRequested()
    }

    onOpenedChanged: {
        errorMessage = ""
        resetPairing()
        // Discovery burns battery on both ends, so it only runs while the panel is up.
        if (!opened && adapter && adapter.discovering) adapter.discovering = false
    }

    visible: opened || sheet.reveal > 0
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell.bluetooth"
    WlrLayershell.exclusiveZone: -1

    Core.BluetoothPairingAgent {
        id: pairingAgent

        active: bluetoothWindow.opened && bluetoothWindow.adapterEnabled
        onFailed: (message) => bluetoothWindow.errorMessage = message
    }

    MouseArea {
        anchors.fill: parent
        enabled: bluetoothWindow.opened
        onClicked: bluetoothWindow.opened = false
    }

    Item {
        id: content

        anchors.right: parent.right
        anchors.rightMargin: 0
        enabled: bluetoothWindow.opened
        // A sav aljahoz tapad: a panel a savbol nyilik le, nem lebeg alatta.
        y: bluetoothWindow.barHeight
        width: Math.min(420, parent.width - 20)
        height: Math.min(parent.height - bluetoothWindow.barHeight - 12, 36 + bluetoothWindow.contentHeight)
        clip: true

        Behavior on height {
            enabled: sheet.shown && sheet.reveal > 0
            SharedUi.SlideMotion {}
        }

        SharedUi.PopupFrame {
            id: sheet
            rightEar: false
            squareRight: true
            shown: bluetoothWindow.opened
            anchors.fill: parent
            theme: bluetoothWindow.theme

            MouseArea { anchors.fill: parent; onClicked: (mouse) => mouse.accepted = true }

            Column {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                // Az alcim az egyetlen allapotsor: ki/be, kapcsolodott eszkozok
                // szama, kereses. A kapcsolodott eszkoz maga a lista tetejen all.
                SharedUi.PopupHeader {
                    width: parent.width
                    theme: bluetoothWindow.theme
                    title: "Bluetooth"
                    subtitle: !adapterAvailable
                        ? "No adapter found"
                        : (!adapterEnabled
                            ? "Turned off"
                            : (discovering
                                ? "Scanning nearby…"
                                : (connectedCount > 0 ? connectedCount + " connected" : "Nothing connected")))
                    trailingWidth: 132

                    Row {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 28
                        spacing: 2

                        SharedUi.HeaderChip {
                            theme: bluetoothWindow.theme
                            label: "Settings"
                            accessibleName: qsTr("Open Bluetooth settings")
                            onClicked: openAdvancedSettings()
                        }

                        SharedUi.HeaderChip {
                            enabled: bluetoothWindow.adapterAvailable
                            theme: bluetoothWindow.theme
                            label: "On"
                            checkable: true
                            checked: bluetoothWindow.adapterEnabled
                            accessibleName: bluetoothWindow.adapterEnabled ? qsTr("Turn Bluetooth off") : qsTr("Turn Bluetooth on")
                            onClicked: toggleAdapter()
                        }
                    }
                }

                SharedUi.SectionBar {
                    width: parent.width
                    visible: bluetoothWindow.showDevices
                    theme: bluetoothWindow.theme
                    sentenceCase: true
                    title: "Devices"
                    detail: deviceList.length > 0 ? String(deviceList.length) : ""

                    SharedUi.HeaderChip {
                        theme: bluetoothWindow.theme
                        label: discovering ? "Stop scan" : "Scan"
                        checked: discovering
                        accessibleName: discovering ? qsTr("Stop scanning for devices") : qsTr("Scan for devices")
                        onClicked: toggleScan()
                    }
                }

                Item {
                    width: parent.width
                    height: bluetoothWindow.listHeight
                    visible: bluetoothWindow.showDevices

                    Text {
                        font.family: "OpenMono Kinky"
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        visible: deviceList.length === 0
                        text: discovering ? "Looking for devices in pairing mode…" : "No devices yet. Scan to find one nearby."
                        color: mutedFg
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                    }

                    Flickable {
                        anchors.fill: parent
                        visible: deviceList.length > 0
                        contentHeight: deviceColumn.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: deviceColumn
                            width: parent.width
                            spacing: 4

                            Repeater {
                                // ScriptModel: a lista frissulesekor (pl. kereses kozben) a
                                // meglevo sorok megmaradnak, csak az uj vagy eltunt eszkozok
                                // sora jon letre / szunik meg.
                                model: ScriptModel { values: bluetoothWindow.deviceList }

                                // Jobb gomb: az eszkoz elfelejtese.
                                SharedUi.ListRow {
                                    required property var modelData

                                    width: deviceColumn.width
                                    theme: bluetoothWindow.theme
                                    glyph: deviceIcon(modelData)
                                    title: deviceName(modelData)
                                    subtitle: deviceStatus(modelData)
                                    trailing: modelData.connected
                                        ? "Disconnect"
                                        : (modelData.pairing ? "Pairing…" : (modelData.paired || modelData.bonded ? "Connect" : "Pair"))
                                    active: modelData.connected
                                    selected: bluetoothWindow.pairingAddress !== "" && bluetoothWindow.pairingAddress === modelData.address
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    accessibleName: (modelData.connected ? qsTr("Disconnect %1") : qsTr("Connect %1")).arg(deviceName(modelData))
                                    onClicked: (event) => {
                                        if (event.button === Qt.RightButton) forget(modelData)
                                        else activate(modelData)
                                    }
                                }
                            }
                        }
                    }
                }

                // Parositas: a kod nagyban, mellette a dontes. Ugyanaz a
                // kartyafelulet, mint felul, keret es oldalcsik nelkul.
                Rectangle {
                    width: parent.width
                    height: bluetoothWindow.pairingBusy ? 72 : 0
                    visible: height > 0
                    clip: true
                    radius: 10
                    color: inkBg

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 12
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 12

                        Column {
                            width: parent.width - pairingActions.width - parent.spacing
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Text {
                                font.family: "OpenMono Kinky"
                                width: parent.width
                                text: bluetoothWindow.pairingLabel
                                textFormat: Text.PlainText
                                color: panelFg
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                text: bluetoothWindow.pairingPasskey !== ""
                                    ? bluetoothWindow.pairingPasskey
                                    : (bluetoothWindow.pairingPrompt !== "" ? bluetoothWindow.pairingPrompt : "Pairing…")
                                color: bluetoothWindow.pairingPasskey !== "" ? panelAccent : mutedFg
                                font.family: "OpenMono Kinky"
                                font.pixelSize: bluetoothWindow.pairingPasskey !== "" ? 20 : 10
                                font.letterSpacing: bluetoothWindow.pairingPasskey !== "" ? 4 : 0
                                font.weight: bluetoothWindow.pairingPasskey !== "" ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            Text {
                                font.family: "OpenMono Kinky"
                                width: parent.width
                                visible: bluetoothWindow.pairingPasskey !== "" || bluetoothWindow.agentStatus !== ""
                                text: bluetoothWindow.pairingPasskey !== ""
                                    ? bluetoothWindow.pairingPrompt
                                    : bluetoothWindow.agentStatus
                                textFormat: Text.PlainText
                                color: mutedFg
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            id: pairingActions

                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            SharedUi.HeaderChip {
                                visible: !bluetoothWindow.pairingWaiting
                                height: 32
                                theme: bluetoothWindow.theme
                                label: "Cancel"
                                onClicked: cancelPairing()
                            }

                            SharedUi.HeaderChip {
                                visible: bluetoothWindow.pairingWaiting
                                height: 32
                                theme: bluetoothWindow.theme
                                label: "Reject"
                                onClicked: confirmPairing(false)
                            }

                            SharedUi.HeaderChip {
                                visible: bluetoothWindow.pairingWaiting
                                height: 32
                                theme: bluetoothWindow.theme
                                emphasized: true
                                label: "Confirm"
                                onClicked: confirmPairing(true)
                            }
                        }
                    }
                }

                Text {
                    font.family: "OpenMono Kinky"
                    width: parent.width
                    height: 14
                    visible: bluetoothWindow.errorMessage !== ""
                    text: bluetoothWindow.errorMessage
                    textFormat: Text.PlainText
                    color: panelAccent
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }
            }
        }
    }
}
