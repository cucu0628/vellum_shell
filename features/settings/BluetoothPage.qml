pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../core" as Core
import "../../ui" as SharedUi

// Bluetooth: az adapter, a parositott eszkozok es az uj eszkozok parositasa.
// Minden a Quickshell BlueZ szolgaltatasabol jon; a megerositest igenylo
// parositashoz a kozos bluetoothctl agent fut, amig az oldal nyitva van.
// Ehhez eddig a blueman-manager nyilt meg. A gyors csatlakozas tovabbra is a
// Bluetooth popup dolga.
Flickable {
    id: page

    SharedUi.WheelScroll { flickable: page }

    property var bluetoothStatus: null
    property var theme: null

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string warning: theme && theme.warning ? theme.warning : "#c9693f"

    readonly property var adapter: bluetoothStatus ? bluetoothStatus.adapter : null
    readonly property bool adapterAvailable: adapter !== null
    readonly property bool adapterEnabled: adapter ? adapter.enabled : false
    readonly property bool discovering: adapter ? adapter.discovering : false
    readonly property var devices: bluetoothStatus ? bluetoothStatus.devices : []
    readonly property var pairedDevices: sortedByName(devices.filter((device) => device && (device.paired || device.bonded)))
    // Kereses kozben a kornyek minden BLE jeladoja felbukkan, legtobbjuk csak
    // egy cimmel. Ezek nem parosithatok ertelmesen, ezert nem listazzuk oket.
    readonly property var nearbyCandidates: devices.filter((device) => device && !device.paired && !device.bonded)
    readonly property var nearbyDevices: sortedByName(nearbyCandidates.filter((device) => !page.unnamed(device)))
    // A nev nelkuli eszkozok osszecsukva: kozottuk lehet egy telefon, ami
    // meg nem kuldte el a nevet.
    readonly property var unnamedDevices: nearbyCandidates.filter((device) => page.unnamed(device))
    property bool showUnnamed: false

    property string errorMessage: ""
    // A ket lepcsos elfelejtes: az elso kattintas elesiti, a masodik torol.
    property string confirmingForget: ""

    function deviceName(device) {
        if (!device) return ""
        return device.name || device.deviceName || device.address || "Unknown device"
    }

    function unnamed(device) {
        var label = deviceName(device)
        return label === device.address || /^([0-9A-F]{2}[:-]){5}[0-9A-F]{2}$/i.test(label)
    }

    function sortedByName(list) {
        return list.slice().sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0)
            || page.deviceName(a).localeCompare(page.deviceName(b)))
    }

    function kindLabel(device) {
        var icon = device && device.icon ? device.icon.toLowerCase() : ""
        if (icon.indexOf("headset") !== -1 || icon.indexOf("headphone") !== -1) return "Headphones"
        if (icon.indexOf("audio") !== -1 || icon.indexOf("speaker") !== -1) return "Speaker"
        if (icon.indexOf("phone") !== -1) return "Phone"
        if (icon.indexOf("mouse") !== -1) return "Mouse"
        if (icon.indexOf("keyboard") !== -1) return "Keyboard"
        if (icon.indexOf("gaming") !== -1 || icon.indexOf("joystick") !== -1) return "Controller"
        if (icon.indexOf("computer") !== -1) return "Computer"
        return "Device"
    }

    function pairedDetail(device) {
        var parts = [kindLabel(device)]
        if (device.connected) {
            parts.push("Connected")
            if (device.batteryAvailable) parts.push("battery " + Math.round(device.battery * 100) + "%")
        } else {
            parts.push("Not connected")
        }
        return parts.join("  ·  ")
    }

    function toggleConnection(device) {
        errorMessage = ""
        if (device.connected) device.disconnect()
        else device.connect()
    }

    function pair(device) {
        errorMessage = ""
        pairingAgent.startPairing(device.address, deviceName(device))
    }

    function forget(device) {
        if (confirmingForget !== device.address) {
            confirmingForget = device.address
            forgetDisarm.restart()
            return
        }
        confirmingForget = ""
        forgetDisarm.stop()
        errorMessage = ""
        device.forget()
    }

    function setDiscovering(value) {
        errorMessage = ""
        if (adapter && adapter.enabled) adapter.discovering = value
    }

    contentWidth: width
    contentHeight: column.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // A kereses mindket oldalon fogyaszt: csak addig fut, amig az oldal latszik.
    onVisibleChanged: if (!visible) setDiscovering(false)
    Component.onDestruction: if (adapter && adapter.discovering) adapter.discovering = false

    Core.BluetoothPairingAgent {
        id: pairingAgent

        active: page.visible && page.adapterEnabled
        onFailed: (message) => page.errorMessage = message
    }

    Timer {
        id: forgetDisarm

        interval: 4000
        onTriggered: page.confirmingForget = ""
    }

    Column {
        id: column

        width: page.width
        spacing: 24

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Adapter"
            status: page.adapterAvailable ? "" : "No Bluetooth adapter was found."

            SharedUi.SettingRow {
                theme: page.theme
                visible: page.adapterAvailable
                label: "Bluetooth"
                detail: page.adapter && page.adapter.name !== "" ? "Shown to other devices as " + page.adapter.name : ""

                SharedUi.SettingToggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    checked: page.adapterEnabled
                    onToggled: (value) => {
                        page.errorMessage = ""
                        if (page.adapter) page.adapter.enabled = value
                    }
                }
            }

            SharedUi.SettingRow {
                theme: page.theme
                visible: page.adapterAvailable
                enabled: page.adapterEnabled
                label: "Visible to nearby devices"
                description: "Lets a phone or another computer find this one and pair from its own Bluetooth screen."

                SharedUi.SettingToggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    checked: page.adapter ? page.adapter.discoverable : false
                    // Lathatoan parosithato is: kulonben a telefonrol inditott
                    // parositast a BlueZ elutasitana (Pairable: no).
                    onToggled: (value) => {
                        if (!page.adapter) return
                        page.adapter.pairable = value
                        page.adapter.discoverable = value
                    }
                }
            }
        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            visible: page.adapterEnabled
            title: "My devices"

            Repeater {
                model: ScriptModel {
                    values: page.pairedDevices
                }

                SharedUi.SettingRow {
                    id: pairedRow

                    required property var modelData

                    theme: page.theme
                    label: page.deviceName(modelData)
                    detail: page.pairedDetail(modelData)
                    controlWidth: 248

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        SharedUi.ActionButton {
                            theme: page.theme
                            label: pairedRow.modelData.connected ? "Disconnect" : "Connect"
                            accessibleName: label + " " + page.deviceName(pairedRow.modelData)
                            onClicked: page.toggleConnection(pairedRow.modelData)
                        }

                        SharedUi.ActionButton {
                            theme: page.theme
                            destructive: true
                            label: page.confirmingForget === pairedRow.modelData.address ? "Confirm" : "Forget"
                            accessibleName: "Forget " + page.deviceName(pairedRow.modelData)
                            onClicked: page.forget(pairedRow.modelData)
                        }
                    }
                }
            }

            Text {
                font.family: "OpenMono Kinky"
                width: parent.width
                height: 44
                visible: page.pairedDevices.length === 0
                text: "No paired devices yet. Pair one from the list below."
                textFormat: Text.PlainText
                color: page.muted
                font.pixelSize: 12
                verticalAlignment: Text.AlignVCenter
            }
        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            visible: page.adapterEnabled
            title: "Add a device"
            description: "Put the device in pairing mode, then scan. A phone can only be found while its Bluetooth settings screen is open."
            status: page.discovering ? "Scanning…" : ""
            actions: [
                SharedUi.ActionButton {
                    theme: page.theme
                    primary: !page.discovering
                    label: page.discovering ? "Stop scan" : "Scan"
                    onClicked: page.setDiscovering(!page.discovering)
                }
            ]

            // A folyamatban levo parositas: a kod nagyban, mellette a dontes.
            SharedUi.SettingRow {
                theme: page.theme
                visible: pairingAgent.pairingBusy
                label: pairingAgent.pairingLabel
                detail: pairingAgent.pairingPasskey !== ""
                    ? pairingAgent.pairingPrompt
                    : (pairingAgent.pairingPrompt !== "" ? pairingAgent.pairingPrompt : (pairingAgent.agentStatus !== "" ? pairingAgent.agentStatus : "Pairing…"))
                controlWidth: 300

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: pairingAgent.pairingPasskey !== ""
                        text: pairingAgent.pairingPasskey
                        textFormat: Text.PlainText
                        color: page.accent
                        font.family: "OpenMono Kinky"
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                        font.letterSpacing: 4
                    }

                    SharedUi.ActionButton {
                        theme: page.theme
                        visible: !pairingAgent.pairingWaiting
                        label: "Cancel"
                        onClicked: pairingAgent.cancelPairing()
                    }

                    SharedUi.ActionButton {
                        theme: page.theme
                        visible: pairingAgent.pairingWaiting
                        label: "Reject"
                        onClicked: pairingAgent.confirmPairing(false)
                    }

                    SharedUi.ActionButton {
                        theme: page.theme
                        visible: pairingAgent.pairingWaiting
                        primary: true
                        label: "Confirm"
                        onClicked: pairingAgent.confirmPairing(true)
                    }
                }
            }

            Repeater {
                model: ScriptModel {
                    values: page.nearbyDevices
                }

                SharedUi.SettingRow {
                    id: nearbyRow

                    required property var modelData

                    theme: page.theme
                    label: page.deviceName(modelData)
                    detail: page.kindLabel(modelData)
                    controlWidth: 120

                    SharedUi.ActionButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: page.theme
                        enabled: !pairingAgent.pairingBusy
                        label: nearbyRow.modelData.pairing ? "Pairing…" : "Pair"
                        accessibleName: "Pair " + page.deviceName(nearbyRow.modelData)
                        onClicked: page.pair(nearbyRow.modelData)
                    }
                }
            }

            Text {
                font.family: "OpenMono Kinky"
                width: parent.width
                height: page.discovering ? 60 : 44
                visible: page.nearbyDevices.length === 0 && !pairingAgent.pairingBusy
                text: page.discovering
                    ? "Looking for devices in pairing mode… On a phone, keep its Bluetooth settings screen open."
                    : "Scan to find devices nearby."
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                color: page.muted
                font.pixelSize: 12
                verticalAlignment: Text.AlignVCenter
            }

            Column {
                width: parent.width
                visible: page.unnamedDevices.length > 0

                Rectangle {
                    width: parent.width
                    height: 1
                    visible: parent.y > 0
                    color: page.muted
                    opacity: 0.12
                }

                ExpandableRow {
                    theme: page.theme
                    label: page.unnamedDevices.length === 1 ? "1 unnamed device" : page.unnamedDevices.length + " unnamed devices"
                    detail: "Mostly beacons that only report an address"
                    expanded: page.showUnnamed
                    actionsWidth: 0
                    onToggleRequested: page.showUnnamed = !page.showUnnamed
                }

                Repeater {
                    model: ScriptModel {
                        values: page.showUnnamed ? page.unnamedDevices : []
                    }

                    SharedUi.SettingRow {
                        id: unnamedRow

                        required property var modelData

                        theme: page.theme
                        label: unnamedRow.modelData.address
                        detail: page.kindLabel(unnamedRow.modelData)
                        controlWidth: 120

                        SharedUi.ActionButton {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            enabled: !pairingAgent.pairingBusy
                            label: unnamedRow.modelData.pairing ? "Pairing…" : "Pair"
                            accessibleName: "Pair " + unnamedRow.modelData.address
                            onClicked: page.pair(unnamedRow.modelData)
                        }
                    }
                }
            }
        }

        Text {
            font.family: "OpenMono Kinky"
            width: parent.width
            visible: page.errorMessage !== ""
            text: page.errorMessage
            textFormat: Text.PlainText
            color: page.warning
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }
    }
}
