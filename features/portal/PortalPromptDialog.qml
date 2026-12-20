pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../ui" as SharedUi

// Az xdg-desktop-portal rovid kerdesei egy ablakban (lasd PortalController):
//
//   access     engedelykeres (pl. kamera, hatterben futas); megadas vagy elutasitas
//   account    a felhasznalo neve es kepe egy alkalmazasnak
//   launcher   indito vagy webalkalmazas telepitese, szerkesztheto nevvel
//   wallpaper  hatterkep elonezete, mielott beallitjuk
//
// Az alkalmazas addig var, amig nincs valasz. Esc vagy Megse: elutasitas.
PanelWindow {
    id: window

    required property var agent
    property var theme: null
    property var screenProvider: null

    readonly property var request: agent && kinds.indexOf(agent.dialog) >= 0 ? agent.request : null
    readonly property var kinds: ["access", "account", "launcher", "wallpaper"]
    readonly property bool opened: request !== null
    readonly property string kind: request ? request.dialog : ""
    readonly property bool busy: agent ? agent.busy : false
    readonly property var choices: kind === "access" && request.choices ? request.choices : []
    property var choiceValues: ({})

    readonly property string panelBg: theme ? theme.background : "#11130f"
    readonly property string panelFg: theme ? theme.foreground : "#e8ddc7"
    readonly property string panelAccent: theme ? theme.accent : "#b7372f"
    readonly property string mutedFg: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string inkBg: theme && theme.surface ? theme.surface : "#191b16"
    readonly property string warningFg: theme && theme.warning ? theme.warning : "#c9693f"

    readonly property string requesterName: {
        if (!request || !request.appId) return ""
        // A values olvasasa fuggoseg: kesobb betoltott desktop adatbazisnal is frissul.
        var entry = DesktopEntries.applications.values ? DesktopEntries.byId(request.appId) : null
        return entry && entry.name ? entry.name : request.appId
    }

    function titleText() {
        if (!request) return ""
        if (kind === "access") return request.title || "Allow access?"
        if (kind === "account") return "Share your details"
        if (kind === "launcher") return request.launcherType === 2 ? "Install web app" : "Install launcher"
        return "Set wallpaper"
    }

    function subtitleText() {
        if (kind === "access" && request && request.subtitle) return request.subtitle
        return requesterName !== "" ? requesterName : "An application"
    }

    function acceptText() {
        if (busy) return "Working…"
        if (kind === "access") return request.grantLabel || "Allow"
        if (kind === "account") return "Share"
        if (kind === "launcher") return "Install"
        return "Set wallpaper"
    }

    function rejectText() {
        if (kind === "access") return request.denyLabel || "Deny"
        return "Cancel"
    }

    function resetForRequest() {
        var next = agent ? agent.request : null
        if (!next || kinds.indexOf(next.dialog) < 0) return
        var values = {}
        var list = next.dialog === "access" && next.choices ? next.choices : []
        for (var i = 0; i < list.length; i++) values[list[i].id] = list[i].selected
        choiceValues = values
        nameField.text = next.dialog === "launcher" ? (next.name || "") : ""
        focusTimer.restart()
    }

    function focusInitial() {
        if (kind === "launcher" && request.editableName) {
            nameField.forceInputFocus()
            nameField.selectAll()
        } else {
            content.forceActiveFocus()
        }
    }

    function accept() {
        if (!agent || busy) return
        if (kind === "access") agent.respond({ "grant": true, "choices": choiceValues })
        else if (kind === "launcher") agent.respond({ "name": nameField.text.trim() })
        else agent.respond({})
    }

    function reject() {
        if (!agent) return
        // Az elutasitas is valasz: a valasztomezok erteke vele megy.
        if (kind === "access" && !busy) agent.respond({ "grant": false, "choices": choiceValues })
        else agent.cancel()
    }

    visible: opened
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell.portal-prompt"
    WlrLayershell.exclusiveZone: -1
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Connections {
        target: window.agent

        function onRequestIdChanged() {
            if (window.agent.requestId !== 0) Qt.callLater(window.resetForRequest)
        }
    }

    Component.onCompleted: {
        if (screenProvider) screen = screenProvider()
        resetForRequest()
    }

    Timer {
        id: focusTimer
        interval: 50
        onTriggered: window.focusInitial()
    }

    Rectangle {
        anchors.fill: parent
        color: window.panelBg
        opacity: 0.72
    }

    // Egy engedelykerest ne dontson el egy felrecsuszott kattintas.
    MouseArea {
        anchors.fill: parent
        enabled: window.opened
    }

    Item {
        id: content

        anchors.centerIn: parent
        width: Math.min(window.kind === "wallpaper" ? 560 : 440, window.width - 32)
        height: Math.min(body.implicitHeight + 32, window.height - 32)
        focus: window.opened

        Keys.onEscapePressed: window.reject()
        Keys.onReturnPressed: window.accept()
        Keys.onEnterPressed: window.accept()

        SharedUi.PopupFrame {
            anchors.fill: parent
            theme: window.theme
            attached: false
            edgeColor: window.agent && window.agent.error !== "" ? window.warningFg : Qt.rgba(1, 1, 1, 0.08)

            MouseArea {
                anchors.fill: parent
                onClicked: (mouse) => mouse.accepted = true
            }

            Column {
                id: body

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 12

                SharedUi.PopupHeader {
                    width: parent.width
                    theme: window.theme
                    title: window.titleText()
                    subtitle: window.subtitleText()
                }

                // access: a kerdes kifejtese.
                Text {
                    width: parent.width
                    visible: window.kind === "access" && text !== ""
                    text: window.request && window.kind === "access" ? (window.request.body || "") : ""
                    textFormat: Text.PlainText
                    color: window.panelFg
                    font.family: "Inter"
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }

                Column {
                    width: parent.width
                    visible: window.choices.length > 0
                    spacing: 4

                    Repeater {
                        model: window.choices

                        Item {
                            id: choiceItem

                            required property var modelData

                            readonly property bool boolean: !modelData.options || modelData.options.length === 0
                            readonly property string value: window.choiceValues[modelData.id] !== undefined
                                ? window.choiceValues[modelData.id]
                                : modelData.selected

                            function setValue(next) {
                                var values = {}
                                for (var key in window.choiceValues) values[key] = window.choiceValues[key]
                                values[choiceItem.modelData.id] = next
                                window.choiceValues = values
                            }

                            width: parent.width
                            height: 36

                            Text {
                                anchors.left: parent.left
                                anchors.right: choiceToggle.visible ? choiceToggle.left : choiceSelect.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: choiceItem.modelData.label
                                textFormat: Text.PlainText
                                color: window.panelFg
                                font.family: "Inter"
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }

                            SharedUi.SettingToggle {
                                id: choiceToggle

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: choiceItem.boolean
                                theme: window.theme
                                checked: choiceItem.value === "true"
                                accessibleName: choiceItem.modelData.label
                                onToggled: (value) => choiceItem.setValue(value ? "true" : "false")
                            }

                            SharedUi.SettingSelect {
                                id: choiceSelect

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !choiceItem.boolean
                                width: 180
                                theme: window.theme
                                accessibleName: choiceItem.modelData.label
                                model: {
                                    var out = []
                                    var options = choiceItem.modelData.options || []
                                    for (var i = 0; i < options.length; i++) out.push({ "label": options[i].label, "value": options[i].id })
                                    return out
                                }
                                value: choiceItem.value
                                onActivated: (value) => choiceItem.setValue(value)
                            }
                        }
                    }
                }

                // account: kep, nev, felhasznalonev.
                Row {
                    width: parent.width
                    visible: window.kind === "account"
                    spacing: 12

                    Rectangle {
                        width: 56
                        height: 56
                        radius: 28
                        color: window.inkBg
                        clip: true

                        Image {
                            id: avatar

                            anchors.fill: parent
                            source: window.kind === "account" && window.request.user ? window.request.user.image : ""
                            sourceSize: Qt.size(112, 112)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            visible: status === Image.Ready
                        }

                        SharedUi.IconGlyph {
                            anchors.centerIn: parent
                            visible: !avatar.visible
                            text: "󰀄"
                            iconSize: 24
                            color: window.mutedFg
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 68
                        spacing: 4

                        Text {
                            width: parent.width
                            text: window.kind === "account" && window.request.user ? window.request.user.name : ""
                            textFormat: Text.PlainText
                            color: window.panelFg
                            font.family: "Inter"
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: window.kind === "account" && window.request.user ? window.request.user.id : ""
                            textFormat: Text.PlainText
                            color: window.mutedFg
                            font.family: "Inter"
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                Text {
                    width: parent.width
                    visible: window.kind === "account" && text !== ""
                    text: window.kind === "account" ? (window.request.reason || "") : ""
                    textFormat: Text.PlainText
                    color: window.panelFg
                    font.family: "Inter"
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                }

                // launcher: ikon, szerkesztheto nev, cel.
                Row {
                    width: parent.width
                    visible: window.kind === "launcher"
                    spacing: 12

                    Item {
                        width: 48
                        height: 48
                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            id: launcherIcon

                            anchors.fill: parent
                            source: window.kind === "launcher" ? (window.request.icon || "") : ""
                            sourceSize: Qt.size(96, 96)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            visible: status === Image.Ready
                        }

                        SharedUi.IconGlyph {
                            anchors.centerIn: parent
                            visible: !launcherIcon.visible
                            text: "󰀻"
                            iconSize: 28
                            color: window.mutedFg
                        }
                    }

                    SharedUi.SearchField {
                        id: nameField

                        width: parent.width - 60
                        height: 40
                        anchors.verticalCenter: parent.verticalCenter
                        enabled: window.kind === "launcher" && window.request.editableName === true
                        opened: window.opened
                        indicator: ""
                        inputLeftMargin: 12
                        placeholder: "Name"
                        foreground: window.panelFg
                        accent: window.panelAccent
                        muted: window.mutedFg
                        surface: window.inkBg
                        onKeyPressed: (event) => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                window.accept()
                                event.accepted = true
                            } else if (event.key === Qt.Key_Escape) {
                                window.reject()
                                event.accepted = true
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    visible: window.kind === "launcher" && text !== ""
                    text: window.kind === "launcher" ? (window.request.target || "") : ""
                    textFormat: Text.PlainText
                    color: window.mutedFg
                    font.family: "Inter"
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                }

                // wallpaper: a kep elonezete.
                Rectangle {
                    width: parent.width
                    height: Math.round(width * 9 / 16)
                    visible: window.kind === "wallpaper"
                    radius: 8
                    color: window.inkBg
                    clip: true

                    Image {
                        id: wallpaperPreview

                        anchors.fill: parent
                        source: window.kind === "wallpaper" ? (window.request.image || "") : ""
                        sourceSize: Qt.size(1120, 630)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: wallpaperPreview.status === Image.Error
                        text: "The image could not be loaded."
                        textFormat: Text.PlainText
                        color: window.mutedFg
                        font.family: "Inter"
                        font.pixelSize: 12
                    }
                }

                Text {
                    width: parent.width
                    visible: window.agent !== null && window.agent.error !== ""
                    text: window.agent ? window.agent.error : ""
                    textFormat: Text.PlainText
                    color: window.warningFg
                    font.family: "Inter"
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }

                Item {
                    width: parent.width
                    height: 32

                    Text {
                        anchors.left: parent.left
                        anchors.right: buttons.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Esc " + window.rejectText().toLowerCase() + "   ↵ " + window.acceptText().toLowerCase()
                        textFormat: Text.PlainText
                        color: window.mutedFg
                        font.family: "Inter"
                        font.pixelSize: 9
                        elide: Text.ElideRight
                    }

                    Row {
                        id: buttons

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        SharedUi.ActionButton {
                            theme: window.theme
                            label: window.rejectText()
                            onClicked: window.reject()
                        }

                        SharedUi.ActionButton {
                            theme: window.theme
                            primary: true
                            enabled: !window.busy && (window.kind !== "launcher" || !window.request.editableName || nameField.text.trim() !== "")
                            label: window.acceptText()
                            onClicked: window.accept()
                        }
                    }
                }
            }
        }
    }
}
