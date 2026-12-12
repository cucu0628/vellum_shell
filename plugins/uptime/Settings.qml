import QtQuick
import "../../ui" as SharedUi

// Shown under the plugin's row in Settings > Plugins while it is enabled.
// Settings are stored with api.setSetting() in settings.json.
Column {
    id: root

    property var api: null

    width: parent ? parent.width : 0

    SharedUi.SettingRow {
        theme: root.api ? root.api.theme : null
        label: "Compact format"
        description: "Show the time as hours:minutes instead of 3h 12m."
        detail: root.api && root.api.main ? "Now " + root.api.main.label : ""
        controlWidth: 48

        SharedUi.SettingToggle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            theme: root.api ? root.api.theme : null
            checked: root.api ? root.api.setting("compact", false) : false
            onToggled: (value) => root.api.setSetting("compact", value)
        }
    }
}
