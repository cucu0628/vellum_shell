pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// Egy sajat billentyukombinacio szerkesztoje. A kombinacio modosito-chipekbol
// es egy rogzito mezobol all: a Hyprland a Super-kombinaciokat elkapja,
// mielott az ablakhoz ernenek, ezert a modositot kattintassal, a billentyut
// pedig modosito nelkuli leutessel kerjuk. Ha a leutes megis modositoval
// erkezik (Ctrl, Alt), azt is atvesszuk.
Item {
    id: editor

    required property var controller
    property var theme: null

    property string bindId: ""
    property var modifiers: ["SUPER"]
    property string key: ""
    property string command: ""
    property string description: ""
    property bool disabled: false
    property string mode: "default"
    property string sizeWidth: ""
    property string sizeHeight: ""
    property bool center: true
    property bool pin: false
    property string workspace: ""
    property bool silent: false
    property bool noFocus: false
    property bool repeating: false
    property bool locked: false
    // A betoltott kotes neve a futo listaban: az nem utkozes, hanem sajat maga.
    property string ownAction: ""

    property bool saving: false
    property bool attempted: false
    property bool confirmDelete: false
    property string errorMessage: ""

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#1b1613"
    readonly property string warning: theme && theme.warning ? theme.warning : "#c9693f"
    readonly property bool isNew: bindId === ""
    readonly property bool floating: mode === "float"
    readonly property var modifierOrder: ["SUPER", "CTRL", "ALT", "SHIFT"]
    readonly property var modifierNames: ({
        "SUPER": "Super",
        "CTRL": "Ctrl",
        "ALT": "Alt",
        "SHIFT": "Shift"
    })
    readonly property string runtimeConflict: controller.runtimeActionFor(modifiers, key, ownAction)
    readonly property var customConflict: key !== "" ? controller.customBindFor(modifiers, key, bindId) : null
    readonly property string keysDetail: {
        if (key === "")
            return "";

        if (customConflict)
            return "Used by your shortcut " + (customConflict.description || customConflict.command);

        if (runtimeConflict !== "")
            return "Replaces: " + runtimeConflict;

        return "Free";
    }
    readonly property string validationMessage: {
        if (key === "")
            return "Click the key field, then press the key for this shortcut.";

        if (modifiers.length === 0 && key.length === 1)
            return "Add a modifier: a single letter or digit alone would stop you typing it.";

        if (customConflict)
            return "Another of your shortcuts already uses these keys.";

        if (command.trim() === "")
            return "Enter the command to run.";

        if (floating && (sizeWidth.trim() !== "" || sizeHeight.trim() !== "")) {
            if (!validSize(sizeWidth) || !validSize(sizeHeight))
                return "Size takes pixels (900) or a percentage of the screen (60%), for both width and height.";

        }
        if (!/^[A-Za-z0-9:_+.\-]*$/.test(workspace.trim()))
            return "Workspace takes a number or a name such as name:web or special:magic.";

        return "";
    }
    readonly property string shownMessage: errorMessage !== "" ? errorMessage : (attempted ? validationMessage : "")

    signal closed()

    function validSize(value) {
        var text = value.trim().replace(/ /g, "");
        var match = /^(\d+)(%?)$/.exec(text);
        if (!match)
            return false;

        var number = parseInt(match[1], 10);
        return match[2] === "%" ? number >= 1 && number <= 100 : number >= 1 && number <= 16384;
    }

    // bind: a tarolt alak, vagy null egy uj kotesnel.
    function open(bind) {
        attempted = false;
        errorMessage = "";
        confirmDelete = false;
        saving = false;
        flick.contentY = 0;
        var source = bind || ({});
        var parts = bind ? controller.splitShortcut(bind.keys) : ({
            "modifiers": ["SUPER"],
            "key": ""
        });
        var window = source.window || ({});
        bindId = source.id || "";
        modifiers = parts.modifiers;
        key = parts.key;
        command = source.command || "";
        description = source.description || "";
        disabled = source.disabled === true;
        mode = window.mode || "default";
        sizeWidth = window.width || "";
        sizeHeight = window.height || "";
        center = bind ? window.center === true : true;
        pin = window.pin === true;
        workspace = window.workspace || "";
        silent = window.silent === true;
        noFocus = window.noInitialFocus === true;
        repeating = source.repeating === true;
        locked = source.locked === true;
        ownAction = bind ? (source.description || source.command || "") : "";
    }

    function toggleModifier(name) {
        var next = [];
        for (var i = 0; i < modifierOrder.length; i++) {
            var item = modifierOrder[i];
            var on = modifiers.indexOf(item) >= 0;
            if (item === name)
                on = !on;

            if (on)
                next.push(item);

        }
        // A chipeken nem szereplo modositok (pl. egy kezzel irt MOD3) maradnak.
        for (var j = 0; j < modifiers.length; j++) {
            if (modifierOrder.indexOf(modifiers[j]) < 0)
                next.push(modifiers[j]);

        }
        modifiers = next;
    }

    function toBind() {
        var trimmedWorkspace = workspace.trim();
        var window = {
            "mode": mode,
            "workspace": trimmedWorkspace,
            "silent": silent && trimmedWorkspace !== "",
            "noInitialFocus": noFocus
        };
        if (floating) {
            window.width = sizeWidth.trim();
            window.height = sizeHeight.trim();
            window.center = center;
            window.pin = pin;
        }
        return {
            "id": bindId,
            "keys": modifiers.concat([key]).join(" + "),
            "command": command.trim(),
            "description": description.trim(),
            "disabled": disabled,
            "repeating": repeating,
            "locked": locked,
            "window": window
        };
    }

    function save() {
        attempted = true;
        errorMessage = "";
        if (validationMessage !== "" || saving)
            return ;

        saving = true;
        controller.saveBind(toBind(), (message) => {
            editor.saving = false;
            if (message !== "")
                editor.errorMessage = message;
            else
                editor.closed();
        });
    }

    function remove() {
        if (!confirmDelete) {
            confirmDelete = true;
            return ;
        }
        saving = true;
        controller.removeBind(bindId, (message) => {
            editor.saving = false;
            if (message !== "")
                editor.errorMessage = message;
            else
                editor.closed();
        });
    }

    Keys.onEscapePressed: (event) => {
        editor.closed();
        event.accepted = true;
    }

    Item {
        id: toolbar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 36

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.right: actions.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: editor.isNew ? "New shortcut" : "Edit shortcut"
            textFormat: Text.PlainText
            color: editor.foreground
            font.family: "OpenMono Kinky"
            font.pixelSize: 15
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }

        Row {
            id: actions

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            SharedUi.ActionButton {
                visible: !editor.isNew
                enabled: !editor.saving
                destructive: editor.confirmDelete
                theme: editor.theme
                label: editor.confirmDelete ? "Confirm delete" : "Delete"
                onClicked: editor.remove()
            }

            SharedUi.ActionButton {
                enabled: !editor.saving
                theme: editor.theme
                label: "Cancel"
                onClicked: editor.closed()
            }

            SharedUi.ActionButton {
                enabled: !editor.saving
                primary: true
                theme: editor.theme
                label: editor.saving ? "Saving…" : "Save"
                onClicked: editor.save()
            }
        }
    }

    Flickable {
        id: flick

        SharedUi.WheelScroll { flickable: flick }

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: toolbar.bottom
        anchors.topMargin: 16
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: column.height + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column

            width: flick.width
            spacing: 24

            Text {
                x: 4
                width: parent.width - 8
                visible: editor.shownMessage !== ""
                text: editor.shownMessage
                textFormat: Text.PlainText
                color: editor.warning
                font.family: "OpenMono Kinky"
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }

            SettingsSection {
                width: parent.width
                theme: editor.theme
                title: "Shortcut"

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Keys"
                    description: "Pick the modifiers, then click the key field and press a single key. Super combinations are caught by Hyprland before they reach this window, so choose modifiers with the buttons."
                    detail: editor.keysDetail
                    controlWidth: 380

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Repeater {
                            model: editor.modifierOrder

                            SharedUi.Pressable {
                                id: chip

                                required property string modelData
                                readonly property bool on: editor.modifiers.indexOf(modelData) >= 0
                                readonly property color accentColor: editor.accent

                                anchors.verticalCenter: parent.verticalCenter
                                width: chipLabel.implicitWidth + 20
                                height: 32
                                theme: editor.theme
                                focusRadius: 8
                                accessibleName: editor.modifierNames[modelData]
                                accessibleRole: Accessible.CheckBox
                                onClicked: editor.toggleModifier(modelData)

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 8
                                    color: chip.on ? Qt.rgba(chip.accentColor.r, chip.accentColor.g, chip.accentColor.b, 0.2) : (chip.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent")
                                    border.width: 1
                                    border.color: chip.on ? Qt.rgba(chip.accentColor.r, chip.accentColor.g, chip.accentColor.b, 0.55) : Qt.rgba(1, 1, 1, 0.1)
                                }

                                Text {
                                    id: chipLabel

                                    anchors.centerIn: parent
                                    text: editor.modifierNames[chip.modelData]
                                    textFormat: Text.PlainText
                                    color: chip.on ? editor.foreground : editor.muted
                                    font.family: "OpenMono Kinky"
                                    font.pixelSize: 12
                                    font.weight: chip.on ? Font.Medium : Font.Normal
                                }
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "+"
                            color: editor.muted
                            font.family: "OpenMono Kinky"
                            font.pixelSize: 12
                        }

                        // A rogzito mezo: fokuszban a kovetkezo leutes lesz a billentyu.
                        Rectangle {
                            id: capture

                            readonly property color accentColor: editor.accent
                            readonly property color mutedColor: editor.muted

                            anchors.verticalCenter: parent.verticalCenter
                            width: 112
                            height: 32
                            radius: 8
                            color: editor.surface
                            border.width: 1
                            border.color: capture.activeFocus ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.7) : Qt.rgba(mutedColor.r, mutedColor.g, mutedColor.b, 0.22)
                            activeFocusOnTab: true
                            Accessible.role: Accessible.EditableText
                            Accessible.name: "Shortcut key"
                            Accessible.description: editor.key !== "" ? editor.controller.keyLabel(editor.key) : "Not set"

                            Keys.onPressed: (event) => {
                                event.accepted = true;
                                if (event.key === Qt.Key_Escape) {
                                    capture.focus = false;
                                    return ;
                                }
                                if (editor.controller.isModifierKey(event.key))
                                    return ;

                                var name = editor.controller.keyNameForEvent(event);
                                if (name === "")
                                    return ;

                                var held = editor.controller.modifiersForEvent(event);
                                if (held.length > 0)
                                    editor.modifiers = held;

                                editor.key = name;
                                capture.focus = false;
                            }

                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: capture.activeFocus ? "Press a key…" : (editor.key !== "" ? editor.controller.keyLabel(editor.key) : "Set key")
                                textFormat: Text.PlainText
                                color: capture.activeFocus || editor.key === "" ? editor.muted : editor.foreground
                                font.family: "OpenMono Kinky"
                                font.pixelSize: 12
                                font.weight: editor.key !== "" && !capture.activeFocus ? Font.Medium : Font.Normal
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: capture.forceActiveFocus()
                            }

                            SharedUi.FocusRing {
                                z: 1
                                theme: editor.theme
                                active: capture.activeFocus
                                cornerRadius: 8
                            }
                        }
                    }
                }

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Command"
                    description: "Runs through the shell, like any exec binding: an app name, a script path, or a full command line."

                    TextSetting {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        theme: editor.theme
                        value: editor.command
                        placeholder: "kitty, firefox, ~/bin/script.sh"
                        onEdited: (text) => editor.command = text
                    }
                }

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Name"
                    description: "Shown in the shortcut list. Leave empty to show the command."

                    TextSetting {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        theme: editor.theme
                        value: editor.description
                        placeholder: "Optional"
                        onEdited: (text) => editor.description = text
                    }
                }
            }

            SettingsSection {
                width: parent.width
                theme: editor.theme
                title: "Window"
                description: "Applied to the window the command opens. Apps that hand the launch to an already running copy, such as most browsers, open their window from another process and ignore these."

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Open as"

                    SharedUi.SettingSelect {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        theme: editor.theme
                        model: [{
                            "label": "As usual",
                            "value": "default"
                        }, {
                            "label": "Floating",
                            "value": "float"
                        }, {
                            "label": "Tiled",
                            "value": "tile"
                        }, {
                            "label": "Maximized",
                            "value": "maximize"
                        }, {
                            "label": "Fullscreen",
                            "value": "fullscreen"
                        }]
                        value: editor.mode
                        onActivated: (value) => editor.mode = value
                    }
                }

                SharedUi.SettingRow {
                    visible: editor.floating
                    theme: editor.theme
                    label: "Size"
                    description: "Width and height in pixels, or as a percentage of the screen (60%). Leave both empty to keep the app's own size."

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        spacing: 8

                        TextSetting {
                            width: (parent.width - timesSign.width - 16) / 2
                            theme: editor.theme
                            value: editor.sizeWidth
                            placeholder: "Width"
                            onEdited: (text) => editor.sizeWidth = text
                        }

                        Text {
                            id: timesSign

                            anchors.verticalCenter: parent.verticalCenter
                            text: "×"
                            color: editor.muted
                            font.family: "OpenMono Kinky"
                            font.pixelSize: 12
                        }

                        TextSetting {
                            width: (parent.width - timesSign.width - 16) / 2
                            theme: editor.theme
                            value: editor.sizeHeight
                            placeholder: "Height"
                            onEdited: (text) => editor.sizeHeight = text
                        }
                    }
                }

                SharedUi.SettingRow {
                    visible: editor.floating
                    theme: editor.theme
                    label: "Center on screen"

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: editor.theme
                        checked: editor.center
                        onToggled: (value) => editor.center = value
                    }
                }

                SharedUi.SettingRow {
                    visible: editor.floating
                    theme: editor.theme
                    label: "Show on every workspace"

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: editor.theme
                        checked: editor.pin
                        onToggled: (value) => editor.pin = value
                    }
                }

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Workspace"
                    description: "A number, or a name such as name:web or special:magic. Leave empty to open on the current workspace."

                    TextSetting {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        theme: editor.theme
                        value: editor.workspace
                        placeholder: "Current"
                        onEdited: (text) => editor.workspace = text
                    }
                }

                SharedUi.SettingRow {
                    visible: editor.workspace.trim() !== ""
                    theme: editor.theme
                    label: "Stay on this workspace"
                    description: "Open the window there in the background instead of switching to it."

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: editor.theme
                        checked: editor.silent
                        onToggled: (value) => editor.silent = value
                    }
                }

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Don't focus"
                    description: "The new window opens without taking keyboard focus."

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: editor.theme
                        checked: editor.noFocus
                        onToggled: (value) => editor.noFocus = value
                    }
                }
            }

            SettingsSection {
                width: parent.width
                theme: editor.theme
                title: "Behavior"

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Repeat while held"

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: editor.theme
                        checked: editor.repeating
                        onToggled: (value) => editor.repeating = value
                    }
                }

                SharedUi.SettingRow {
                    theme: editor.theme
                    label: "Works on the lock screen"

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: editor.theme
                        checked: editor.locked
                        onToggled: (value) => editor.locked = value
                    }
                }

                SharedUi.SettingRow {
                    visible: !editor.isNew
                    theme: editor.theme
                    label: "Enabled"
                    description: "Off keeps the shortcut here but gives the keys back to their original action."

                    SharedUi.SettingToggle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        theme: editor.theme
                        checked: !editor.disabled
                        onToggled: (value) => editor.disabled = !value
                    }
                }
            }
        }
    }
}
