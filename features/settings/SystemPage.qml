pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// A megszunt menu "Setup" almenuje urlappa alakitva. A billentyukombinaciok
// kulon, keresheto oldalon vannak.
Flickable {
    id: page

    SharedUi.WheelScroll { flickable: page }

    required property var controller
    required property var systemController
    property var theme: null

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"

    property bool confirmingReset: false

    contentWidth: width
    contentHeight: column.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Timer {
        id: resetDisarm

        interval: 4000
        onTriggered: page.confirmingReset = false
    }

    Column {
        id: column

        width: page.width
        spacing: 24

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Shell services"

            SharedUi.SettingRow {
                theme: page.theme
                label: "Weather location"
                description: "City used by the weather card. Press Enter to save."

                TextSetting {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    placeholder: "Budapest"
                    value: page.systemController.weatherLocation
                    onCommitted: (value) => page.systemController.setWeatherLocation(value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                enabled: page.systemController.powerProfilesAvailable
                label: "Power profile"
                description: "Balances performance against battery life."
                detail: page.systemController.powerProfilesAvailable ? "" : "No compatible power-profile service is available."

                SharedUi.SettingSelect {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    model: page.systemController.powerProfiles
                    value: page.systemController.powerProfile
                    onActivated: (value) => page.systemController.setPowerProfile(value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Shader effects"
                description: "Ink transitions for wallpaper changes and the startup splash. Turn off on slower GPUs for a plain fade."

                SharedUi.SettingToggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    checked: page.systemController.shaderEffects
                    onToggled: (value) => page.systemController.setShaderEffects(value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                enabled: page.systemController.lockscreenMonitors.length > 1
                label: "Lock screen input display"
                description: "Which display shows the password prompt. Only matters with more than one display."

                SharedUi.SettingSelect {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    model: page.systemController.lockscreenMonitors
                    value: page.systemController.lockscreenMonitor
                    onActivated: (value) => page.systemController.setLockscreenMonitor(value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Lock after inactivity"
                description: "Locks the screen when the session has been idle this long. Fullscreen video keeps it awake."

                SharedUi.SettingSelect {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    model: [{
                        "label": "Never",
                        "value": "0"
                    }, {
                        "label": "1 minute",
                        "value": "1"
                    }, {
                        "label": "5 minutes",
                        "value": "5"
                    }, {
                        "label": "10 minutes",
                        "value": "10"
                    }, {
                        "label": "15 minutes",
                        "value": "15"
                    }, {
                        "label": "30 minutes",
                        "value": "30"
                    }]
                    value: page.systemController.lockIdleMinutes
                    onActivated: (value) => page.systemController.setLockIdleMinutes(value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Screensaver after inactivity"
                description: "Plays an ASCII animation until the next input. It does not lock the session."

                SharedUi.SettingSelect {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    model: [{
                        "label": "Never",
                        "value": "0"
                    }, {
                        "label": "1 minute",
                        "value": "1"
                    }, {
                        "label": "2 minutes",
                        "value": "2"
                    }, {
                        "label": "5 minutes",
                        "value": "5"
                    }, {
                        "label": "10 minutes",
                        "value": "10"
                    }, {
                        "label": "15 minutes",
                        "value": "15"
                    }, {
                        "label": "30 minutes",
                        "value": "30"
                    }]
                    value: page.systemController.screensaverIdleMinutes
                    onActivated: (value) => page.systemController.setScreensaverIdleMinutes(value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Screensaver theme"
                description: "Automatic follows the calendar, from Christmas in December to summer in July."

                // Az ertekek a features/screensaver/ScreensaverThemes.js nevei.
                SharedUi.SettingSelect {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    model: [{
                        "label": "Shapes",
                        "value": "shapes"
                    }, {
                        "label": "Automatic by season",
                        "value": "auto"
                    }, {
                        "label": "Christmas",
                        "value": "christmas"
                    }, {
                        "label": "New Year's Eve",
                        "value": "newyear"
                    }, {
                        "label": "Winter",
                        "value": "winter"
                    }, {
                        "label": "Valentine's Day",
                        "value": "valentine"
                    }, {
                        "label": "Easter",
                        "value": "easter"
                    }, {
                        "label": "Summer",
                        "value": "summer"
                    }, {
                        "label": "Autumn",
                        "value": "autumn"
                    }, {
                        "label": "Orbit across monitors",
                        "value": "orbit"
                    }]
                    value: page.systemController.screensaverTheme
                    onActivated: (value) => page.systemController.setScreensaverTheme(value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Preview screensaver"
                description: "Any key press or mouse movement ends it."

                SharedUi.ActionButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    label: "Start"
                    onClicked: page.systemController.previewScreensaver()
                }

            }
        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Game mode"
            description: "Turns on by itself for fullscreen windows and known game windows. Toggle it any time from the launcher."

            SharedUi.SettingRow {
                theme: page.theme
                label: "Detect games automatically"
                description: "Fullscreen windows, Steam and Proton games, gamescope, Minecraft and Wine apps switch it on."

                SharedUi.SettingToggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    checked: page.systemController.gameModeAuto
                    onToggled: (value) => page.systemController.setGameModeOption("auto", value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Pause Hyprland effects"
                description: "Turns off animations, blur and shadows while a game runs, then restores your own values."

                SharedUi.SettingToggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    checked: page.systemController.gameModeCompositor
                    onToggled: (value) => page.systemController.setGameModeOption("compositor", value)
                }

            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Hold notifications"
                description: "Notifications wait in the notification centre. Critical ones still appear."

                SharedUi.SettingToggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    checked: page.systemController.gameModeSilence
                    onToggled: (value) => page.systemController.setGameModeOption("silenceNotifications", value)
                }

            }

        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "System diagnostics"
            status: page.systemController.diagnosticsLoading
                ? "Collecting diagnostics…" : page.systemController.diagnosticsMessage
            actions: [
                SharedUi.ActionButton {
                    enabled: page.systemController.clipboardAvailable
                    theme: page.theme
                    label: "Copy report"
                    onClicked: page.systemController.copyDiagnostics()
                },
                SharedUi.ActionButton {
                    enabled: !page.systemController.diagnosticsLoading
                    theme: page.theme
                    label: "Refresh"
                    onClicked: page.systemController.reloadDiagnostics()
                }
            ]

            Repeater {
                model: page.systemController.diagnosticFacts

                SharedUi.SettingRow {
                    id: factRow

                    required property var modelData

                    theme: page.theme
                    label: modelData.label
                    minimumHeight: 44
                    controlWidth: 320

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        text: factRow.modelData.value
                        textFormat: Text.PlainText
                        color: factRow.modelData.label === "Failed user services" && factRow.modelData.value !== "None" ? page.accent : page.foreground
                        font.family: "OpenMono Kinky"
                        font.pixelSize: 11
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideLeft
                    }
                }
            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Vellum backend"
                detail: page.systemController.backendSummary

                StatusBadge {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    active: page.systemController.backendHealthy
                    text: page.systemController.backendHealthy ? "Healthy" : "Offline"
                }
            }

            Repeater {
                model: page.systemController.backendModules

                SharedUi.SettingRow {
                    id: moduleRow

                    required property var modelData

                    theme: page.theme
                    label: "Backend module · " + modelData.name
                    detail: modelData.error
                    minimumHeight: modelData.error !== "" ? 60 : 44

                    StatusBadge {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: page.theme
                        active: moduleRow.modelData.state === "restarting"
                        text: moduleRow.modelData.state
                    }
                }
            }
        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "External tools"

            SharedUi.SettingRow {
                theme: page.theme
                label: "Hyprland configuration"
                description: "Opens ~/.config/hypr. Vellum only writes its own generated modules there."

                SharedUi.ActionButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    label: "Open folder"
                    onClicked: page.controller.run("xdg-open ~/.config/hypr")
                }

            }
        }

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Maintenance"

            SharedUi.SettingRow {
                theme: page.theme
                label: "Reset Hyprland settings"
                description: "Discards everything this app wrote and falls back to your own config."
                detail: page.confirmingReset ? "Press again to discard everything this app wrote to Hyprland." : ""

                // Ket lepcsos: az elso kattintas csak elesiti, a masodik torol.
                // Par masodperc utan magatol visszaall.
                SharedUi.ActionButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: page.theme
                    label: page.confirmingReset ? "Confirm reset" : "Reset"
                    destructive: true
                    onClicked: {
                        if (!page.confirmingReset) {
                            page.confirmingReset = true;
                            resetDisarm.restart();
                            return;
                        }
                        page.confirmingReset = false;
                        resetDisarm.stop();
                        page.controller.resetScope("all");
                    }
                }

            }
        }
    }

}
