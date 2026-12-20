import QtQuick
import "." as ConnectivityUi
import "../../ui" as SharedUi

// Wi-Fi half of the connectivity panel. It only asks the backend to scan while
// `active`, so the tab that is not on screen costs nothing.
Item {
    id: networkPanel

    property var theme: null
    property var backend: null
    property var statusController: null
    property bool active: false
    readonly property alias wifiEnabled: controller.wifiEnabled
    readonly property alias radioBusy: controller.radioBusy
    readonly property alias scanning: controller.scanning
    readonly property alias connecting: controller.connecting
    property bool selectedSecure: false
    readonly property alias busySsid: controller.busySsid
    property string selectedSsid: ""
    property alias errorMessage: controller.errorMessage
    readonly property alias networks: controller.networks
    readonly property alias wifiAvailable: controller.wifiAvailable
    readonly property int passwordDrawerHeight: 84
    // Az allapotsor (44) es alatta a forgalomsav (8 + 40); Wi-Fi kartyaval az
    // elvalaszto (25), a csoportcim (28 + 8) es legfeljebb ot sor, a
    // kivalasztott halozatnal pedig a sora ala nyilo jelszolap.
    readonly property bool showTrace: connected && statusController && statusController.device !== ""
    readonly property int listHeight: Math.max(64, Math.min(networks.length, 5) * 56) + (selectedSsid !== "" ? passwordDrawerHeight : 0)
    readonly property int preferredHeight: 44 + (showTrace ? 48 : 0) + (wifiAvailable ? 61 + listHeight : 0)
    // A kivalasztott halozat jelszava; a mezo a halozat sora alatt van.
    property string password: ""
    readonly property string panelBg: theme ? theme.background : "#15110f"
    readonly property string panelFg: theme ? theme.foreground : "#f1e7d0"
    readonly property string panelAccent: theme ? theme.accent : "#d7472f"
    readonly property string mutedFg: theme && theme.muted ? theme.muted : "#9f8f7c"
    readonly property string inkBg: theme && theme.surface ? theme.surface : "#1b1613"
    readonly property bool connected: statusController ? statusController.connected : false
    readonly property bool ethernet: statusController ? statusController.connectionType === "ethernet" : false

    signal closeRequested()
    signal advancedRequested(string ssid)

    function signalIcon(signal) {
        if (signal >= 75)
            return "󰤨";

        if (signal >= 50)
            return "󰤥";

        if (signal >= 25)
            return "󰤢";

        return "󰤟";
    }

    function chooseNetwork(network) {
        errorMessage = "";
        password = "";
        if (selectedSsid === network.ssid) {
            selectedSsid = "";
            return ;
        }
        selectedSecure = network.secure;
        selectedSsid = network.ssid;
    }

    function connectSelected() {
        if (selectedSsid === "" || connecting)
            return ;
        controller.connectNetwork(selectedSsid, selectedSecure, password);
    }

    function disconnectNetwork(network) {
        controller.disconnectNetwork(network);
    }

    function openAdvancedSettings(ssid) {
        controller.openAdvancedSettings(ssid);
    }

    function toggleWifi() {
        controller.toggleWifi();
    }

    onActiveChanged: {
        if (active) {
            controller.refresh();
        } else {
            selectedSsid = "";
            password = "";
            errorMessage = "";
        }
    }

    Column {
        anchors.fill: parent

        SharedUi.StatusRow {
            width: parent.width
            theme: networkPanel.theme
            active: networkPanel.connected
            glyph: networkPanel.ethernet ? "󰈀" : (networkPanel.connected ? "󰤨" : "󰤭")
            title: networkPanel.connected
                ? (networkPanel.ethernet ? "Ethernet" : statusController.connectionName)
                : "Not connected"
            subtitle: {
                var parts = [];
                if (statusController && statusController.device !== "")
                    parts.push(statusController.device);

                if (statusController && statusController.lanIp !== "")
                    parts.push(statusController.lanIp);

                return parts.length > 0 ? parts.join(", ") : (networkPanel.connected ? "No address yet" : "");
            }
        }

        Item {
            width: 1
            height: 8
            visible: networkPanel.showTrace
        }

        ConnectivityUi.ThroughputTrace {
            width: parent.width
            visible: networkPanel.showTrace
            theme: networkPanel.theme
            throughput: throughput
        }

        SharedUi.GroupDivider {
            width: parent.width
            visible: networkPanel.wifiAvailable
            theme: networkPanel.theme
        }

        SharedUi.SectionBar {
            width: parent.width
            visible: networkPanel.wifiAvailable
            theme: networkPanel.theme
            sentenceCase: true
            title: "Wi-Fi networks"
            detail: !wifiEnabled ? "" : (scanning ? "Scanning…" : (networks.length > 0 ? String(networks.length) : ""))

            SharedUi.HeaderChip {
                theme: networkPanel.theme
                label: "Refresh"
                enabled: wifiEnabled && !scanning
                accessibleName: qsTr("Refresh Wi-Fi networks")
                onClicked: controller.refresh()
            }

        }

        Item {
            width: 1
            height: 8
            visible: networkPanel.wifiAvailable
        }

        Item {
            width: parent.width
            height: networkPanel.listHeight
            visible: networkPanel.wifiAvailable

            Text {
                font.family: "Inter"
                anchors.centerIn: parent
                width: parent.width - 32
                visible: !wifiEnabled || (!scanning && networks.length === 0)
                text: wifiEnabled ? "No networks in range. Refresh to scan again." : "Turn on Wi-Fi to see networks."
                color: mutedFg
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }

            Flickable {
                id: networkFlick

                anchors.fill: parent
                visible: wifiEnabled && networks.length > 0
                contentHeight: networkColumn.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: networkColumn

                    width: parent.width
                    spacing: 4

                    Repeater {
                        model: networks

                        // A sor, alatta a kivalasztaskor lenyilo jelszolappal. A
                        // lap a sorhoz tartozik, igy a popup novekedesevel egyutt,
                        // a helyen nyilik le, nem a lista aljan.
                        Column {
                            id: networkEntry

                            required property var modelData
                            readonly property bool chosen: networkPanel.selectedSsid === modelData.ssid

                            width: networkColumn.width

                            function revealDrawer() {
                                var bottom = networkEntry.y + networkEntry.height
                                if (bottom > networkFlick.contentY + networkFlick.height)
                                    networkFlick.contentY = Math.min(bottom - networkFlick.height,
                                        Math.max(0, networkFlick.contentHeight - networkFlick.height))
                            }

                            onChosenChanged: {
                                if (!chosen)
                                    return ;
                                revealTimer.restart();
                            }

                            Timer {
                                id: revealTimer

                                interval: 240
                                onTriggered: networkEntry.revealDrawer()
                            }

                            SharedUi.ListRow {
                                width: parent.width
                                theme: networkPanel.theme
                                glyph: networkPanel.signalIcon(networkEntry.modelData.signal)
                                title: networkEntry.modelData.ssid
                                subtitle: networkEntry.modelData.active
                                    ? "Connected, " + networkEntry.modelData.signal + "% signal"
                                    : (networkEntry.modelData.secure ? networkEntry.modelData.security : "Open network") + ", " + networkEntry.modelData.signal + "% signal"
                                trailing: networkEntry.modelData.active
                                    ? (networkPanel.busySsid === networkEntry.modelData.ssid ? "Wait…" : "Disconnect")
                                    : (networkEntry.modelData.enterprise ? "Sign in" : (networkEntry.chosen ? (networkPanel.connecting ? "Connecting…" : "Cancel") : "Connect"))
                                active: networkEntry.modelData.active
                                selected: networkEntry.chosen
                                accessibleName: networkEntry.modelData.active
                                    ? qsTr("Disconnect from %1").arg(networkEntry.modelData.ssid)
                                    : qsTr("Select %1").arg(networkEntry.modelData.ssid)
                                onClicked: {
                                    if (networkEntry.modelData.active)
                                        networkPanel.disconnectNetwork(networkEntry.modelData);
                                    else if (networkEntry.modelData.enterprise)
                                        networkPanel.openAdvancedSettings(networkEntry.modelData.ssid);
                                    else
                                        networkPanel.chooseNetwork(networkEntry.modelData);
                                }
                            }

                            Item {
                                id: drawer

                                width: parent.width
                                height: networkEntry.chosen ? networkPanel.passwordDrawerHeight - 4 : 0
                                visible: height > 0
                                clip: true

                                Behavior on height {
                                    NumberAnimation {
                                        duration: 220
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                // A jelszourlap csak a kivalasztott halozatnal peldanyosul,
                                // ne hozzon letre 30 rejtett SearchField-et egy Wi-Fi keresessel.
                                Loader {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.topMargin: 4
                                    height: networkPanel.passwordDrawerHeight - 8
                                    active: networkEntry.chosen || drawer.height > 0
                                    sourceComponent: Component {
                                        Rectangle {
                                            radius: 10
                                            color: inkBg

                                            Column {
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                spacing: 4

                                                Row {
                                                    width: parent.width
                                                    height: 36
                                                    spacing: 8

                                                    SharedUi.SearchField {
                                                        id: passwordField

                                                        width: parent.width - connectChip.width - parent.spacing
                                                        height: parent.height
                                                        enabled: networkEntry.modelData.secure
                                                        opacity: networkEntry.modelData.secure ? 1 : 0.7
                                                        indicator: ""
                                                        inputLeftMargin: 12
                                                        inputVerticalPadding: 8
                                                        echoMode: TextInput.Password
                                                        placeholder: networkEntry.modelData.secure ? "Wi-Fi password" : "No password required"
                                                        foreground: panelFg
                                                        accent: panelAccent
                                                        muted: mutedFg
                                                        surface: panelBg
                                                        Component.onCompleted: {
                                                            if (networkEntry.chosen && networkEntry.modelData.secure)
                                                                Qt.callLater(passwordField.forceInputFocus)
                                                        }
                                                        onTextEdited: (text) => networkPanel.password = text
                                                        onKeyPressed: (event) => {
                                                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                                                networkPanel.connectSelected();
                                                                event.accepted = true;
                                                            } else if (event.key === Qt.Key_Escape) {
                                                                networkPanel.chooseNetwork(networkEntry.modelData);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                    }

                                                    SharedUi.HeaderChip {
                                                        id: connectChip

                                                        width: 104
                                                        height: parent.height
                                                        theme: networkPanel.theme
                                                        emphasized: true
                                                        enabled: !connecting
                                                        label: connecting ? "Connecting…" : "Connect"
                                                        accessibleName: qsTr("Connect to %1").arg(networkEntry.modelData.ssid)
                                                        onClicked: networkPanel.connectSelected()
                                                    }
                                                }

                                                Text {
                                                    font.family: "Inter"
                                                    width: parent.width
                                                    text: errorMessage !== "" ? errorMessage : "Esc cancels"
                                                    textFormat: Text.PlainText
                                                    color: errorMessage !== "" ? panelAccent : mutedFg
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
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

    ThroughputController {
        id: throughput

        active: networkPanel.active
        device: statusController ? statusController.device : ""
    }

    NetworkController {
        id: controller
        backend: networkPanel.backend
        statusController: networkPanel.statusController
        active: networkPanel.active
        onConnectionSucceeded: {
            networkPanel.selectedSsid = "";
            networkPanel.password = "";
        }
        onAdvancedSettingsOpened: (ssid) => {
            networkPanel.closeRequested();
            networkPanel.advancedRequested(ssid);
        }
    }

}
