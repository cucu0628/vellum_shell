pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../ui" as SharedUi

// A Welcome ablak: elso indulaskor bemutatkozik, kesobb azt mutatja, ha a
// rendszerbol hianyzik valami. Igazi xdg-toplevel, mint a settings app (a
// Hyprland szabalya a `hypr.prepare`-ben, a pontos cimre illeszkedik).
//
// Bal oldalt az elso lepesek (hatterkep, tema, gyorsbillentyuk), jobbra a
// `scripts/doctor` eredmenye: csak a teendok latszanak, a rendben levo elemek
// egy sorba csukva.
FloatingWindow {
    id: window

    required property var controller
    property var theme: null

    readonly property string background: theme ? theme.background : "#11130f"
    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#191b16"
    readonly property string warning: theme && theme.warning ? theme.warning : "#c9693f"

    property bool showPassed: false

    readonly property var quickActions: [{
        "id": "wallpaper",
        "glyph": "󰸉",
        "title": "Choose a wallpaper",
        "subtitle": "Images, or live scenes that follow music"
    }, {
        "id": "theme",
        "glyph": "󰏘",
        "title": "Pick a colour theme",
        "subtitle": "Shell, terminal, GTK apps and Neovim"
    }, {
        "id": "keybindings",
        "glyph": "󰌌",
        "title": "Learn the shortcuts",
        "subtitle": "Every key Hyprland has bound"
    }, {
        "id": "settings",
        "glyph": "󰒓",
        "title": "Open settings",
        "subtitle": "Displays, sound, bar and default apps"
    }]

    readonly property string summary: {
        if (!controller.loaded)
            return "Checking your system…";
        if (controller.failed)
            return "The setup check could not run.";
        if (controller.errorCount > 0)
            return controller.errorCount === 1 ? "1 required item is missing" : controller.errorCount + " required items are missing";
        if (controller.warningCount > 0)
            return "Ready · " + (controller.warningCount === 1 ? "1 optional feature is off" : controller.warningCount + " optional features are off");
        return "Everything is ready";
    }

    signal actionRequested(string action)
    signal closeRequested()

    function glyphFor(status) {
        switch (status) {
        case "error": return "󰅚";
        case "warning": return "󰀦";
        case "info": return "󰋽";
        }
        return "󰄬";
    }

    function glyphColorFor(status) {
        if (status === "error")
            return window.warning;
        if (status === "info" || status === "ok")
            return window.muted;
        return window.foreground;
    }

    title: "Welcome to Vellum"
    minimumSize: Qt.size(760, 560)
    implicitWidth: 920
    implicitHeight: 640
    color: background

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: window.closeRequested()

        // -- fejlec --------------------------------------------------------

        Row {
            id: header

            anchors.left: parent.left
            anchors.leftMargin: 32
            anchors.right: parent.right
            anchors.rightMargin: 32
            anchors.top: parent.top
            anchors.topMargin: 28
            spacing: 16

            SharedUi.ShellLogo {
                anchors.verticalCenter: parent.verticalCenter
                size: 40
                color: window.accent
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: header.width - 56
                spacing: 4

                Text {
                    width: parent.width
                    text: "Welcome to Vellum"
                    color: window.foreground
                    font.family: "OpenMono Kinky"
                    font.pixelSize: 26
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                Text {
                    font.family: "OpenMono Kinky"
                    width: parent.width
                    text: (window.controller.platformName !== "" ? window.controller.platformName + " · " : "") + window.summary
                    textFormat: Text.PlainText
                    color: window.muted
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }

        // -- bal hasab: elso lepesek ---------------------------------------

        Column {
            id: startColumn

            anchors.left: parent.left
            anchors.leftMargin: 24
            anchors.top: header.bottom
            anchors.topMargin: 24
            width: 296
            spacing: 4

            Text {
                font.family: "OpenMono Kinky"
                leftPadding: 10
                bottomPadding: 4
                text: "Get started"
                color: window.foreground
                font.pixelSize: 15
                font.weight: Font.Medium
            }

            Repeater {
                model: window.quickActions

                SharedUi.ListRow {
                    required property var modelData

                    width: startColumn.width
                    theme: window.theme
                    glyph: modelData.glyph
                    title: modelData.title
                    subtitle: modelData.subtitle
                    trailing: "Open"
                    onClicked: window.actionRequested(modelData.id)
                }
            }
        }

        // -- jobb hasab: allapot --------------------------------------------

        Item {
            id: statusPane

            anchors.left: startColumn.right
            anchors.leftMargin: 24
            anchors.right: parent.right
            anchors.rightMargin: 24
            anchors.top: header.bottom
            anchors.topMargin: 24
            anchors.bottom: footer.top
            anchors.bottomMargin: 16

            Text {
                id: statusTitle
                font.family: "OpenMono Kinky"

                leftPadding: 10
                text: window.controller.problems.length > 0 ? "Needs attention" : "Your setup"
                color: window.foreground
                font.pixelSize: 15
                font.weight: Font.Medium
            }

            Flickable {
                id: statusList

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: statusTitle.bottom
                anchors.topMargin: 8
                anchors.bottom: parent.bottom
                contentWidth: width
                contentHeight: statusColumn.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: statusColumn

                    width: statusList.width
                    spacing: 4

                    Text {
                        font.family: "OpenMono Kinky"
                        width: parent.width
                        visible: window.controller.loaded && (window.controller.failed || window.controller.problems.length === 0)
                        leftPadding: 10
                        rightPadding: 10
                        topPadding: 4
                        bottomPadding: 8
                        text: window.controller.failed
                            ? "scripts/doctor did not return a report. Run it in a terminal to see why."
                            : "Everything Vellum needs is installed and connected."
                        textFormat: Text.PlainText
                        color: window.muted
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                    }

                    Repeater {
                        model: window.controller.problems.concat(window.controller.notes)

                        SharedUi.ListRow {
                            id: problemRow

                            required property var modelData
                            readonly property bool fixable: modelData.fix !== "" || modelData.action !== ""

                            width: statusColumn.width
                            theme: window.theme
                            interactive: false
                            glyph: window.glyphFor(modelData.status)
                            glyphColor: window.glyphColorFor(modelData.status)
                            title: modelData.label
                            subtitle: modelData.detail
                            subtitleElide: Text.ElideRight

                            SharedUi.ActionButton {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: problemRow.fixable
                                theme: window.theme
                                primary: problemRow.modelData.status === "error"
                                label: problemRow.modelData.fix !== "" ? "Fix" : "Open"
                                implicitWidth: 64
                                accessibleName: label + " " + problemRow.modelData.label
                                accessibleDescription: problemRow.modelData.fix
                                onClicked: {
                                    if (problemRow.modelData.fix !== "")
                                        window.controller.fix(problemRow.modelData);
                                    else
                                        window.actionRequested(problemRow.modelData.action);
                                }
                            }
                        }
                    }

                    // A rendben levo elemek egy sorba csukva: a lista a teendokrol szol.
                    Item {
                        width: parent.width
                        height: 44
                        visible: window.controller.passed.length > 0

                        Text {
                            font.family: "OpenMono Kinky"
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: window.controller.passed.length + " checks passed"
                            color: window.muted
                            font.pixelSize: 12
                        }

                        SharedUi.HeaderChip {
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            theme: window.theme
                            label: window.showPassed ? "Hide" : "Show"
                            accessibleName: window.showPassed ? "Hide passed checks" : "Show passed checks"
                            onClicked: window.showPassed = !window.showPassed
                        }
                    }

                    Repeater {
                        model: window.showPassed ? window.controller.passed : []

                        SharedUi.ListRow {
                            required property var modelData

                            width: statusColumn.width
                            implicitHeight: 44
                            theme: window.theme
                            interactive: false
                            glyph: window.glyphFor("ok")
                            glyphColor: window.glyphColorFor("ok")
                            title: modelData.label
                            subtitle: modelData.detail
                        }
                    }
                }
            }
        }

        // -- labsor ----------------------------------------------------------

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: footer.top
            height: 1
            color: Qt.rgba(1, 1, 1, 0.06)
        }

        Item {
            id: footer

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 64

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 28
                anchors.right: buttons.left
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                SharedUi.SettingToggle {
                    id: startupToggle

                    anchors.verticalCenter: parent.verticalCenter
                    theme: window.theme
                    checked: window.controller.showWhenMissing
                    accessibleName: "Open this window at login when something required is missing"
                    onToggled: (value) => window.controller.setShowWhenMissing(value)
                }

                Text {
                    font.family: "OpenMono Kinky"
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - startupToggle.width - 12
                    text: "Open at login when something required is missing"
                    color: window.muted
                    font.pixelSize: 11
                    elide: Text.ElideRight

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: startupToggle.activate()
                    }
                }
            }

            Row {
                id: buttons

                anchors.right: parent.right
                anchors.rightMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                SharedUi.ActionButton {
                    theme: window.theme
                    label: window.controller.loading ? "Checking…" : "Check again"
                    enabled: !window.controller.loading
                    onClicked: window.controller.refresh()
                }

                SharedUi.ActionButton {
                    theme: window.theme
                    label: "Run installer"
                    accessibleDescription: "Opens the interactive installer in a terminal"
                    onClicked: window.controller.runInstaller()
                }

                SharedUi.ActionButton {
                    theme: window.theme
                    primary: true
                    label: "Done"
                    onClicked: window.closeRequested()
                }
            }
        }
    }
}
