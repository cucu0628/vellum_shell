import QtQuick

// Ertek-csuszka szamkijelzovel. Huzas kozben folyamatosan `moved`-ot ad, de
// `committed`-et csak elengedeskor -- igy egy csuszka mozgatasa nem kuld tucatnyi
// irast a backendnek.
//
// Billentyuzetrol a nyilak lepnek egyet, a Page lepesek tizet, a Home/End a ket
// veget adja. Egy billentyus allitas azonnal `committed`: nincs "elengedes",
// amire varni lehetne.
Item {
    id: slider

    property var theme: null
    property real value: 0
    property real from: 0
    property real to: 100
    property real stepSize: 1
    property string suffix: ""
    // Amit a kepernyoolvaso mond. A SettingRow magatol atadja a sor cimket.
    property string accessibleName: ""
    property string accessibleDescription: ""

    readonly property string foreground: theme ? theme.foreground : "#e8ddc7"
    readonly property string accent: theme ? theme.accent : "#b7372f"
    readonly property string muted: theme && theme.muted ? theme.muted : "#958b7a"
    readonly property string surface: theme && theme.surface ? theme.surface : "#1b1613"
    readonly property real span: Math.max(0.0001, to - from)
    readonly property real ratio: Math.max(0, Math.min(1, (value - from) / span))

    signal moved(real value)
    signal committed(real value)

    function quantize(raw) {
        var clamped = Math.max(from, Math.min(to, raw));
        if (stepSize <= 0)
            return clamped;

        var steps = Math.round((clamped - from) / stepSize);
        return Math.max(from, Math.min(to, from + steps * stepSize));
    }

    function valueAt(x) {
        return quantize(from + (x / Math.max(1, track.width)) * span);
    }

    // Egesz lepeskoznel ne jelenjen meg tizedes.
    function formatted(raw) {
        var text = slider.stepSize >= 1 ? Math.round(raw).toString() : raw.toFixed(2);
        return text + slider.suffix;
    }

    // Egy billentyus lepes: az ertek modositasa es azonnali veglegesitese.
    function nudge(steps) {
        if (!slider.enabled) return
        var step = slider.stepSize > 0 ? slider.stepSize : slider.span / 100
        var next = slider.quantize(slider.value + steps * step)
        if (next === slider.value) return
        slider.moved(next)
        slider.committed(next)
    }

    function jumpTo(target) {
        if (!slider.enabled) return
        var next = slider.quantize(target)
        if (next === slider.value) return
        slider.moved(next)
        slider.committed(next)
    }

    implicitWidth: 240
    implicitHeight: 28

    activeFocusOnTab: enabled
    Keys.onLeftPressed: (event) => { slider.nudge(-1); event.accepted = true }
    Keys.onRightPressed: (event) => { slider.nudge(1); event.accepted = true }
    Keys.onDownPressed: (event) => { slider.nudge(-1); event.accepted = true }
    Keys.onUpPressed: (event) => { slider.nudge(1); event.accepted = true }
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_PageDown) { slider.nudge(-10); event.accepted = true }
        else if (event.key === Qt.Key_PageUp) { slider.nudge(10); event.accepted = true }
        else if (event.key === Qt.Key_Home) { slider.jumpTo(slider.from); event.accepted = true }
        else if (event.key === Qt.Key_End) { slider.jumpTo(slider.to); event.accepted = true }
    }

    Accessible.role: Accessible.Slider
    Accessible.name: slider.accessibleName
    Accessible.description: slider.accessibleDescription
    Accessible.onIncreaseAction: slider.nudge(1)
    Accessible.onDecreaseAction: slider.nudge(-1)

    Text {
        id: readout

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 48
        horizontalAlignment: Text.AlignRight
        text: slider.formatted(slider.value)
        color: slider.activeFocus || dragArea.pressed ? slider.accent : slider.foreground
        font.family: "OpenMono Kinky"
        font.pixelSize: 11
        font.features: { "tnum": 1 }
    }

    // Kerek, keret nelkuli sin; a kitoltes akcentes, a fogantyu egy kis kor,
    // ami hoverre es huzas kozben kicsit megno.
    Rectangle {
        id: track

        anchors.left: parent.left
        anchors.right: readout.left
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        height: 4
        radius: 2
        color: Qt.rgba(1, 1, 1, 0.1)

        Rectangle {
            width: Math.max(height, parent.width * slider.ratio)
            height: parent.height
            radius: parent.radius
            color: slider.accent
        }

        Rectangle {
            id: handle

            width: 14
            height: 14
            radius: 7
            color: slider.accent
            border.color: slider.surface
            border.width: 2
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * slider.ratio - width / 2))
            scale: dragArea.pressed ? 1.3 : (dragArea.containsMouse || slider.activeFocus ? 1.15 : 1)

            Behavior on scale {
                SpringAnimation {
                    spring: 8
                    damping: 0.55
                    epsilon: 0.0005
                }

            }

        }

        FocusRing {
            theme: slider.theme
            active: slider.activeFocus
            anchors.margins: -8
            cornerRadius: 8
        }

        MouseArea {
            id: dragArea

            anchors.fill: parent
            anchors.topMargin: -12
            anchors.bottomMargin: -12
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: (mouse) => slider.moved(slider.valueAt(mouse.x))
            onPositionChanged: (mouse) => {
                if (pressed)
                    slider.moved(slider.valueAt(mouse.x));

            }
            onReleased: (mouse) => slider.committed(slider.valueAt(mouse.x))
        }

    }

}
