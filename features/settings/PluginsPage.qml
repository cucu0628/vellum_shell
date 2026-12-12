pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../core" as Core
import "../../ui" as SharedUi

// A telepitett pluginok: soronkent egy kapcsolo, lenyitva a plugin sajat
// beallitasai (manifest `entryPoints.settings`) es a manifest adatai. A
// felfedezest es az irast a core/PluginRegistry.qml vegzi; ez az oldal csak
// megjeleniti.
Flickable {
    id: page

    SharedUi.WheelScroll { flickable: page }

    property var registry: null
    property var theme: null
    // Egy plugin `api.openSettings()`-e: ezt a sort nyitjuk le.
    property string focusPlugin: ""
    property string expandedId: ""

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property var plugins: registry ? registry.plugins : []
    readonly property int enabledCount: plugins.filter(entry => entry.enabled).length
    readonly property string displayDir: {
        var dir = registry ? registry.pluginsDir : "";
        var home = Quickshell.env("HOME") || "";
        return home !== "" && dir.indexOf(home + "/") === 0 ? "~" + dir.slice(home.length) : dir;
    }

    signal focusConsumed()

    function pluginFor(id) {
        for (var i = 0; i < plugins.length; i++) {
            if (plugins[i].id === id)
                return plugins[i];
        }
        return null;
    }

    function detailFor(entry) {
        if (!entry)
            return "";
        if (!entry.valid)
            return entry.error;
        if (entry.runtimeError !== "")
            return entry.runtimeError;
        return entry.version + " · " + entry.author;
    }

    function metadataFor(entry) {
        var parts = [];
        if (entry.license !== "")
            parts.push(entry.license);
        if (entry.homepage !== "")
            parts.push(entry.homepage);
        parts.push("plugins/" + entry.dirName);
        return parts.join("  ·  ");
    }

    function consumeFocus() {
        if (focusPlugin === "")
            return;
        expandedId = focusPlugin;
        // Kesleltetve: a jel a `focusPlugin` forrasat uriti, es a sajat
        // valtozaskezelojebol visszairva binding loop lenne.
        Qt.callLater(() => page.focusConsumed());
    }

    onFocusPluginChanged: consumeFocus()
    Component.onCompleted: consumeFocus()

    contentWidth: width
    contentHeight: column.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
        id: column

        width: page.width
        spacing: 24

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Installed plugins"
            description: "A plugin is a folder in " + page.displayDir + " with a plugin.json manifest. Plugins run inside the shell with its permissions, so only turn on plugins you trust."
            status: page.registry === null
                ? "Plugin support is not available."
                : (page.plugins.length === 0 ? "" : page.plugins.length + (page.plugins.length === 1 ? " plugin" : " plugins") + " · " + page.enabledCount + " on")
            actions: [
                SharedUi.ActionButton {
                    theme: page.theme
                    label: "Rescan"
                    enabled: page.registry !== null
                    onClicked: page.registry.rescan()
                },
                SharedUi.ActionButton {
                    theme: page.theme
                    label: "Open folder"
                    enabled: page.registry !== null
                    accessibleName: "Open the plugins folder"
                    onClicked: Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && exec xdg-open \"$1\"", "sh", page.registry.pluginsDir])
                }
            ]

            Repeater {
                // Azonosito szerinti modell: egy manifest-valtozas nem csukja
                // ossze a lenyitott sort.
                model: ScriptModel {
                    values: page.plugins.map(entry => entry.id)
                }

                Column {
                    id: pluginEntry

                    required property string modelData
                    required property int index

                    readonly property var info: page.pluginFor(modelData)
                    readonly property bool expanded: page.expandedId === modelData

                    width: parent.width

                    Rectangle {
                        width: parent.width
                        height: 1
                        visible: pluginEntry.index > 0
                        color: page.muted
                        opacity: 0.12
                    }

                    ExpandableRow {
                        theme: page.theme
                        label: pluginEntry.info ? pluginEntry.info.name : pluginEntry.modelData
                        detail: page.detailFor(pluginEntry.info)
                        description: pluginEntry.info ? pluginEntry.info.description : ""
                        canExpand: pluginEntry.info !== null && pluginEntry.info.valid
                        expanded: pluginEntry.expanded
                        actionsWidth: 48
                        onToggleRequested: page.expandedId = pluginEntry.expanded ? "" : pluginEntry.modelData

                        SharedUi.SettingToggle {
                            anchors.verticalCenter: parent.verticalCenter
                            enabled: pluginEntry.info !== null && pluginEntry.info.valid
                            opacity: enabled ? 1 : 0.45
                            theme: page.theme
                            checked: pluginEntry.info !== null && pluginEntry.info.enabled
                            accessibleName: "Enable " + (pluginEntry.info ? pluginEntry.info.name : pluginEntry.modelData)
                            onToggled: (value) => page.registry.setEnabled(pluginEntry.modelData, value)
                        }
                    }

                    Loader {
                        width: parent.width
                        active: pluginEntry.expanded && pluginEntry.info !== null && pluginEntry.info.valid
                        visible: active

                        sourceComponent: Column {
                            spacing: 8
                            bottomPadding: 12

                            Core.PluginSlot {
                                width: parent.width
                                height: implicitHeight
                                registry: page.registry
                                pluginId: pluginEntry.modelData
                                kind: "settings"
                            }

                            Text {
                                width: parent.width
                                visible: pluginEntry.info.entryPoints.settings !== "" && !pluginEntry.info.enabled
                                text: "Turn the plugin on to change its settings."
                                textFormat: Text.PlainText
                                color: page.muted
                                font.family: "OpenMono Kinky"
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }

                            Text {
                                width: parent.width
                                text: page.metadataFor(pluginEntry.info)
                                textFormat: Text.PlainText
                                color: page.muted
                                font.family: "OpenMono Kinky"
                                font.pixelSize: 10
                                wrapMode: Text.WrapAnywhere
                            }
                        }
                    }
                }
            }

            Text {
                width: parent.width
                height: implicitHeight + 24
                visible: page.registry !== null && page.plugins.length === 0
                verticalAlignment: Text.AlignVCenter
                text: "No plugins found in " + page.displayDir + "."
                textFormat: Text.PlainText
                color: page.muted
                font.family: "OpenMono Kinky"
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
        }
    }
}
