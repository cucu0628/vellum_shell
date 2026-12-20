pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// Ket nezet egy oldalon: a sajat kotesek (felvetel, szerkesztes, ki/be) es a
// futo Hyprland teljes, keresheto jegyzeke. A forras a kozos
// KeybindingsController; a szerkeszto a KeybindEditor.
Item {
    id: page

    required property var controller
    property var theme: null
    property string mode: "custom"
    property string query: ""
    property bool editing: false
    property var pendingBind: null

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#1b1613"
    readonly property var filteredBindings: {
        var needle = query.trim().toLowerCase();
        if (needle === "")
            return controller.bindings;

        var terms = needle.split(/\s+/);
        var result = [];
        for (var i = 0; i < controller.bindings.length; i++) {
            var binding = controller.bindings[i];
            var haystack = (binding.shortcut + " " + binding.action).toLowerCase();
            var matches = true;
            for (var j = 0; j < terms.length; j++) {
                if (haystack.indexOf(terms[j]) < 0) {
                    matches = false;
                    break;
                }
            }
            if (matches)
                result.push(binding);
        }
        return result;
    }

    function openEditor(bind) {
        pendingBind = bind;
        editing = true;
        if (editorLoader.item)
            editorLoader.item.open(bind);
    }

    // A lista masodik sora: a parancs (ha van kulon neve) es az ablakszabalyok.
    function bindSummary(bind) {
        var parts = [];
        if (bind.description)
            parts.push(bind.command);

        var window = bind.window || ({});
        var modes = {
            "float": "floating",
            "tile": "tiled",
            "maximize": "maximized",
            "fullscreen": "fullscreen"
        };
        if (modes[window.mode]) {
            var text = modes[window.mode];
            if (window.mode === "float" && window.width)
                text += " " + window.width + " × " + window.height;

            parts.push(text);
        }
        if (window.workspace)
            parts.push("workspace " + window.workspace + (window.silent ? " in background" : ""));

        return parts.join("  ·  ");
    }

    Item {
        id: toolbar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 36
        visible: !page.editing

        SegmentedTabs {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            theme: page.theme
            model: [{
                "label": "My shortcuts",
                "value": "custom"
            }, {
                "label": "All shortcuts",
                "value": "all"
            }]
            value: page.mode
            onActivated: (value) => page.mode = value
        }

        SharedUi.ActionButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: page.mode === "custom"
            enabled: page.controller.customAvailable
            primary: true
            theme: page.theme
            label: "Add shortcut"
            onClicked: page.openEditor(null)
        }

        SharedUi.ActionButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: page.mode === "all"
            enabled: !page.controller.loading
            theme: page.theme
            label: "Refresh"
            onClicked: page.controller.reloadRuntime()
        }
    }

    // -- sajat kotesek -------------------------------------------------------
    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: toolbar.bottom
        anchors.topMargin: 16
        anchors.bottom: parent.bottom
        visible: page.mode === "custom" && !page.editing

        Item {
            id: customSummary

            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.top: parent.top
            height: 36

            Text {
                anchors.left: parent.left
                anchors.right: enabledHint.left
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: page.controller.customLoading
                    ? "Reading shortcuts…"
                    : (!page.controller.customAvailable
                        ? "Custom shortcuts need the Vellum backend."
                        : page.controller.customBinds.length + (page.controller.customBinds.length === 1 ? " custom shortcut" : " custom shortcuts"))
                textFormat: Text.PlainText
                color: page.muted
                font.family: "Inter"
                font.pixelSize: 11
                elide: Text.ElideRight
            }

            Text {
                id: enabledHint

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: page.controller.customBinds.length > 0
                text: "Enabled"
                color: page.muted
                font.family: "Inter"
                font.pixelSize: 10
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: customSummary.bottom
            anchors.bottom: parent.bottom
            radius: 12
            color: page.surface

            ListView {
                id: customList

                SharedUi.WheelScroll { flickable: customList }

                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                clip: true
                reuseItems: true
                model: page.controller.customBinds
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: customRow

                    required property var modelData
                    required property int index

                    readonly property string summary: page.bindSummary(modelData)

                    width: ListView.view.width
                    height: 60

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 1
                        visible: customRow.index > 0
                        color: page.muted
                        opacity: 0.12
                    }

                    SharedUi.Pressable {
                        anchors.left: parent.left
                        anchors.right: customControls.left
                        anchors.rightMargin: 16
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        theme: page.theme
                        focusRadius: 8
                        accessibleName: "Edit " + (customRow.modelData.description || customRow.modelData.command)
                        onClicked: page.openEditor(customRow.modelData)

                        Column {
                            anchors.left: parent.left
                            anchors.right: customKeys.left
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Text {
                                width: parent.width
                                text: customRow.modelData.description || customRow.modelData.command
                                textFormat: Text.PlainText
                                color: customRow.modelData.disabled ? page.muted : page.foreground
                                font.family: "Inter"
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                visible: customRow.summary !== ""
                                text: customRow.summary
                                textFormat: Text.PlainText
                                color: page.muted
                                font.family: "Inter"
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        KeycapRow {
                            id: customKeys

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: customRow.modelData.disabled ? 0.5 : 1
                            shortcut: page.controller.bindLabel(customRow.modelData.keys)
                            foreground: page.foreground
                        }
                    }

                    SharedUi.SettingToggle {
                        id: customControls

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: page.theme
                        checked: !customRow.modelData.disabled
                        accessibleName: "Enable " + (customRow.modelData.description || customRow.modelData.command)
                        onToggled: (value) => page.controller.setBindEnabled(customRow.modelData, value)
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                width: parent.width - 48
                visible: page.controller.customAvailable && !page.controller.customLoading && page.controller.customBinds.length === 0
                text: "Add a shortcut to launch any app or command, optionally as a floating window with a set size."
                textFormat: Text.PlainText
                color: page.muted
                font.family: "Inter"
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
        }
    }

    // -- a futo Hyprland teljes listaja -------------------------------------
    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: toolbar.bottom
        anchors.topMargin: 16
        anchors.bottom: parent.bottom
        visible: page.mode === "all" && !page.editing

        SharedUi.SearchField {
            id: searchField

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 40
            opened: true
            indicator: "⌕"
            placeholder: "Search shortcuts or actions…"
            foreground: page.foreground
            accent: page.accent
            muted: page.muted
            surface: page.surface
            inputVerticalPadding: 10
            onTextEdited: (text) => page.query = text
            onKeyPressed: (event) => {
                if (event.key === Qt.Key_Escape && searchField.text !== "") {
                    searchField.text = "";
                    event.accepted = true;
                }
            }
        }

        Text {
            id: summary

            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.right: parent.right
            anchors.top: searchField.bottom
            height: 36
            verticalAlignment: Text.AlignVCenter
            text: page.controller.loading
                ? "Reading shortcuts…"
                : page.filteredBindings.length + (page.query.trim() === "" ? " shortcuts" : " of " + page.controller.bindings.length + " shortcuts")
            color: page.muted
            font.family: "Inter"
            font.pixelSize: 11
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: summary.bottom
            anchors.bottom: parent.bottom
            radius: 12
            color: page.surface

            ListView {
                id: bindingList

                SharedUi.WheelScroll { flickable: bindingList }

                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                clip: true
                reuseItems: true
                model: page.filteredBindings
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: bindingRow

                    required property var modelData
                    required property int index

                    width: ListView.view.width
                    height: 44

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 1
                        visible: bindingRow.index > 0
                        color: page.muted
                        opacity: 0.12
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.right: keycaps.left
                        anchors.rightMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        text: bindingRow.modelData.action
                        textFormat: Text.PlainText
                        color: page.foreground
                        font.family: "Inter"
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    KeycapRow {
                        id: keycaps

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        shortcut: bindingRow.modelData.shortcut || ""
                        foreground: page.foreground
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                width: parent.width - 48
                visible: !page.controller.loading && page.filteredBindings.length === 0
                text: page.query.trim() === "" ? "No shortcuts reported by Hyprland." : "No matching shortcuts."
                color: page.muted
                font.family: "Inter"
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
        }
    }

    // A 670 soros szerkeszto csak tenyleges szerkesztes/felvetel idejere epul fel.
    Loader {
        id: editorLoader

        anchors.fill: parent
        active: page.editing
        sourceComponent: Component {
            KeybindEditor {
                anchors.fill: parent
                controller: page.controller
                theme: page.theme
                Component.onCompleted: open(page.pendingBind)
                onClosed: {
                    page.editing = false;
                    page.pendingBind = null;
                }
            }
        }
    }
}
