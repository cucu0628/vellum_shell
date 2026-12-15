pragma ComponentBehavior: Bound

import QtQuick

// A jelszo fenycsikja ("Afterimage"). A karakterek fenyvonasok egy hosszu
// expozicios csikon: a legutobbi felvillan, majd utofennye ul le. A csik a
// kep fotargya felol (jobbrol) huzodik ki; ellenorzes alatt egy fenyimpulzus
// fut vegig a vonasokon, hibanal a vonasok jobbrol balra kialszanak, feloldaskor
// a csik teljes szelessegben felvillan.
//
// A szine allapotjelzes: akcent, Caps Locknal sarga, hibanal piros,
// feloldaskor a vilagos eloterszin.
Item {
    id: exposure

    required property var lockRoot
    property real lineWidth: 1040
    property real flareWidth: lineWidth
    property bool showCaret: true
    property bool shown: true

    readonly property bool busy: lockRoot.unlockInProgress
    readonly property bool flaring: lockRoot.closing
    readonly property int target: Math.min(lockRoot.password.length, maxMarks)
    readonly property int maxMarks: 24
    readonly property color tint: flaring
        ? lockRoot.brightColor
        : (lockRoot.failed
            ? lockRoot.alertColor
            : (lockRoot.capsLock && !busy ? lockRoot.warningColor : lockRoot.accent))
    property color signalColor: tint
    // A paletta szinei szovegkent jonnek; az `.r/.g/.b` csak color tipuson el.
    readonly property color bright: lockRoot.brightColor
    readonly property color ink: lockRoot.foreground
    property bool draining: false

    readonly property var bezier: [0.22, 0.72, 0.24, 1, 1, 1]

    implicitWidth: lineWidth
    implicitHeight: 12

    Behavior on signalColor { ColorAnimation { duration: 200 } }

    // A vonasok kulon modellben elnek, hogy egy uj karakter csak a sajat
    // vonasat hozza letre (egy egesz szamos Repeater-modell mindet ujraepitene,
    // es mind felvillanna). Ellenorzes es feloldas alatt a vonasok maradnak,
    // akkor is, ha a jelszot a hivo mar torolte (a greeter igy tesz).
    function sync() {
        if (exposure.busy || exposure.flaring) return
        if (exposure.draining) {
            if (exposure.target === 0) return
            drainTimer.stop()
            exposure.draining = false
            marks.clear()
        }
        if (exposure.target === 0 && marks.count > 0 && exposure.lockRoot.failed) {
            exposure.draining = true
            drainTimer.interval = marks.count * 24 + 240
            drainTimer.restart()
            return
        }
        while (marks.count < exposure.target) marks.append({})
        while (marks.count > exposure.target) marks.remove(marks.count - 1)
    }

    onTargetChanged: Qt.callLater(sync)
    onBusyChanged: Qt.callLater(sync)
    onFlaringChanged: Qt.callLater(sync)
    Component.onCompleted: sync()

    Connections {
        target: exposure.lockRoot

        function onFailedChanged() {
            Qt.callLater(exposure.sync)
        }
    }

    ListModel {
        id: marks
    }

    Timer {
        id: drainTimer

        onTriggered: {
            exposure.draining = false
            marks.clear()
            exposure.sync()
        }
    }

    // A csik: telt az oszlop alatt, a fotargy fele elhalvanyul.
    Item {
        id: line

        y: Math.round(exposure.height / 2 - 1)
        width: exposure.flaring ? exposure.flareWidth : exposure.lineWidth
        height: 2
        transform: Scale {
            origin.x: line.width
            xScale: exposure.shown ? 1 : 0

            Behavior on xScale {
                NumberAnimation { duration: 320; easing.type: Easing.BezierSpline; easing.bezierCurve: exposure.bezier }
            }
        }

        Behavior on width {
            NumberAnimation { duration: 360; easing.type: Easing.BezierSpline; easing.bezierCurve: exposure.bezier }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 8
            radius: 4
            color: exposure.bright
            opacity: exposure.flaring ? 0.3 : 0

            Behavior on opacity { NumberAnimation { duration: 200 } }
        }

        Rectangle {
            anchors.fill: parent

            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: exposure.signalColor }
                GradientStop { position: 0.3; color: exposure.signalColor }
                GradientStop { position: 0.6; color: Qt.rgba(exposure.signalColor.r, exposure.signalColor.g, exposure.signalColor.b, 0.45) }
                GradientStop { position: 1.0; color: Qt.rgba(exposure.signalColor.r, exposure.signalColor.g, exposure.signalColor.b, 0) }
            }
        }
    }

    Row {
        id: markRow

        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Repeater {
            model: marks

            Item {
                id: mark

                required property int index

                // 1 = frissen leutott, 0 = leulepedett utofeny.
                property real glow: 0
                property real stretch: 1

                width: 16
                height: 12
                opacity: exposure.busy ? 0.38 : 0.8 + mark.glow * 0.2
                transform: Translate { id: drift }

                Behavior on opacity { NumberAnimation { duration: 160 } }

                // Utofeny: ket egymasba ulo, halvany kapszula a vonas korul.
                Rectangle {
                    anchors.centerIn: parent
                    width: 16 * mark.stretch + 14
                    height: 14
                    radius: 7
                    color: exposure.bright
                    opacity: exposure.busy ? 0 : mark.glow * 0.16
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 16 * mark.stretch + 6
                    height: 10
                    radius: 5
                    color: exposure.bright
                    opacity: exposure.busy ? 0 : 0.06 + mark.glow * 0.3
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 16 * mark.stretch
                    height: 6
                    radius: 3
                    color: Qt.tint(exposure.ink,
                        Qt.rgba(exposure.bright.r, exposure.bright.g, exposure.bright.b, mark.glow))
                }

                ParallelAnimation {
                    id: afterglow

                    NumberAnimation { target: mark; property: "glow"; from: 1; to: 0; duration: 700; easing.type: Easing.OutCubic }
                    NumberAnimation { target: mark; property: "stretch"; from: 1.6; to: 1; duration: 700; easing.type: Easing.OutCubic }
                }

                SequentialAnimation {
                    running: exposure.draining

                    PauseAnimation { duration: (marks.count - 1 - mark.index) * 24 }
                    ParallelAnimation {
                        NumberAnimation { target: mark; property: "opacity"; to: 0; duration: 220; easing.type: Easing.InCubic }
                        NumberAnimation { target: drift; property: "x"; to: -6; duration: 220; easing.type: Easing.InCubic }
                        NumberAnimation { target: mark; property: "stretch"; to: 0.4; duration: 220; easing.type: Easing.InCubic }
                    }
                }

                Component.onCompleted: if (mark.index === marks.count - 1) afterglow.start()
            }
        }
    }

    // Kurzor: a csikon all, a vonasok utan.
    Rectangle {
        x: marks.count > 0 ? markRow.width + 4 : 0
        y: Math.round(exposure.height / 2) - 20
        width: 2
        height: 20
        radius: 1
        color: exposure.signalColor
        visible: exposure.showCaret && !exposure.busy && !exposure.flaring && !exposure.draining

        Behavior on x { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
    }

    // Ellenorzes: fenyimpulzus a vonasokon, a fotargy fele.
    Rectangle {
        id: glint

        anchors.verticalCenter: parent.verticalCenter
        width: 72
        height: 6
        radius: 3
        visible: exposure.busy
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(exposure.bright.r, exposure.bright.g, exposure.bright.b, 0) }
            GradientStop { position: 0.5; color: exposure.bright }
            GradientStop { position: 1.0; color: Qt.rgba(exposure.bright.r, exposure.bright.g, exposure.bright.b, 0) }
        }

        NumberAnimation on x {
            running: glint.visible
            loops: Animation.Infinite
            from: -72
            to: Math.max(48, markRow.width + 24)
            duration: 900
            easing.type: Easing.InOutSine
        }
    }
}
