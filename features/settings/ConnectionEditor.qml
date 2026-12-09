pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// Egy mentett halozati profil szerkesztoje a Network oldalon, a profil sora
// alatt kinyitva. Az automatikus csatlakozas azonnal ervenybe lep; a cim es a
// DNS piszkozat, amit a Save kuld el egyszerre -- egy felig beirt kezi cim ne
// bontsa a kapcsolatot.
Column {
    id: editor

    property var theme: null
    property var controller: null
    property var connection: null
    property bool confirmingForget: false

    readonly property var details: controller ? controller.details : null
    readonly property bool ready: details !== null && details !== undefined
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"

    // A piszkozat. A betoltott profilbol indul, es mentes utan ujratoltodik.
    property string draftMethod: "auto"
    property string draftAddress: ""
    property string draftGateway: ""
    // "auto": a halozattol kapott DNS; "custom": a `draftDns` szerverei.
    property string draftDnsMode: "auto"
    property string draftDns: ""

    // A mentett ertekek. Kozvetlenul a `details`-bol szamolva, nem kulon
    // bindingekbol: az `onDetailsChanged` kezelo meg a regi binding-erteket
    // latta volna, es a piszkozat uresre allt (a mezoben "Automatic" latszott a
    // mentett DNS helyett).
    readonly property var saved: savedFrom(details)
    readonly property bool dirty: ready && (draftMethod !== saved.method
        || (draftMethod === "manual" && (draftAddress.trim() !== saved.address || draftGateway.trim() !== saved.gateway))
        || draftDnsMode !== saved.dnsMode
        || (draftDnsMode === "custom" && normalizedDns(draftDns) !== normalizedDns(saved.dns)))
    readonly property bool valid: draftDnsMode !== "custom" || normalizedDns(draftDns) !== ""

    signal forgetRequested()

    function savedFrom(data) {
        if (!data) return { "method": "auto", "address": "", "gateway": "", "dnsMode": "auto", "dns": "" }
        return {
            "method": data.ipv4Method === "manual" ? "manual" : "auto",
            "address": data.addresses.length > 0 ? data.addresses[0] : "",
            "gateway": data.gateway || "",
            "dnsMode": data.dns.length > 0 ? "custom" : "auto",
            "dns": data.dns.join(", ")
        }
    }

    function normalizedDns(text) {
        return (text || "").split(/[\s,]+/).filter((part) => part !== "").join(",")
    }

    function resetDraft() {
        var values = savedFrom(details)
        draftMethod = values.method
        draftAddress = values.address
        draftGateway = values.gateway
        draftDnsMode = values.dnsMode
        draftDns = values.dns
    }

    function save() {
        var changes = {
            "ipv4Method": draftMethod,
            "dns": draftDnsMode === "custom" ? normalizedDns(draftDns) : ""
        }
        if (draftMethod === "manual") {
            changes.address = draftAddress.trim()
            changes.gateway = draftGateway.trim()
        }
        controller.configure(changes)
    }

    // Automatikus modban a sor alatt az latszik, amit a halozat most ad. Ha a
    // piszkozat mar elter a mentettol, a mostani ertek felrevezeto volna.
    function networkProvided(draftMode, savedMode, values) {
        if (!ready || draftMode !== "auto") return ""
        if (savedMode !== "auto") return "Takes effect after saving"
        return values.length > 0 ? "From the network: " + values.join(", ") : "The network gives none right now"
    }

    function addressSummary() {
        if (!ready) return []
        var parts = details.currentAddresses.slice()
        if (details.currentGateway !== "") parts.push("gateway " + details.currentGateway)
        return parts
    }

    // Nem a `ready`-t nezzuk: a valtozaskezelo futasakor az meg a regi erteket
    // adhatja, es a piszkozat sosem toltodne be.
    onDetailsChanged: if (details) resetDraft()
    Component.onCompleted: if (details) resetDraft()

    width: parent ? parent.width : 0
    leftPadding: 16
    bottomPadding: 8

    Text {
        font.family: "OpenMono Kinky"
        width: editor.width - editor.leftPadding
        height: 44
        visible: !editor.ready
        text: editor.controller && editor.controller.detailsLoading ? "Reading the connection settings…" : ""
        textFormat: Text.PlainText
        color: editor.muted
        font.pixelSize: 12
        verticalAlignment: Text.AlignVCenter
    }

    Column {
        width: editor.width - editor.leftPadding
        visible: editor.ready

        SharedUi.SettingRow {
            theme: editor.theme
            label: "Connect automatically"
            enabled: !editor.controller.saving

            SharedUi.SettingToggle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                theme: editor.theme
                checked: editor.ready && editor.details.autoconnect
                onToggled: (value) => editor.controller.configure({ "autoconnect": value })
            }
        }

        SharedUi.SettingRow {
            theme: editor.theme
            label: "IPv4 address"
            visible: editor.connection && editor.connection.kind !== "vpn"
            detail: editor.networkProvided(editor.draftMethod, editor.saved.method, editor.addressSummary())

            SharedUi.SettingSelect {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: editor.theme
                model: [{ "label": "Automatic (DHCP)", "value": "auto" }, { "label": "Manual", "value": "manual" }]
                value: editor.draftMethod
                onActivated: (value) => editor.draftMethod = value
            }
        }

        SharedUi.SettingRow {
            theme: editor.theme
            label: "Address"
            description: "The address with its prefix length, for example 192.168.1.20/24."
            visible: editor.draftMethod === "manual"

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: editor.theme
                placeholder: "192.168.1.20/24"
                value: editor.draftAddress
                onEdited: (text) => editor.draftAddress = text
            }
        }

        SharedUi.SettingRow {
            theme: editor.theme
            label: "Gateway"
            visible: editor.draftMethod === "manual"

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: editor.theme
                placeholder: "192.168.1.1"
                value: editor.draftGateway
                onEdited: (text) => editor.draftGateway = text
            }
        }

        SharedUi.SettingRow {
            theme: editor.theme
            label: "DNS servers"
            detail: editor.networkProvided(editor.draftDnsMode, editor.saved.dnsMode, editor.ready ? editor.details.currentDns : [])

            SharedUi.SettingSelect {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: editor.theme
                model: [{ "label": "Automatic", "value": "auto" }, { "label": "Custom", "value": "custom" }]
                value: editor.draftDnsMode
                onActivated: (value) => editor.draftDnsMode = value
            }
        }

        SharedUi.SettingRow {
            theme: editor.theme
            label: "Custom servers"
            description: "Separate several servers with commas, for example 1.1.1.1, 9.9.9.9."
            visible: editor.draftDnsMode === "custom"

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: editor.theme
                placeholder: "1.1.1.1, 9.9.9.9"
                value: editor.draftDns
                onEdited: (text) => editor.draftDns = text
            }
        }

        SharedUi.SettingRow {
            theme: editor.theme
            label: "Hardware address"
            visible: editor.ready && (editor.details.hardwareAddress || "") !== ""
            detail: editor.ready ? (editor.details.hardwareAddress || "") : ""
            controlWidth: 0
        }

        Item {
            width: parent.width
            height: 52

            SharedUi.ActionButton {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                theme: editor.theme
                destructive: true
                label: editor.confirmingForget ? "Confirm forget" : "Forget"
                accessibleName: editor.connection ? "Forget " + editor.connection.name : "Forget"
                onClicked: editor.forgetRequested()
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                SharedUi.ActionButton {
                    theme: editor.theme
                    visible: editor.dirty
                    label: "Revert"
                    // A fokuszban levo mezo nem veszi at kivulrol az erteket:
                    // elobb elvesszuk tole a fokuszt.
                    onClicked: {
                        editor.forceActiveFocus()
                        editor.resetDraft()
                    }
                }

                SharedUi.ActionButton {
                    theme: editor.theme
                    primary: true
                    enabled: editor.dirty && editor.valid && !editor.controller.saving
                    label: editor.controller.saving ? "Saving…" : "Save"
                    onClicked: editor.save()
                }
            }
        }
    }
}
