pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// Egy topbar-modul a szerkesztoben. A sav elonezeten (`compact`) csak az ikon
// latszik, ugyanugy, mint a valodi savon; a nevet a rahuzott egernel a
// BarLayoutPage buboreka es a kijelolt modul sora adja. A rejtett polcon ikon,
// felirat es egy "+" jel: egy kattintas visszateszi a savra.
//
// A huzast, a kijelolest es a billentyuket a `page` (BarLayoutPage) kezeli; a
// chip csak jelez.
Rectangle {
    id: chip

    required property var controller
    required property var page
    required property string moduleId
    property var theme: null
    property bool compact: true
    property real size: 40
    property bool dragOccurred: false

    readonly property var moduleInfo: controller.moduleInfo(moduleId)
    // Egy ikon nelkuli plugin is kapjon latszo jelet.
    readonly property string glyph: moduleInfo.icon ? moduleInfo.icon : "󰏗"
    readonly property bool selected: compact && page.selectedId === moduleId
    readonly property bool dragging: dragArea.drag.active
    readonly property bool hovered: dragArea.containsMouse
    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#1b1613"
    readonly property color accentColor: accent

    // Kattintas huzas nelkul.
    signal activated()

    function restoreDragProxy() {
        dragProxy.parent = chip;
        dragProxy.x = 0;
        dragProxy.y = 0;
    }

    implicitWidth: compact ? size : chipRow.implicitWidth + 24
    implicitHeight: compact ? size : 32
    radius: 8
    color: selected
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, hovered ? 0.24 : 0.16)
        : Qt.rgba(1, 1, 1, hovered || activeFocus ? 0.1 : 0.05)
    border.color: selected ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.6) : "transparent"
    border.width: 1
    opacity: dragging ? 0.35 : 1
    activeFocusOnTab: true

    Behavior on color { ColorAnimation { duration: 120 } }

    Accessible.role: Accessible.Button
    Accessible.name: moduleInfo.label
    Accessible.description: compact
        ? "Left and Right arrows move it along the bar. Delete hides it."
        : "Hidden. Enter puts it back on the bar."
    Accessible.onPressAction: chip.activated()

    Keys.onPressed: (event) => chip.page.chipKey(chip, event)
    onActiveFocusChanged: {
        if (activeFocus && compact)
            page.selectedId = moduleId;
    }
    // A billentyus mozgatas ujraepiti a listat: az uj peldany veszi at a fokuszt.
    Component.onCompleted: {
        if (page.focusTarget === moduleId && page.focusTargetCompact === compact) {
            page.focusTarget = "";
            forceActiveFocus();
        }
    }

    SharedUi.IconGlyph {
        anchors.centerIn: parent
        visible: chip.compact
        text: chip.glyph
        color: chip.selected || chip.hovered || chip.activeFocus ? chip.accent : chip.foreground
        iconSize: Math.round(chip.size * 0.4)
    }

    Row {
        id: chipRow

        anchors.centerIn: parent
        visible: !chip.compact
        spacing: 8

        SharedUi.IconGlyph {
            anchors.verticalCenter: parent.verticalCenter
            text: chip.glyph
            color: chip.foreground
            iconSize: 14
        }

        Text {
            font.family: "OpenMono Kinky"
            anchors.verticalCenter: parent.verticalCenter
            text: chip.moduleInfo.label
            textFormat: Text.PlainText
            color: chip.foreground
            font.pixelSize: 12
        }

        SharedUi.IconGlyph {
            anchors.verticalCenter: parent.verticalCenter
            text: "󰐕"
            color: chip.hovered || chip.activeFocus ? chip.accent : chip.muted
            iconSize: 12
        }
    }

    SharedUi.FocusRing {
        theme: chip.theme
        active: chip.activeFocus
        cornerRadius: chip.radius
    }

    // A proxy mozog, maga a chip a helyen marad, igy a huzas nem rangatja
    // szet a celnak hasznalt sort.
    Rectangle {
        id: dragProxy

        width: proxyRow.implicitWidth + 24
        height: 36
        visible: chip.dragging
        z: 1000
        radius: 10
        color: chip.surface
        border.color: chip.accent
        border.width: 1
        opacity: 0.96
        scale: 1.04

        Row {
            id: proxyRow

            anchors.centerIn: parent
            spacing: 8

            SharedUi.IconGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: chip.glyph
                color: chip.accent
                iconSize: 14
            }

            Text {
                font.family: "OpenMono Kinky"
                anchors.verticalCenter: parent.verticalCenter
                text: chip.moduleInfo.label
                textFormat: Text.PlainText
                color: chip.foreground
                font.pixelSize: 12
            }
        }
    }

    MouseArea {
        id: dragArea

        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: drag.active ? Qt.ClosedHandCursor : (chip.compact ? Qt.OpenHandCursor : Qt.PointingHandCursor)
        drag.target: dragProxy
        drag.threshold: 6
        onContainsMouseChanged: chip.page.chipHovered(chip, containsMouse)
        onPressed: (mouse) => {
            chip.dragOccurred = false;
            chip.page.cancelDrag();
            // A proxy a mutato alatt, a chiphez kepest ugyanott induljon.
            var position = chip.mapToItem(chip.page.dragLayer, mouse.x, mouse.y);
            dragProxy.parent = chip.page.dragLayer;
            dragProxy.x = position.x - Math.min(mouse.x, dragProxy.width / 2);
            dragProxy.y = position.y - dragProxy.height / 2;
        }
        onPositionChanged: {
            if (!drag.active)
                return;
            chip.dragOccurred = true;
            chip.page.updateDrag(chip.moduleId, dragProxy, dragProxy.width / 2, dragProxy.height / 2);
        }
        onReleased: {
            var dragged = chip.dragOccurred;
            chip.restoreDragProxy();
            chip.dragOccurred = false;
            if (dragged)
                chip.page.finishDrag();
            else {
                chip.page.cancelDrag();
                chip.activated();
            }
        }
        onCanceled: {
            chip.page.cancelDrag();
            chip.restoreDragProxy();
            chip.dragOccurred = false;
        }
    }
}
