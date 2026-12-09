import QtQuick

// A Network oldal backend-resze: Wi-Fi radio es elerheto halozatok, mentett
// NetworkManager profilok, es egy profil IPv4/DNS beallitasai. Az nmcli
// futtatasa a Rust `network` modul dolga; ez a kerdesek eletciklusat es az
// oldal allapotat tartja. Korabban ehhez a kcm_networkmanagement /
// nm-connection-editor nyilt meg.
Item {
    id: controller

    property var backend: null
    // A `network` topic aktiv kapcsolata (core/NetworkStatusController).
    property var status: null
    // Csak amig az oldal latszik: a Wi-Fi kereses es a profillista nem fut
    // a hatterben.
    property bool active: false

    property var connections: []
    property bool loading: false
    property bool loaded: false
    property string error: ""

    property bool wifiAvailable: false
    property bool wifiEnabled: false
    property var networks: []
    property bool scanning: false
    property bool radioBusy: false
    property string busyUuid: ""
    property string busySsid: ""

    // A szerkesztett profil (connectionDetails valasza) es a mentes allapota.
    property string editingUuid: ""
    property var details: null
    property bool detailsLoading: false
    property bool saving: false

    // A nyitott 802.1X bejelentkezes: a halozat neve, vagy kezi felvetelnel
    // ures nev `enterpriseManual`-lal.
    property string enterpriseSsid: ""
    property bool enterpriseManual: false
    property bool enterpriseBusy: false
    property string enterpriseError: ""

    readonly property bool available: backend !== null && backend.connected === true
    readonly property bool enterpriseOpen: enterpriseSsid !== "" || enterpriseManual

    width: 0
    height: 0
    visible: false

    // A regebbi daemon nem ismeri az uj metodusokat: ezt erthetoen mondjuk,
    // nem a nyers "unknown method" hibaval.
    function describeError(err, fallback) {
        if (err && err.code === "unknown_method")
            return "The running Vellum daemon is older than this shell. Run scripts/backend-install to update it."
        return err && err.message ? err.message : fallback
    }

    function refresh() {
        if (!available) {
            connections = []
            loading = false
            return
        }
        loading = true
        backend.call("network", "connections", {}, function(data, err) {
            controller.loading = false
            controller.loaded = true
            if (err) {
                controller.error = controller.describeError(err, "Saved connections could not be read.")
                return
            }
            var next = data && data.connections ? data.connections : []
            if (JSON.stringify(next) !== JSON.stringify(controller.connections)) controller.connections = next
        })
    }

    function scan() {
        if (!available || scanning) return
        scanning = true
        backend.call("network", "scan", {}, function(data, err) {
            controller.scanning = false
            if (err) {
                controller.networks = []
                controller.error = controller.describeError(err, "Could not scan Wi-Fi networks.")
                return
            }
            controller.wifiAvailable = data.wifiAvailable !== false
            controller.wifiEnabled = data.wifiEnabled === true
            controller.networks = data.networks || []
        })
    }

    function setWifiEnabled(enabled) {
        if (!available || radioBusy) return
        radioBusy = true
        error = ""
        backend.call("network", "setWifiEnabled", { "enabled": enabled }, function(data, err) {
            controller.radioBusy = false
            if (err) {
                controller.error = controller.describeError(err, "Could not change the Wi-Fi state.")
                return
            }
            controller.wifiEnabled = data.enabled === true
            if (!controller.wifiEnabled) controller.networks = []
            rescanTimer.restart()
        })
    }

    // Jelszot itt nem kerdezunk: ha kell, a NetworkManager a shell sajat
    // titok-agentjetol (NetworkSecretDialog) keri el.
    function connectWifi(network) {
        if (!available || busySsid !== "" || !network) return
        busySsid = network.ssid
        error = ""
        backend.call("network", "connect", { "ssid": network.ssid, "secure": false }, function(data, err) {
            controller.busySsid = ""
            if (err) controller.error = controller.describeError(err, "Could not connect to this network.")
            controller.scheduleRefresh()
        })
    }

    function disconnectWifi(network) {
        if (!available || busySsid !== "" || !network || !network.device) return
        busySsid = network.ssid
        error = ""
        backend.call("network", "disconnect", { "device": network.device }, function(data, err) {
            controller.busySsid = ""
            if (err) controller.error = controller.describeError(err, "Could not disconnect from this network.")
            controller.scheduleRefresh()
        })
    }

    // A halozat neven mentett Wi-Fi profil UUID-ja, vagy "".
    function savedWifiUuid(ssid) {
        for (var i = 0; i < connections.length; i++) {
            if (connections[i].kind === "wifi" && connections[i].name === ssid) return connections[i].uuid
        }
        return ""
    }

    function openEnterprise(ssid, manual) {
        if (enterpriseBusy) return
        enterpriseError = ""
        enterpriseSsid = ssid || ""
        enterpriseManual = manual === true
    }

    function toggleEnterprise(ssid) {
        if (!enterpriseManual && enterpriseSsid === ssid) closeEnterprise()
        else openEnterprise(ssid, false)
    }

    function closeEnterprise() {
        if (enterpriseBusy) return
        enterpriseSsid = ""
        enterpriseManual = false
        enterpriseError = ""
    }

    // `request`: a backend `connectEnterprise` parameterei (EnterpriseForm).
    function connectEnterprise(request) {
        if (!available || enterpriseBusy) return
        enterpriseBusy = true
        enterpriseError = ""
        backend.call("network", "connectEnterprise", request, function(data, err) {
            controller.enterpriseBusy = false
            if (err) {
                controller.enterpriseError = controller.describeError(err, "Could not sign in to this network.")
                return
            }
            controller.closeEnterprise()
            controller.scheduleRefresh()
        })
    }

    function runProfile(method, uuid, fallback) {
        if (!available || busyUuid !== "") return
        busyUuid = uuid
        error = ""
        backend.call("network", method, { "uuid": uuid }, function(data, err) {
            controller.busyUuid = ""
            if (err) controller.error = controller.describeError(err, fallback)
            if (method === "forget" && !err && controller.editingUuid === uuid) controller.closeEditor()
            controller.scheduleRefresh()
        })
    }

    function activate(uuid) { runProfile("activate", uuid, "The connection could not be started.") }
    function deactivate(uuid) { runProfile("deactivate", uuid, "The connection could not be stopped.") }
    function forget(uuid) { runProfile("forget", uuid, "The connection could not be removed.") }

    function openEditor(uuid) {
        if (editingUuid === uuid) {
            closeEditor()
            return
        }
        editingUuid = uuid
        details = null
        loadDetails()
    }

    function closeEditor() {
        editingUuid = ""
        details = null
    }

    function loadDetails() {
        if (!available || editingUuid === "") return
        var uuid = editingUuid
        detailsLoading = true
        backend.call("network", "connectionDetails", { "uuid": uuid }, function(data, err) {
            if (controller.editingUuid !== uuid) return
            controller.detailsLoading = false
            if (err) {
                controller.error = controller.describeError(err, "The connection settings could not be read.")
                return
            }
            controller.details = data
        })
    }

    // `changes`: a backend `configure` parameterei (autoconnect, ipv4Method,
    // address, gateway, dns), a uuid nelkul.
    function configure(changes) {
        if (!available || editingUuid === "" || saving) return
        var uuid = editingUuid
        var params = { "uuid": uuid }
        for (var key in changes) params[key] = changes[key]
        saving = true
        error = ""
        backend.call("network", "configure", params, function(data, err) {
            controller.saving = false
            if (err) controller.error = controller.describeError(err, "The connection settings could not be saved.")
            if (controller.editingUuid === uuid) controller.loadDetails()
            controller.scheduleRefresh()
        })
    }

    function scheduleRefresh() {
        refreshTimer.restart()
    }

    onActiveChanged: {
        if (!active) return
        refresh()
        scan()
    }
    onAvailableChanged: if (active) {
        refresh()
        scan()
    }

    // Az aktiv kapcsolat valtozasa (kabel ki/be, Wi-Fi csatlakozas) a profil-
    // es a halozatlistat is erinti.
    Connections {
        target: controller.status

        function onConnectionNameChanged() {
            if (controller.active) controller.scheduleRefresh()
        }

        function onConnectedChanged() {
            if (controller.active) controller.scheduleRefresh()
        }
    }

    Timer {
        id: refreshTimer

        interval: 600
        onTriggered: {
            controller.refresh()
            if (controller.wifiAvailable) controller.scan()
        }
    }

    Timer {
        id: rescanTimer

        interval: 500
        onTriggered: controller.scan()
    }
}
