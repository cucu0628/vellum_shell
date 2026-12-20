pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../ui" as SharedUi

// Halozat: Wi-Fi radio es elerheto halozatok, mentett profilok, es egy
// profil automatikus csatlakozasa, IPv4 cime es DNS-e. Ezekhez eddig a KDE
// halozati modulja vagy az nm-connection-editor nyilt meg. A gyors
// csatlakozas tovabbra is a Connectivity popup dolga.
Flickable {
    id: page

    SharedUi.WheelScroll { flickable: page }

    property var backend: null
    property var networkStatus: null
    property var theme: null
    // A Connectivity popupbol erkezo halozat (pl. egy 802.1X halozat "Sign in"
    // gombja): az oldal megnyitja hozza a bejelentkezest, majd jelzi, hogy
    // feldolgozta.
    property string focusSsid: ""

    signal focusConsumed()

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string warning: theme && theme.warning ? theme.warning : "#c9693f"

    // A ket lepcsos torles: az elso kattintas elesiti, a masodik torol.
    property string confirmingForget: ""

    function kindLabel(kind) {
        switch (kind) {
        case "wifi":
            return "Wi-Fi"
        case "ethernet":
            return "Wired"
        case "vpn":
            return "VPN"
        default:
            return "Other"
        }
    }

    function connectionDetail(connection) {
        var parts = [kindLabel(connection.kind)]
        if (connection.active) {
            var ip = page.networkStatus && page.networkStatus.connectionName === connection.name ? page.networkStatus.lanIp : ""
            parts.push(connection.device !== "" ? "Connected on " + connection.device : "Connected")
            if (ip !== "") parts.push(ip)
        } else {
            parts.push(connection.autoconnect ? "Connects automatically" : "Manual only")
        }
        return parts.join("  ·  ")
    }

    // O(1) indexek a delegate-ekhez, hogy sok mentett profilnal vagy AP-nel
    // ne fusson O(N^2) linearis kereses minden frissiteskor.
    readonly property var networksBySsid: {
        var map = Object.create(null)
        for (var i = 0; i < network.networks.length; i++) map[network.networks[i].ssid] = network.networks[i]
        return map
    }

    readonly property var connectionsByUuid: {
        var map = Object.create(null)
        for (var i = 0; i < network.connections.length; i++) map[network.connections[i].uuid] = network.connections[i]
        return map
    }

    function networkFor(ssid, networks) {
        return networksBySsid[ssid]
            || ({ "ssid": ssid, "signal": 0, "security": "", "secure": false, "enterprise": false, "active": false, "device": "" })
    }

    function connectionFor(uuid, connections) {
        return connectionsByUuid[uuid]
            || ({ "uuid": uuid, "name": "", "kind": "other", "device": "", "active": false, "autoconnect": false })
    }

    function applyFocus() {
        if (focusSsid === "") return
        network.openEnterprise(focusSsid, false)
        focusConsumed()
    }

    onFocusSsidChanged: applyFocus()
    Component.onCompleted: applyFocus()

    // A nyitott bejelentkezes halozata nem szerepel (meg) a listaban: a
    // kezi felvetel, vagy a popupbol erkezett, meg be nem olvasott halozat.
    readonly property bool enterpriseUnlisted: network.enterpriseOpen
        && (network.enterpriseManual || !network.networks.some((entry) => entry.ssid === network.enterpriseSsid))

    function networkDetail(network) {
        var security = network.enterprise ? "Enterprise (802.1X)" : (network.secure ? network.security : "Open")
        if (network.active) return "Connected  ·  " + network.signal + "% signal"
        return security + "  ·  " + network.signal + "% signal"
    }

    contentWidth: width
    contentHeight: column.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    NetworkSettingsController {
        id: network

        backend: page.backend
        status: page.networkStatus
        active: page.visible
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

        Text {
            font.family: "Inter"
            width: parent.width
            visible: !network.available
            text: "Network settings need the Vellum daemon, which is not reachable right now."
            textFormat: Text.PlainText
            color: page.foreground
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            visible: network.wifiAvailable
            title: "Wi-Fi"
            status: network.scanning ? "Scanning…" : ""
            actions: [
                SharedUi.ActionButton {
                    theme: page.theme
                    label: "Other network"
                    accessibleDescription: "Join a hidden network or an enterprise network such as eduroam"
                    enabled: network.wifiEnabled && !network.enterpriseBusy
                    onClicked: network.openEnterprise("", true)
                },
                SharedUi.ActionButton {
                    theme: page.theme
                    label: "Rescan"
                    enabled: network.wifiEnabled && !network.scanning
                    onClicked: network.scan()
                }
            ]

            SharedUi.SettingRow {
                theme: page.theme
                label: "Use Wi-Fi"
                enabled: !network.radioBusy

                SharedUi.SettingToggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    checked: network.wifiEnabled
                    onToggled: (value) => network.setWifiEnabled(value)
                }
            }

            // Ertek szerinti modell (a halozat neve), mint a mentett profiloknal:
            // egy ujrakereses nem csukja ossze a kitoltes alatt allo urlapot.
            Repeater {
                model: ScriptModel {
                    values: network.wifiEnabled ? network.networks.map((entry) => entry.ssid) : []
                }

                Column {
                    id: wifiEntry

                    required property string modelData

                    readonly property var info: page.networkFor(modelData, network.networks)
                    readonly property string savedUuid: network.savedWifiUuid(modelData)
                    readonly property bool signingIn: !network.enterpriseManual && network.enterpriseSsid === modelData
                    // 802.1X halozathoz mentett profil nelkul bejelentkezes kell.
                    readonly property bool needsSignIn: info.enterprise && savedUuid === ""

                    width: parent.width

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: page.muted
                        opacity: 0.12
                    }

                    ExpandableRow {
                        theme: page.theme
                        label: wifiEntry.modelData
                        detail: page.networkDetail(wifiEntry.info)
                        canExpand: wifiEntry.info.enterprise
                        expanded: wifiEntry.signingIn
                        actionsWidth: 120
                        onToggleRequested: network.toggleEnterprise(wifiEntry.modelData)

                        SharedUi.ActionButton {
                            theme: page.theme
                            enabled: network.busySsid === "" && network.busyUuid === ""
                            label: network.busySsid === wifiEntry.modelData
                                ? "Wait…"
                                : (wifiEntry.info.active ? "Disconnect" : (wifiEntry.needsSignIn ? "Sign in" : "Connect"))
                            accessibleName: (wifiEntry.info.active ? "Disconnect from " : "Connect to ") + wifiEntry.modelData
                            onClicked: {
                                if (wifiEntry.info.active) network.disconnectWifi(wifiEntry.info)
                                else if (wifiEntry.needsSignIn) network.toggleEnterprise(wifiEntry.modelData)
                                else if (wifiEntry.savedUuid !== "" && wifiEntry.info.enterprise) network.activate(wifiEntry.savedUuid)
                                else network.connectWifi(wifiEntry.info)
                            }
                        }
                    }

                    Loader {
                        width: parent.width
                        active: wifiEntry.signingIn
                        visible: active

                        sourceComponent: EnterpriseForm {
                            theme: page.theme
                            ssid: wifiEntry.modelData
                            busy: network.enterpriseBusy
                            error: network.enterpriseError
                            onSubmitted: (request) => network.connectEnterprise(request)
                            onCancelled: network.closeEnterprise()
                        }
                    }
                }
            }

            // Kezi felvetel ("Other network"), vagy a popupbol erkezett halozat,
            // amit a kereses meg nem adott vissza.
            Column {
                width: parent.width
                visible: page.enterpriseUnlisted

                Rectangle {
                    width: parent.width
                    height: 1
                    color: page.muted
                    opacity: 0.12
                }

                SharedUi.SettingRow {
                    theme: page.theme
                    label: network.enterpriseManual ? "Other network" : network.enterpriseSsid
                    detail: "Enterprise (802.1X) sign-in, for example eduroam"
                }

                Loader {
                    width: parent.width
                    active: page.enterpriseUnlisted

                    sourceComponent: EnterpriseForm {
                        theme: page.theme
                        ssid: network.enterpriseSsid
                        ssidEditable: network.enterpriseManual
                        busy: network.enterpriseBusy
                        error: network.enterpriseError
                        onSubmitted: (request) => network.connectEnterprise(request)
                        onCancelled: network.closeEnterprise()
                    }
                }
            }

            Text {
                font.family: "Inter"
                width: parent.width
                height: 44
                visible: network.wifiEnabled && network.networks.length === 0 && !network.scanning
                text: "No networks in range."
                textFormat: Text.PlainText
                color: page.muted
                font.pixelSize: 12
                verticalAlignment: Text.AlignVCenter
            }
        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            visible: network.available
            title: "Saved connections"
            description: "Every network profile NetworkManager remembers. Open one to set a fixed address or your own DNS servers."
            status: network.loading && !network.loaded ? "Loading…" : ""

            Repeater {
                // A modell a profilok UUID-ja (szoveg, ertek szerint
                // osszevetve): egy frissites a meglevo sort -- es a nyitott
                // szerkesztot a beirt ertekekkel -- megtartja, nem epiti ujra.
                model: ScriptModel {
                    values: network.connections.map((connection) => connection.uuid)
                }

                Column {
                    id: entry

                    required property string modelData

                    readonly property var connection: page.connectionFor(modelData, network.connections)
                    readonly property bool editing: network.editingUuid === modelData
                    readonly property bool busy: network.busyUuid === modelData

                    width: parent.width

                    Rectangle {
                        width: parent.width
                        height: 1
                        visible: entry.y > 0
                        color: page.muted
                        opacity: 0.12
                    }

                    ExpandableRow {
                        theme: page.theme
                        label: entry.connection.name
                        detail: page.connectionDetail(entry.connection)
                        expanded: entry.editing
                        actionsWidth: 120
                        onToggleRequested: network.openEditor(entry.modelData)

                        SharedUi.ActionButton {
                            theme: page.theme
                            enabled: network.busyUuid === ""
                            label: entry.busy ? "Wait…" : (entry.connection.active ? "Disconnect" : "Connect")
                            accessibleName: (entry.connection.active ? "Disconnect " : "Connect ") + entry.connection.name
                            onClicked: {
                                if (entry.connection.active) network.deactivate(entry.modelData)
                                else network.activate(entry.modelData)
                            }
                        }
                    }

                    Loader {
                        width: parent.width
                        active: entry.editing
                        visible: active

                        sourceComponent: ConnectionEditor {
                            theme: page.theme
                            controller: network
                            connection: entry.connection
                            confirmingForget: page.confirmingForget === entry.modelData
                            onForgetRequested: {
                                if (page.confirmingForget !== entry.modelData) {
                                    page.confirmingForget = entry.modelData
                                    forgetDisarm.restart()
                                    return
                                }
                                page.confirmingForget = ""
                                forgetDisarm.stop()
                                network.forget(entry.modelData)
                            }
                        }
                    }
                }
            }

            Text {
                font.family: "Inter"
                width: parent.width
                height: 44
                visible: network.loaded && network.connections.length === 0 && network.error === ""
                text: "NetworkManager has no saved connections."
                textFormat: Text.PlainText
                color: page.muted
                font.pixelSize: 12
                verticalAlignment: Text.AlignVCenter
            }
        }

        Text {
            font.family: "Inter"
            width: parent.width
            visible: network.error !== ""
            text: network.error
            textFormat: Text.PlainText
            color: page.warning
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }
    }
}
