pragma ComponentBehavior: Bound

import QtQuick
import "../../core" as Core
import "../../ui" as SharedUi

// Az AI panel szolgaltatoi: a beepitettek ki/be, plusz sajat parancsok. A
// valasztast es a lekerdezest a daemon `ai` modulja vegzi; ez az oldal csak
// a kapcsolokat es az urlapot adja.
Flickable {
    id: page

    SharedUi.WheelScroll { flickable: page }

    required property var backend
    property var theme: null

    // Az urlap: ures `editingId` es `adding` = uj szolgaltato.
    property bool adding: false
    property string editingId: ""
    property string draftName: ""
    property string draftCommand: ""
    readonly property bool formOpen: adding || editingId !== ""

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"

    function openForm(entry) {
        page.editingId = entry ? entry.id : ""
        page.adding = !entry
        page.draftName = entry ? entry.name : ""
        page.draftCommand = entry ? entry.command : ""
        nameField.value = page.draftName
        commandField.value = page.draftCommand
        ai.callError = ""
    }

    function closeForm() {
        page.adding = false
        page.editingId = ""
        page.draftName = ""
        page.draftCommand = ""
        nameField.value = ""
        commandField.value = ""
        nameField.clear()
        commandField.clear()
    }

    function saveForm() {
        ai.saveCustom(page.editingId, page.draftName.trim(), page.draftCommand.trim(), function(ok) {
            if (ok) page.closeForm()
        })
    }

    contentWidth: width
    contentHeight: column.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Core.AiUsageController {
        id: ai

        backend: page.backend
        active: true
    }

    Column {
        id: column

        width: page.width
        spacing: 24

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Built-in providers"
            description: "Each one reads the sign-in of its own command-line tool, so nothing is entered here."
            status: ai.available ? "" : "The Vellum daemon is not reachable, so providers cannot be changed."

            Repeater {
                model: ai.builtins

                SharedUi.SettingRow {
                    id: builtinRow

                    required property var modelData

                    theme: page.theme
                    label: modelData.name
                    description: modelData.requirement
                    detail: modelData.enabled ? (modelData.status || "") : ""
                    controlWidth: 60

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: page.theme
                        accessibleName: "Show " + builtinRow.modelData.name
                        checked: builtinRow.modelData.enabled === true
                        onToggled: (value) => ai.setEnabled(builtinRow.modelData.id, value)
                    }
                }
            }
        }

        SettingsSection {
            width: parent.width
            visible: ai.available
            theme: page.theme
            title: "Custom providers"
            description: "Any shell command that prints its usage as JSON. It runs when the AI panel opens and every five minutes while it stays open."
            status: ai.custom.length === 0 && !page.formOpen ? "No custom providers yet." : ""
            actions: [
                SharedUi.ActionButton {
                    visible: !page.formOpen
                    theme: page.theme
                    label: "Add provider"
                    onClicked: page.openForm(null)
                }
            ]

            Repeater {
                model: ai.custom

                SharedUi.SettingRow {
                    id: customRow

                    required property var modelData

                    theme: page.theme
                    label: modelData.name
                    detail: modelData.enabled && modelData.status ? modelData.status : modelData.command
                    controlWidth: 220

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        SharedUi.ActionButton {
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            label: "Edit"
                            accessibleName: "Edit " + customRow.modelData.name
                            onClicked: page.openForm(customRow.modelData)
                        }

                        SharedUi.ActionButton {
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            label: "Remove"
                            destructive: true
                            accessibleName: "Remove " + customRow.modelData.name
                            onClicked: {
                                if (page.editingId === customRow.modelData.id) page.closeForm()
                                ai.removeCustom(customRow.modelData.id)
                            }
                        }

                        SharedUi.SettingToggle {
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            accessibleName: "Show " + customRow.modelData.name
                            checked: customRow.modelData.enabled === true
                            onToggled: (value) => ai.setEnabled(customRow.modelData.id, value)
                        }
                    }
                }
            }
        }

        // -- uj vagy szerkesztett sajat szolgaltato --------------------------
        SettingsSection {
            width: parent.width
            visible: page.formOpen && ai.available
            theme: page.theme
            title: page.adding ? "New provider" : "Edit provider"

            SharedUi.SettingRow {
                theme: page.theme
                label: "Name"
                controlWidth: Math.min(420, parent.width * 0.6)

                TextSetting {
                    id: nameField

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    placeholder: "Cursor"
                    onEdited: (text) => page.draftName = text
                }
            }

            SharedUi.SettingRow {
                theme: page.theme
                label: "Command"
                description: "Runs through sh, with ~/.local/bin and the other usual tool folders on PATH."
                controlWidth: Math.min(420, parent.width * 0.6)

                TextSetting {
                    id: commandField

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    theme: page.theme
                    placeholder: "~/bin/cursor-usage"
                    onEdited: (text) => page.draftCommand = text
                }
            }

            Text {
                font.family: "OpenMono Kinky"
                width: parent.width
                topPadding: 12
                bottomPadding: 12
                text: "The command prints one JSON object. Remaining or used can be a fraction or a percentage, "
                    + "and the panel shows the first two limits:\n"
                    + "{\"plan\": \"Pro\", \"limits\": [{\"label\": \"Monthly\", \"remaining\": 42, "
                    + "\"resetsAt\": \"2027-01-01T00:00:00Z\"}]}"
                textFormat: Text.PlainText
                color: page.muted
                font.pixelSize: 11
                lineHeight: 1.25
                wrapMode: Text.WrapAnywhere
            }

            Item {
                width: parent.width
                height: 52

                Text {
                    font.family: "OpenMono Kinky"
                    anchors.left: parent.left
                    anchors.right: formButtons.left
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    visible: ai.callError !== ""
                    text: ai.callError
                    textFormat: Text.PlainText
                    color: page.accent
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }

                Row {
                    id: formButtons

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    SharedUi.ActionButton {
                        theme: page.theme
                        label: "Cancel"
                        onClicked: page.closeForm()
                    }

                    SharedUi.ActionButton {
                        theme: page.theme
                        label: page.adding ? "Add" : "Save"
                        primary: true
                        enabled: page.draftName.trim() !== "" && page.draftCommand.trim() !== ""
                        onClicked: page.saveForm()
                    }
                }
            }
        }
    }
}
