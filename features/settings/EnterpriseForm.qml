pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// Bejelentkezes egy 802.1X (WPA-Enterprise) Wi-Fi halozatba, pl. eduroam. A
// mezok sorrendje es alapertekei a telefonos utmutatokat kovetik: PEAP,
// automatikus Phase 2, a tanusitvany nem ellenorzott. A beirt adatok a backend
// `network.connectEnterprise` hivasaval mennek tovabb, ami siker utan menti
// a profilt -- a kovetkezo csatlakozas mar nem kerdez.
Column {
    id: form

    property var theme: null
    property string ssid: ""
    // Kezzel felvett (rejtett vagy meg nem latott) halozat: a nev is mezo.
    property bool ssidEditable: false
    property bool busy: false
    property string error: ""

    property string draftSsid: ssid
    property string eap: "peap"
    property string phase2: ""
    property string caMode: "none"
    property string caCert: ""
    property string domain: ""
    property string identity: ""
    property string anonymousIdentity: ""
    property string password: ""

    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string warning: theme && theme.warning ? theme.warning : "#c9693f"
    readonly property bool complete: draftSsid.trim() !== "" && identity.trim() !== "" && password !== ""
        && (caMode !== "file" || caCert.trim() !== "")
    readonly property var phase2Model: eap === "ttls"
        ? [{ "label": "PAP", "value": "pap" }, { "label": "MSCHAPv2", "value": "mschapv2" },
           { "label": "MSCHAP", "value": "mschap" }, { "label": "CHAP", "value": "chap" },
           { "label": "GTC", "value": "gtc" }, { "label": "MD5", "value": "md5" }]
        : [{ "label": "Automatic", "value": "" }, { "label": "MSCHAPv2", "value": "mschapv2" },
           { "label": "GTC", "value": "gtc" }, { "label": "MD5", "value": "md5" }]

    signal submitted(var request)
    signal cancelled()

    function setEap(value) {
        eap = value
        // A ket modszer belso hitelesitesei csak reszben fedik egymast.
        var allowed = phase2Model.map((entry) => entry.value)
        if (allowed.indexOf(phase2) < 0) phase2 = value === "ttls" ? "mschapv2" : ""
    }

    function submit() {
        if (!complete || busy) return
        submitted({
            "ssid": draftSsid.trim(),
            "eap": eap,
            "phase2": phase2,
            "identity": identity.trim(),
            "anonymousIdentity": anonymousIdentity.trim(),
            "password": password,
            "caMode": caMode,
            "caCert": caCert.trim(),
            "domain": domain.trim(),
            "hidden": ssidEditable
        })
    }

    width: parent ? parent.width : 0
    leftPadding: 16
    bottomPadding: 8

    Column {
        width: form.width - form.leftPadding

        SharedUi.SettingRow {
            theme: form.theme
            visible: form.ssidEditable
            label: "Network name"

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                placeholder: "eduroam"
                value: form.draftSsid
                onEdited: (text) => form.draftSsid = text
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            label: "EAP method"

            SharedUi.SettingSelect {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                model: [{ "label": "PEAP", "value": "peap" }, { "label": "TTLS", "value": "ttls" }]
                value: form.eap
                onActivated: (value) => form.setEap(value)
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            label: "Phase 2 authentication"
            description: "Leave it on Automatic. If sign-in fails, MSCHAPv2 is the usual fix."

            SharedUi.SettingSelect {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                model: form.phase2Model
                value: form.phase2
                onActivated: (value) => form.phase2 = value
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            label: "CA certificate"
            description: "Checking the server certificate keeps your password from going to a fake access point. Many eduroam guides say not to validate."

            SharedUi.SettingSelect {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                model: [{ "label": "Do not validate", "value": "none" },
                    { "label": "System certificates", "value": "system" },
                    { "label": "Certificate file", "value": "file" }]
                value: form.caMode
                onActivated: (value) => form.caMode = value
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            visible: form.caMode === "file"
            label: "Certificate file"

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                placeholder: "~/Downloads/ca.pem"
                value: form.caCert
                onEdited: (text) => form.caCert = text
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            visible: form.caMode !== "none"
            label: "Domain"
            description: "The server certificate must belong to this domain, for example example.edu."

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                placeholder: "Optional"
                value: form.domain
                onEdited: (text) => form.domain = text
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            label: "Identity"

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                placeholder: "user@example.edu"
                value: form.identity
                onEdited: (text) => form.identity = text
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            label: "Anonymous identity"
            description: "Leave it empty unless your institution's guide gives one."

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                placeholder: "Optional"
                value: form.anonymousIdentity
                onEdited: (text) => form.anonymousIdentity = text
            }
        }

        SharedUi.SettingRow {
            theme: form.theme
            label: "Password"

            TextSetting {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                theme: form.theme
                secret: true
                value: form.password
                onEdited: (text) => form.password = text
            }
        }

        Text {
            font.family: "OpenMono Kinky"
            width: parent.width
            topPadding: 4
            visible: form.error !== ""
            text: form.error
            textFormat: Text.PlainText
            color: form.warning
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        Item {
            width: parent.width
            height: 52

            Text {
                font.family: "OpenMono Kinky"
                anchors.left: parent.left
                anchors.right: buttons.left
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                visible: form.busy
                text: "Signing in, this can take half a minute…"
                textFormat: Text.PlainText
                color: form.muted
                font.pixelSize: 11
                elide: Text.ElideRight
            }

            Row {
                id: buttons

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                SharedUi.ActionButton {
                    theme: form.theme
                    enabled: !form.busy
                    label: "Cancel"
                    onClicked: form.cancelled()
                }

                SharedUi.ActionButton {
                    theme: form.theme
                    primary: true
                    enabled: form.complete && !form.busy
                    label: form.busy ? "Connecting…" : "Connect"
                    onClicked: form.submit()
                }
            }
        }
    }
}
