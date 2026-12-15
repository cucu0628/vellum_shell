pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

// Festekminta-legyezo: a lapok egy also kozepso csapbol sugarasan nyilnak.
//
// A kijelolt lap all fuggolegesen, kicsit kihuzva a paklibol; a kovetkezok
// jobbra dolnek egyre laposabban, a mar atlapozottak balra csukodnak, es par
// lap utan elfogynak, hogy a bal oldali felirat szabad maradjon. A lap
// tartalmat a `blade` komponens rajzolja (hatterkep vagy tema); a legyezo csak
// a geometriat, a mozgast, a csapot es a valasztas visszajelzeset adja.
//
// Az igazsag forrasa a controller: a `currentIndex` kivulrol jon, a legyezo
// csak keri a valtozast (`currentRequested`), nem allitja maganak.
Item {
    id: deck

    property var theme: null
    property var model: []
    property int currentIndex: 0
    property int confirmingIndex: -1
    // A lap tartalma. Kap `entry`, `focused`, `length`, `baseLength`,
    // `tanHalf`, `hubRadius`, `textureSize` es `maxLength` propertyt.
    property Component blade: null
    property string serifFamily: "Noto Serif"
    // 0 = osszecsukva, 1 = kinyitva; nyitaskor a studio animalja.
    property real unfold: 1

    property real pivotX: width / 2
    property real pivotY: height - 56
    // Egy nyugvo lap hossza a csaptol; a kijelolt ennyivel tobbel all ki.
    property real radius: 560
    readonly property real lift: radius * 0.15
    property real hubRadius: 38
    // Fokban: ket szomszedos lap tengelye kozti szog, es egy lap felszoge.
    property real spread: 13.5
    property real halfAngle: 6.2
    // Hany lapot tolt be a kijelolt utan es elott.
    property int aheadCount: 9
    property int behindCount: 3

    readonly property color fg: theme ? theme.foreground : "#e8ddc7"
    readonly property color bg: theme ? theme.background : "#11130f"
    readonly property color accent: theme ? theme.accent : "#b7372f"
    readonly property color surface: theme && theme.surface ? theme.surface : "#191b16"
    readonly property real tanHalf: Math.tan(halfAngle * Math.PI / 180)
    readonly property real maxLength: radius + lift * 1.8

    // A lapok kepeinek dekodolasi merete: allando, a legnagyobb lap kerete.
    // Ha a kijelolt lap novekedeset kovetne, minden lepesnel ujratoltene.
    // Valtozaskor elobb nullara all, es csak a kovetkezo korben kapja meg a
    // vegleges erteket, hogy a felemas koztes meretre ne toltson.
    property size textureSize: Qt.size(0, 0)

    function updateTextureSize() {
        textureSize = Qt.size(Math.round(2 * maxLength * tanHalf * 1.25), Math.round(maxLength * 1.25))
    }

    onMaxLengthChanged: {
        textureSize = Qt.size(0, 0)
        Qt.callLater(updateTextureSize)
    }
    Component.onCompleted: Qt.callLater(updateTextureSize)

    signal currentRequested(int index)
    signal activated(int index)
    signal stepRequested(int delta)

    // A lapozas a `position`-t animalja, nem a kijelolest: minden lap ebbol
    // szamolja a sajat szoget, igy az egesz legyezo egyutt fordul.
    property bool animated: false
    property real position: currentIndex
    Behavior on position {
        enabled: deck.animated
        NumberAnimation { duration: 325; easing.type: Easing.OutQuad }
    }

    // Modellcserenel (nyitas, kereses) ugras, nem forgas.
    onModelChanged: {
        animated = false
        Qt.callLater(() => { deck.animated = true })
    }

    // A szog egy lap tavolsagabol a kijelolttol. Elore egyenletes; hatrafele
    // ugyanaz, csak hamar elhalvanyul.
    function angleFor(offset) {
        return offset * spread * unfold
    }

    function fadeFor(offset, angle) {
        if (offset < 0) return Math.max(0, Math.min(1, 1 - (-offset - 1.4) / 1.8))
        return Math.max(0, Math.min(1, 1 - (angle - 82) / 24))
    }

    // Korbuffer: lapozaskor csak a kilepo hely kap uj tartalmat.
    // A tobbi lap megtartja a kepet es az animaciojat.
    readonly property int capacity: aheadCount + behindCount + 1
    readonly property int firstIndex: Math.max(0, currentIndex - behindCount)

    Repeater {
        model: Math.min(deck.capacity, deck.model.length)

        delegate: Item {
            id: slot

            required property int index

            readonly property int entryIndex: index + deck.capacity
                * Math.ceil((deck.firstIndex - index) / deck.capacity)
            readonly property var modelData: entryIndex < deck.model.length ? deck.model[entryIndex] : null
            readonly property real offset: entryIndex - deck.position
            readonly property int distance: entryIndex - deck.currentIndex
            readonly property bool near: entryIndex < deck.model.length && distance <= deck.aheadCount
            readonly property bool focused: entryIndex === deck.currentIndex
            readonly property bool confirmed: deck.confirmingIndex === entryIndex
            readonly property bool otherConfirmed: deck.confirmingIndex >= 0 && !confirmed
            readonly property real angle: deck.angleFor(offset)
            readonly property real fade: deck.fadeFor(offset, angle)
            // 1 a kijelolt helyen, 0 egy lepesnyire: a kihuzas folyamatosan
            // adodik at a kovetkezo lapnak.
            readonly property real pop: Math.max(0, 1 - Math.abs(offset))

            property real hoverLift: pointer.containsMouse && !focused && deck.confirmingIndex < 0
                ? deck.radius * 0.035 : 0
            Behavior on hoverLift { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            property real confirmLift: confirmed ? deck.lift * 0.8 : 0
            Behavior on confirmLift { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }

            readonly property real length: deck.radius + deck.lift * pop + hoverLift + confirmLift

            visible: near && fade > 0 && sheet.opacity > 0
            width: 2 * length * deck.tanHalf
            height: length
            x: deck.pivotX - width / 2
            y: deck.pivotY - height
            transformOrigin: Item.Bottom
            rotation: angle
            z: confirmed ? 1000 : 500 - Math.abs(distance) * 10 - (distance < 0 ? 5 : 0)

            Item {
                id: sheet

                anchors.fill: parent
                opacity: slot.otherConfirmed ? 0 : slot.fade
                Behavior on opacity {
                    enabled: deck.confirmingIndex >= 0
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }

                // Alap: kitolti a lapot, amig a kep betolt, a varrat pedig
                // elvalasztja az egymasra lapolo lapokat.
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: deck.surface
                        strokeColor: Qt.rgba(0, 0, 0, 0.45)
                        strokeWidth: 1.5
                        joinStyle: ShapePath.MiterJoin
                        startX: slot.width / 2
                        startY: slot.height
                        PathLine { x: 0; y: 0 }
                        PathLine { x: slot.width; y: 0 }
                        PathLine { x: slot.width / 2; y: slot.height }
                    }
                }

                Loader {
                    id: content

                    anchors.fill: parent
                    active: slot.near
                    sourceComponent: deck.blade
                }

                Binding { target: content.item; when: content.status === Loader.Ready; property: "entry"; value: slot.modelData }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "focused"; value: slot.focused }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "length"; value: slot.length }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "baseLength"; value: deck.radius }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "maxLength"; value: deck.maxLength }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "tanHalf"; value: deck.tanHalf }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "hubRadius"; value: deck.hubRadius }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "textureSize"; value: deck.textureSize }
                Binding { target: content.item; when: content.status === Loader.Ready; property: "serifFamily"; value: deck.serifFamily }

                // A kihuzott lap teteje akcentus-csikot kap.
                Rectangle {
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    height: 4
                    color: deck.accent
                    opacity: slot.pop
                    visible: opacity > 0.01
                }
            }

            MouseArea {
                id: pointer

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                enabled: slot.visible && deck.confirmingIndex < 0
                // Csak a lap maga, nem a befoglalo teglalap: a lapok atlapolnak.
                containmentMask: QtObject {
                    function contains(point: point): bool {
                        var dx = point.x - slot.width / 2
                        var dy = slot.height - point.y
                        if (dy <= 0 || point.y < 0) return false
                        if (dx * dx + dy * dy < deck.hubRadius * deck.hubRadius) return false
                        return Math.abs(dx) <= dy * deck.tanHalf
                    }
                }
                onClicked: {
                    if (slot.focused) deck.activated(slot.entryIndex)
                    else deck.currentRequested(slot.entryIndex)
                }
            }
        }
    }

    // A csap: a legyezo tengelye es egyben az alkalmazas gombja.
    Item {
        id: hub

        x: deck.pivotX - width / 2
        y: deck.pivotY - height / 2
        width: deck.hubRadius * 2
        height: width
        z: 2000
        visible: deck.model.length > 0
        scale: hubArea.pressed ? 0.94 : hubArea.containsMouse ? 1.04 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 8
            height: width
            radius: width / 2
            color: Qt.rgba(0, 0, 0, 0.35)
        }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Qt.rgba(deck.bg.r, deck.bg.g, deck.bg.b, 0.94)
            border.width: 3
            border.color: deck.accent
            Behavior on color { ColorAnimation { duration: 190; easing.type: Easing.OutCubic } }
        }

        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -1
            text: "V"
            color: deck.fg
            font.family: deck.serifFamily
            font.italic: true
            font.weight: Font.Medium
            font.pixelSize: Math.round(deck.hubRadius * 1.15)
        }

        MouseArea {
            id: hubArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: deck.confirmingIndex < 0
            onClicked: deck.activated(deck.currentIndex)
        }
    }

    WheelHandler {
        id: wheel

        property real accumulated: 0

        target: null
        onWheel: (event) => {
            var delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y
            if (delta === 0) delta = event.pixelDelta.x !== 0 ? event.pixelDelta.x : event.angleDelta.x
            wheel.accumulated += delta

            while (wheel.accumulated <= -120) {
                wheel.accumulated += 120
                deck.stepRequested(1)
            }
            while (wheel.accumulated >= 120) {
                wheel.accumulated -= 120
                deck.stepRequested(-1)
            }
            event.accepted = true
        }
    }
}
