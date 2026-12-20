pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../ui" as SharedUi

// "Megnyitas ezzel": az xdg-desktop-portal AppChooser kerdese (lasd
// PortalController). Az alkalmazas az ajanlott programok desktop ID-jat kuldi;
// a nevet es az ikont a telepitett .desktop fajlokbol vesszuk. A legutobb
// valasztott program elore ki van jelolve.
//
// Billentyuzet: nyilak, Enter (megnyitas), Esc (megse).
PanelWindow {
    id: window

    required property var agent
    property var theme: null
    property var screenProvider: null

    readonly property var request: agent && agent.dialog === "appChooser" ? agent.request : null
    readonly property bool opened: request !== null
    readonly property var choices: request && request.choices ? request.choices : []
    readonly property bool busy: agent ? agent.busy : false

    readonly property string panelBg: theme ? theme.background : "#11130f"
    readonly property string panelFg: theme ? theme.foreground : "#e8ddc7"
    readonly property string mutedFg: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string warningFg: theme && theme.warning ? theme.warning : "#c9693f"

    readonly property string requesterName: nameFor(request ? request.appId : "")
    readonly property string subject: {
        if (!request) return ""
        if (request.filename) return request.filename
        if (request.uri) {
            var uri = String(request.uri)
            var tail = uri.substring(uri.lastIndexOf("/") + 1)
            return decodeURIComponent(tail !== "" ? tail : uri)
        }
        return request.contentType || ""
    }

    function entryFor(id) {
        // A values olvasasa fuggoseg: ha a desktop adatbazis kesobb tolt be, a nevek frissulnek.
        if (!id || !DesktopEntries.applications.values) return null
        return DesktopEntries.byId(id)
    }

    function nameFor(id) {
        var entry = entryFor(id)
        return entry && entry.name ? entry.name : (id || "")
    }

    function iconFor(id) {
        var entry = entryFor(id)
        return entry && entry.icon ? Quickshell.iconPath(entry.icon, true) : ""
    }

    function subtitleText() {
        var parts = []
        if (subject !== "") parts.push(subject)
        if (requesterName !== "") parts.push(requesterName)
        return parts.join(" · ")
    }

    function resetForRequest() {
        var next = agent ? agent.request : null
        if (!next || next.dialog !== "appChooser") return
        var list = next.choices || []
        var index = list.indexOf(next.lastChoice)
        appList.currentIndex = index >= 0 ? index : (list.length > 0 ? 0 : -1)
        appList.positionViewAtIndex(Math.max(0, appList.currentIndex), ListView.Contain)
        focusTimer.restart()
    }

    function choose(index) {
        if (!agent || index < 0 || index >= choices.length) return
        agent.respond({ "choice": choices[index] })
    }

    function cancel() {
        if (agent) agent.cancel()
    }

    visible: opened
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.namespace: "quickshell.app-chooser"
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
        onTriggered: appList.forceActiveFocus()
    }

    Rectangle {
        anchors.fill: parent
        color: window.panelBg
        opacity: 0.72
    }

    MouseArea {
        anchors.fill: parent
        enabled: window.opened
        onClicked: window.cancel()
    }

    Item {
        id: content

        anchors.centerIn: parent
        width: Math.min(480, window.width - 32)
        height: Math.min(body.implicitHeight + 32, window.height - 32)

        Keys.onEscapePressed: window.cancel()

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
                    title: "Open with"
                    subtitle: window.subtitleText()
                }

                ListView {
                    id: appList

                    width: parent.width
                    height: Math.min(contentHeight, 6 * 48)
                    visible: window.choices.length > 0
                    clip: true
                    spacing: 4
                    boundsBehavior: Flickable.StopAtBounds
                    model: window.choices
                    keyNavigationEnabled: true
                    highlightFollowsCurrentItem: false

                    Keys.onReturnPressed: window.choose(currentIndex)
                    Keys.onEnterPressed: window.choose(currentIndex)
                    Keys.onEscapePressed: window.cancel()

                    delegate: SharedUi.ListRow {
                        id: appRow

                        required property string modelData
                        required property int index

                        width: appList.width
                        implicitHeight: 48
                        theme: window.theme
                        focusable: false
                        glyph: "󰀻"
                        iconSource: window.iconFor(modelData)
                        iconBare: true
                        title: window.nameFor(modelData)
                        subtitle: modelData === (window.request ? window.request.lastChoice : "") ? "Last used" : ""
                        selected: appList.currentIndex === index
                        onClicked: {
                            if (appList.currentIndex === index) {
                                window.choose(index)
                                return
                            }
                            appList.currentIndex = index
                            appList.forceActiveFocus()
                        }
                    }
                }

                Text {
                    width: parent.width
                    visible: window.choices.length === 0
                    text: "No installed application can open this."
                    textFormat: Text.PlainText
                    color: window.mutedFg
                    font.family: "Inter"
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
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
                        text: "Esc cancel   ↵ open"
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
                            label: "Cancel"
                            onClicked: window.cancel()
                        }

                        SharedUi.ActionButton {
                            theme: window.theme
                            primary: true
                            enabled: !window.busy && appList.currentIndex >= 0 && window.choices.length > 0
                            label: "Open"
                            onClicked: window.choose(appList.currentIndex)
                        }
                    }
                }
            }
        }
    }
}
