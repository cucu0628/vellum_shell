pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// A topbar vizszintes elonezete: a bal zona balra, a kozepso kozepre, a jobb
// jobbra igazodik, pont ahogy a valodi savon. A modulok ikonok; huzni lehet
// oket a zonak kozott es a zonan belul. Az ures zona is mutat egy helyet,
// ahova ejteni lehet.
Item {
    id: preview

    required property var controller
    // BarLayoutPage: huzas, kijeloles, billentyuk.
    required property var page
    property var theme: null

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#1b1613"
    readonly property color accentColor: accent

    readonly property int padding: 8
    readonly property int spacing: 4
    readonly property int zoneGap: 24
    // Az ures zona is foglal egy helyet (ahova ejteni lehet).
    readonly property int slotCount: Math.max(1, controller.leftModules.length) + Math.max(1, controller.centerModules.length)
        + Math.max(1, controller.rightModules.length)
    // Sok modulnal (pluginok) kisebbek a chipek, de 28 px ala nem mennek.
    readonly property real chipSize: Math.max(28, Math.min(40, Math.floor(
        (width - 2 * padding - 2 * zoneGap) / slotCount - spacing)))

    readonly property bool dragging: page.draggedModuleId !== ""
    readonly property string targetZone: dragging ? page.targetZone : ""

    // A zonahatarok a sav koordinataiban: a ket zona kozti res kozepe.
    readonly property real leftCenterBoundary: (leftZone.x + leftZone.width + centerZone.x) / 2
    readonly property real centerRightBoundary: (centerZone.x + centerZone.width + rightZone.x) / 2

    function zoneRow(zone) {
        if (zone === "left") return leftZone;
        if (zone === "center") return centerZone;
        return rightZone;
    }

    function containsPoint(sourceItem, x, y) {
        var point = sourceItem.mapToItem(strip, x, y);
        // Fuggolegesen egy kis raadas, hogy a sav fole huzva is talaljon.
        return point.x >= 0 && point.x <= strip.width && point.y >= -16 && point.y <= strip.height + 16;
    }

    // { zone, index }: hova kerulne a modul, ha most elengednek.
    function dropTarget(sourceItem, x, y) {
        var point = sourceItem.mapToItem(strip, x, y);
        var zone = point.x < leftCenterBoundary ? "left" : (point.x < centerRightBoundary ? "center" : "right");
        var row = zoneRow(zone);
        var local = strip.mapToItem(row, point.x, point.y);
        var index = 0;
        for (var i = 0; i < row.count; i++) {
            var item = row.chipAt(i);
            if (item && local.x > item.x + item.width / 2)
                index = i + 1;
        }
        return { "zone": zone, "index": index };
    }

    // A beszurasi jel x-e a sav koordinataiban.
    function indicatorX(zone, index) {
        var row = zoneRow(zone);
        if (row.count === 0)
            return row.x + row.width / 2;
        if (index < row.count) {
            var next = row.chipAt(index);
            return next ? row.x + next.x - spacing / 2 : row.x;
        }
        var last = row.chipAt(row.count - 1);
        return last ? row.x + last.x + last.width + spacing / 2 : row.x + row.width;
    }

    implicitHeight: strip.height + 8 + zoneLabels.height

    component ZoneRow: Row {
        id: zoneRow

        required property var host
        required property string zone
        readonly property var modules: zoneRow.host.controller.items(zone)
        readonly property int count: modules.length

        function chipAt(i) {
            return chips.itemAt(i);
        }

        anchors.verticalCenter: parent.verticalCenter
        spacing: zoneRow.host.spacing

        Repeater {
            id: chips

            model: zoneRow.modules

            BarModuleChip {
                required property string modelData

                controller: zoneRow.host.controller
                page: zoneRow.host.page
                theme: zoneRow.host.theme
                moduleId: modelData
                compact: true
                size: zoneRow.host.chipSize
                onActivated: zoneRow.host.page.toggleSelection(modelData)
            }
        }

        // Ures zona: egy hely, ahova ejteni lehet.
        Rectangle {
            visible: zoneRow.count === 0
            width: zoneRow.host.chipSize
            height: zoneRow.host.chipSize
            radius: 8
            color: "transparent"
            border.width: 1
            border.color: zoneRow.host.targetZone === zoneRow.zone
                ? zoneRow.host.accent
                : Qt.rgba(1, 1, 1, 0.16)

            SharedUi.IconGlyph {
                anchors.centerIn: parent
                text: "󰐕"
                color: zoneRow.host.targetZone === zoneRow.zone ? zoneRow.host.accent : zoneRow.host.muted
                opacity: 0.7
                iconSize: 12
            }
        }
    }

    Rectangle {
        id: strip

        anchors.left: parent.left
        anchors.right: parent.right
        height: preview.chipSize + 2 * preview.padding
        radius: 12
        color: preview.surface

        // Kattintas a sav ures reszere: a kijeloles megszunik.
        MouseArea {
            anchors.fill: parent
            onClicked: preview.page.selectedId = ""
        }

        // Huzas kozben a harom zona sava kirajzolodik, a celzona akcentes.
        Repeater {
            model: [{
                "zone": "left",
                "from": 0,
                "to": preview.leftCenterBoundary
            }, {
                "zone": "center",
                "from": preview.leftCenterBoundary,
                "to": preview.centerRightBoundary
            }, {
                "zone": "right",
                "from": preview.centerRightBoundary,
                "to": strip.width
            }]

            Rectangle {
                required property var modelData
                readonly property bool targeted: preview.targetZone === modelData.zone

                x: modelData.from + 2
                y: 2
                width: Math.max(0, modelData.to - modelData.from - 4)
                height: strip.height - 4
                radius: 10
                visible: preview.dragging
                color: targeted
                    ? Qt.rgba(preview.accentColor.r, preview.accentColor.g, preview.accentColor.b, 0.1)
                    : Qt.rgba(1, 1, 1, 0.03)
            }
        }

        ZoneRow {
            id: leftZone

            host: preview
            zone: "left"
            x: preview.padding
        }

        ZoneRow {
            id: rightZone

            host: preview
            zone: "right"
            x: strip.width - preview.padding - width
        }

        // Kozepen, amig a ket szelso zona engedi; kulonben kozejuk szorul.
        ZoneRow {
            id: centerZone

            host: preview
            zone: "center"
            x: Math.max(leftZone.x + leftZone.width + preview.zoneGap,
                Math.min(rightZone.x - preview.zoneGap - width, (strip.width - width) / 2))
        }

        Rectangle {
            visible: preview.dragging && preview.targetZone !== "" && preview.targetZone !== "hidden"
                && preview.page.targetIndex >= 0
            x: preview.targetZone === "" || preview.targetZone === "hidden"
                ? 0
                : preview.indicatorX(preview.targetZone, preview.page.targetIndex) - width / 2
            y: preview.padding - 2
            width: 3
            height: preview.chipSize + 4
            radius: 1.5
            color: preview.accent
            z: 20
        }
    }

    // A zonak neve a sav alatt, a zona kozepe alatt.
    Item {
        id: zoneLabels

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: strip.bottom
        anchors.topMargin: 8
        height: 14

        Repeater {
            model: [{
                "zone": "left",
                "label": "LEFT"
            }, {
                "zone": "center",
                "label": "CENTER"
            }, {
                "zone": "right",
                "label": "RIGHT"
            }]

            Text {
                required property var modelData
                readonly property var row: preview.zoneRow(modelData.zone)
                readonly property bool active: preview.targetZone === modelData.zone
                    || (preview.page.selectedId !== "" && preview.controller.zoneOf(preview.page.selectedId) === modelData.zone)

                font.family: "OpenMono Kinky"
                x: Math.max(0, Math.min(zoneLabels.width - width, row.x + row.width / 2 - width / 2))
                text: modelData.label
                color: active ? preview.accent : preview.muted
                font.pixelSize: 9
                font.weight: Font.DemiBold
                font.letterSpacing: 1
            }
        }
    }
}
