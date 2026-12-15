pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import "../../ui" as SharedUi

// A topbar szerkesztoje. Felul a sav elonezete ugyanabban az elrendezesben,
// ahogy a kepernyon all (bal, kozep, jobb); alatta a kijelolt modul sora
// (zona, lepes balra-jobbra, elrejtes), majd a rejtett modulok polca. Minden
// valtozas azonnal a savra kerul.
//
// Harom ut vezet ugyanoda: huzas, a kijelolt modul gombjai, es billentyuzet
// (a fokuszalt modulon Bal/Jobb lep, Delete elrejt; a polcon Enter visszatesz).
Flickable {
    id: page

    SharedUi.WheelScroll { flickable: page }

    required property var controller
    // core/MprisController: a lejatszo-kivetelek kezelese.
    property var mpris: null
    property var theme: null

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#1b1613"
    readonly property color accentColor: accent

    // A kijelolt modul (csak a savon levo lehet kijelolve).
    property string selectedId: ""
    // A mozgatas ujraepiti a chipeket; ez a modul kapja vissza a fokuszt.
    property string focusTarget: ""
    property bool focusTargetCompact: true
    // Amelyik chip folott az eger all (a nevbuborekhoz).
    property var hoveredChip: null
    readonly property Item dragLayer: dragOverlay

    property string draggedModuleId: ""
    property string targetZone: ""
    property int targetIndex: -1

    // A Reset elotti elrendezes, amig a "Undo reset" el.
    property var undoLayout: null
    readonly property bool defaultLayout: JSON.stringify(controller.currentLayout())
        === JSON.stringify(controller.defaultLayout())

    readonly property string selectedZone: selectedId !== "" ? controller.zoneOf(selectedId) : ""

    function zoneTitle(zone) {
        if (zone === "left") return "Left";
        if (zone === "center") return "Center";
        if (zone === "right") return "Right";
        return "Hidden";
    }

    function toggleSelection(id) {
        selectedId = selectedId === id ? "" : id;
    }

    function chipHovered(chip, hovered) {
        if (hovered)
            hoveredChip = chip;
        else if (hoveredChip === chip)
            hoveredChip = null;
    }

    // A modell valtozasa ujraepiti a chipeket; a kivalto egeresemeny vege
    // utan tortenjen, ne a sajat kezelojeben toroljuk a chipet.
    function apply(change, focusId, focusCompact) {
        Qt.callLater(function() {
            page.focusTarget = focusId || "";
            page.focusTargetCompact = focusCompact !== false;
            change();
            // Ha semmi nem epult ujra (pl. a sav szelen), ne maradjon fuggoben.
            page.focusTarget = "";
        });
    }

    function moveBy(id, delta, keepFocus) {
        apply(function() { page.controller.moveBy(id, delta); }, keepFocus ? id : "", true);
    }

    function moveToZone(id, zone) {
        apply(function() { page.controller.moveToZone(id, zone); }, "", true);
    }

    function hide(id, keepFocus) {
        if (selectedId === id)
            selectedId = "";
        apply(function() { page.controller.hideModule(id); }, keepFocus ? id : "", false);
    }

    function show(id, keepFocus) {
        selectedId = id;
        apply(function() { page.controller.showModule(id); }, keepFocus ? id : "", true);
    }

    function chipKey(chip, event) {
        var id = chip.moduleId;
        if (chip.compact) {
            if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                moveBy(id, event.key === Qt.Key_Left ? -1 : 1, true);
                event.accepted = true;
            } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
                hide(id, true);
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape && selectedId !== "") {
                selectedId = "";
                event.accepted = true;
            }
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            show(id, true);
            event.accepted = true;
        }
    }

    function updateDrag(moduleId, sourceItem, x, y) {
        draggedModuleId = moduleId;
        targetZone = "";
        targetIndex = -1;
        if (preview.containsPoint(sourceItem, x, y)) {
            var target = preview.dropTarget(sourceItem, x, y);
            targetZone = target.zone;
            targetIndex = target.index;
        } else if (shelf.containsPoint(sourceItem, x, y)) {
            targetZone = "hidden";
            targetIndex = controller.hiddenModules.length;
        }
    }

    function finishDrag() {
        var id = draggedModuleId;
        var zone = targetZone;
        var index = targetIndex;
        cancelDrag();
        if (id === "" || zone === "" || index < 0)
            return;
        if (zone === "hidden") {
            if (selectedId === id)
                selectedId = "";
        } else {
            selectedId = id;
        }
        apply(function() { page.controller.moveModule(id, zone, index); }, "", true);
    }

    function cancelDrag() {
        draggedModuleId = "";
        targetZone = "";
        targetIndex = -1;
    }

    function resetOrUndo() {
        if (undoLayout) {
            controller.restoreLayout(undoLayout);
            undoLayout = null;
            undoTimer.stop();
            return;
        }
        undoLayout = JSON.parse(JSON.stringify(controller.currentLayout()));
        selectedId = "";
        controller.reset();
        undoTimer.restart();
    }

    contentWidth: width
    contentHeight: column.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Timer {
        id: undoTimer

        interval: 8000
        onTriggered: page.undoLayout = null
    }

    // Kis negyzetes ikongomb (lepes balra/jobbra).
    component StepButton: Rectangle {
        id: step

        property var theme: null
        property string glyph: ""
        property string accessibleName: ""
        readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
        readonly property string accent: theme ? theme.accent : "#b7372f"

        signal clicked()

        width: 32
        height: 32
        radius: 8
        color: Qt.rgba(1, 1, 1, stepPress.containsMouse ? 0.1 : 0.06)
        opacity: enabled ? 1 : 0.45

        Behavior on color { ColorAnimation { duration: 120 } }

        SharedUi.IconGlyph {
            anchors.centerIn: parent
            text: step.glyph
            color: stepPress.containsMouse || stepPress.activeFocus ? step.accent : step.foreground
            iconSize: 14
        }

        SharedUi.Pressable {
            id: stepPress

            anchors.fill: parent
            theme: step.theme
            focusRadius: step.radius
            accessibleName: step.accessibleName
            onClicked: step.clicked()
        }
    }

    Column {
        id: column

        width: page.width
        spacing: 24

        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Layout"
            flat: true
            status: page.controller.errorMessage
            description: "Changes apply live. Drag a module along the bar or onto the hidden shelf, or select it to move or hide it. On a focused module, Left and Right move it and Delete hides it."
            actions: [
                SharedUi.ActionButton {
                    theme: page.theme
                    label: page.undoLayout ? "Undo reset" : "Reset layout"
                    primary: page.undoLayout !== null
                    enabled: page.undoLayout !== null || !page.defaultLayout
                    onClicked: page.resetOrUndo()
                }
            ]

            Column {
                width: parent.width
                spacing: 12

                BarLayoutPreview {
                    id: preview

                    width: parent.width
                    controller: page.controller
                    page: page
                    theme: page.theme
                }

                // A kijelolt modul sora; kijeloles nelkul egy mondat utmutato.
                Rectangle {
                    id: inspector

                    readonly property string moduleId: page.selectedId
                    readonly property string zone: page.selectedZone
                    readonly property bool active: zone !== "" && zone !== "hidden"
                    readonly property var zoneModules: active ? page.controller.items(zone) : []
                    readonly property int index: zoneModules.indexOf(moduleId)
                    readonly property var info: page.controller.moduleInfo(moduleId)

                    width: parent.width
                    height: 56
                    radius: 12
                    color: page.surface

                    Text {
                        font.family: "OpenMono Kinky"
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !inspector.active
                        text: "Select a module on the bar to move or hide it."
                        textFormat: Text.PlainText
                        color: page.muted
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    SharedUi.IconGlyph {
                        id: inspectorIcon

                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        visible: inspector.active
                        text: inspector.info.icon ? inspector.info.icon : "󰏗"
                        color: page.accent
                        iconSize: 16
                    }

                    Column {
                        anchors.left: inspectorIcon.right
                        anchors.leftMargin: 12
                        anchors.right: inspectorActions.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        visible: inspector.active
                        spacing: 2

                        Text {
                            font.family: "OpenMono Kinky"
                            width: parent.width
                            text: inspector.info.label
                            textFormat: Text.PlainText
                            color: page.foreground
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        Text {
                            font.family: "OpenMono Kinky"
                            width: parent.width
                            text: page.zoneTitle(inspector.zone) + " · " + (inspector.index + 1) + " of " + inspector.zoneModules.length
                            color: page.muted
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    Row {
                        id: inspectorActions

                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: inspector.active
                        spacing: 8

                        SegmentedTabs {
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            value: inspector.zone
                            model: [{
                                "label": "Left",
                                "value": "left"
                            }, {
                                "label": "Center",
                                "value": "center"
                            }, {
                                "label": "Right",
                                "value": "right"
                            }]
                            onActivated: (value) => page.moveToZone(inspector.moduleId, value)
                        }

                        StepButton {
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            glyph: "󰅁"
                            accessibleName: "Move left"
                            enabled: !(inspector.zone === "left" && inspector.index === 0)
                            onClicked: page.moveBy(inspector.moduleId, -1, false)
                        }

                        StepButton {
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            glyph: "󰅂"
                            accessibleName: "Move right"
                            enabled: !(inspector.zone === "right" && inspector.index === inspector.zoneModules.length - 1)
                            onClicked: page.moveBy(inspector.moduleId, 1, false)
                        }

                        SharedUi.ActionButton {
                            anchors.verticalCenter: parent.verticalCenter
                            theme: page.theme
                            label: "Hide"
                            onClicked: page.hide(inspector.moduleId, false)
                        }
                    }
                }
            }
        }

        // A rejtett modulok polca: ide huzva elrejt, egy kattintas visszatesz.
        SettingsSection {
            width: parent.width
            theme: page.theme
            title: "Hidden"
            flat: true
            description: "Hidden modules stay off the bar on every monitor. Click one to put it back where it belongs, or drag it to a spot on the bar."

            Rectangle {
                id: shelf

                readonly property bool targeted: page.draggedModuleId !== "" && page.targetZone === "hidden"

                function containsPoint(sourceItem, x, y) {
                    var point = sourceItem.mapToItem(shelf, x, y);
                    return point.x >= 0 && point.x <= shelf.width && point.y >= -8 && point.y <= shelf.height + 8;
                }

                width: parent.width
                height: Math.max(56, shelfFlow.height + 24)
                radius: 12
                color: targeted
                    ? Qt.rgba(page.accentColor.r, page.accentColor.g, page.accentColor.b, 0.08)
                    : page.surface
                border.color: targeted ? Qt.rgba(page.accentColor.r, page.accentColor.g, page.accentColor.b, 0.55) : "transparent"
                border.width: 1

                Behavior on color { ColorAnimation { duration: 140 } }

                Flow {
                    id: shelfFlow

                    x: 12
                    y: 12
                    width: parent.width - 24
                    spacing: 8

                    Repeater {
                        model: page.controller.hiddenModules

                        BarModuleChip {
                            required property string modelData

                            controller: page.controller
                            page: page
                            theme: page.theme
                            moduleId: modelData
                            compact: false
                            onActivated: page.show(modelData, false)
                        }
                    }
                }

                Text {
                    font.family: "OpenMono Kinky"
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    visible: page.controller.hiddenModules.length === 0
                    text: shelf.targeted ? "Drop to hide it." : "Nothing is hidden. Drag a module here to take it off the bar."
                    textFormat: Text.PlainText
                    color: shelf.targeted ? page.accent : page.muted
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }

        // -- lejatszo-kivetelek ---------------------------------------------------
        // A sav jelzoje es a dashboard nem mutatja az itt kihagyott lejatszokat.
        Item {
            id: mediaSection

            // A futo lejatszok es a mar felvett kivetelek, nev szerint egyszer.
            readonly property var entries: {
                var names = []
                var seen = {}
                var running = Mpris.players.values
                for (var i = 0; i < running.length; i++) {
                    var name = running[i].identity || running[i].dbusName || ""
                    if (name !== "" && !seen[name.toLowerCase()]) {
                        seen[name.toLowerCase()] = true
                        names.push({ "name": name, "running": true })
                    }
                }
                var ignored = page.mpris ? page.mpris.ignoredPlayers : []
                for (var j = 0; j < ignored.length; j++) {
                    if (!seen[ignored[j].toLowerCase()]) {
                        seen[ignored[j].toLowerCase()] = true
                        names.push({ "name": ignored[j], "running": false })
                    }
                }
                return names
            }

            function isIgnored(name) {
                var ignored = page.mpris ? page.mpris.ignoredPlayers : []
                for (var i = 0; i < ignored.length; i++) {
                    if (ignored[i].toLowerCase() === name.toLowerCase()) return true
                }
                return false
            }

            width: parent.width
            height: mediaColumn.height
            visible: page.mpris !== null

            SettingsSection {
                id: mediaColumn

                width: parent.width
                theme: page.theme
                title: "Media players"
                description: "Ignored players never show up in the top bar or the dashboard. Click a player to switch it."

                Flow {
                    width: parent.width
                    topPadding: 12
                    bottomPadding: 12
                    spacing: 8

                    Repeater {
                        model: mediaSection.entries

                        Rectangle {
                            id: playerChip

                            required property var modelData
                            readonly property bool ignored: mediaSection.isIgnored(modelData.name)

                            width: chipRow.implicitWidth + 24
                            height: 32
                            radius: 8
                            color: chipMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.1) : Qt.rgba(1, 1, 1, 0.05)

                            Row {
                                id: chipRow

                                anchors.centerIn: parent
                                spacing: 8

                                SharedUi.IconGlyph {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: playerChip.ignored ? "󰈉" : "󰈈"
                                    color: playerChip.ignored ? page.muted : page.accent
                                    iconSize: 14
                                }

                                Text {
                                    font.family: "OpenMono Kinky"
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: playerChip.modelData.name
                                    textFormat: Text.PlainText
                                    color: playerChip.ignored ? page.muted : page.foreground
                                    font.pixelSize: 12
                                    font.strikeout: playerChip.ignored
                                }

                                Text {
                                    font.family: "OpenMono Kinky"
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: playerChip.ignored ? "Ignored" : (playerChip.modelData.running ? "Shown" : "")
                                    color: page.muted
                                    font.pixelSize: 10
                                    visible: text !== ""
                                }
                            }

                            SharedUi.Pressable {
                                id: chipMouse

                                anchors.fill: parent
                                theme: page.theme
                                focusRadius: playerChip.radius
                                accessibleName: (playerChip.ignored ? "Show " : "Ignore ") + playerChip.modelData.name
                                onClicked: page.mpris.setIgnored(playerChip.modelData.name, !playerChip.ignored)
                            }
                        }
                    }

                    // Nev szerint is felveheto (pl. ha a lejatszo most nem fut).
                    TextSetting {
                        id: addPlayerField

                        width: 240
                        height: 32
                        theme: page.theme
                        placeholder: "Add a player name to ignore"
                        onCommitted: (value) => {
                            if (value.trim() !== "") page.mpris.setIgnored(value, true)
                            addPlayerField.clear()
                        }
                    }
                }
            }
        }
    }

    // A huzott chip proxyja ide kerul atmenetileg, hogy a sav es a polc
    // kozott se vagja le semmi. Itt all a modul nevbuboreka is.
    Item {
        id: dragOverlay

        width: column.width
        height: column.height
        z: 1000

        Rectangle {
            id: nameBubble

            readonly property var chip: page.hoveredChip
            readonly property point anchorPoint: chip ? chip.mapToItem(dragOverlay, chip.width / 2, chip.height) : Qt.point(0, 0)

            visible: chip !== null && chip.compact && page.draggedModuleId === ""
            x: Math.max(0, Math.min(dragOverlay.width - width, anchorPoint.x - width / 2))
            y: anchorPoint.y + 6
            width: bubbleText.implicitWidth + 16
            height: 24
            radius: 6
            color: page.surface
            border.color: Qt.rgba(1, 1, 1, 0.12)
            border.width: 1

            Text {
                id: bubbleText

                font.family: "OpenMono Kinky"
                anchors.centerIn: parent
                text: nameBubble.chip ? nameBubble.chip.moduleInfo.label : ""
                textFormat: Text.PlainText
                color: page.foreground
                font.pixelSize: 11
            }
        }
    }
}
