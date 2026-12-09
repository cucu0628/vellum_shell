pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

// Tema-lap a legyezoben, mint egy festekminta-legyezo egy lapja: fent a tema
// hatterszine egy "Aa" betumintaval a tema eloterszineben, lent a csap fele
// koncentrikus savokban az akcentus es a terminalszinek. A savok koriveit a
// csap kozeppontja adja, igy a szomszedos lapokon egy-egy szivarvanyiv fut ossze.
Item {
    id: blade

    property var entry: null
    property bool focused: false
    property real length: height
    property real baseLength: height
    property real maxLength: height
    property real tanHalf: 0.1
    property real hubRadius: 38
    property size textureSize: Qt.size(0, 0)
    property string serifFamily: "Noto Serif"
    // A dinamikus tema a jelenlegi hatterkepbol frissen szamolt szinei (a
    // lista bejegyzesevel azonos alakban). Amig nincs meg, a lista szinei maradnak.
    property var dynamicSummary: null

    readonly property bool dynamic: !!entry && entry.kind === "dynamic"
    readonly property var colors: dynamic && dynamicSummary ? dynamicSummary : entry
    readonly property color background: colors ? colors.background : "#11130f"
    readonly property color foreground: colors ? colors.foreground : "#e8ddc7"
    readonly property color accent: colors ? colors.accent : "#b7372f"
    readonly property color muted: colors && colors.muted ? colors.muted : foreground

    // A terminalszineket a backend `theme/list` adja. Regebbi daemonnal hianyoznak:
    // olyankor a feluletszinekbol rakjuk ossze, hogy a lap akkor is ertelmes legyen.
    readonly property var terminal: colors && colors.terminal ? colors.terminal : null
    function ansi(name) {
        if (terminal && terminal[name]) return terminal[name]
        return name === "green" ? foreground : muted
    }

    readonly property var bandColors: [accent, ansi("yellow"), ansi("green"), ansi("blue"), ansi("magenta")]

    // Geometria a lap sajat koordinataiban: a csap az also kozeppont.
    readonly property real cx: width / 2
    readonly property real cy: height
    readonly property real halfRad: Math.atan(tanHalf)
    readonly property real sinHalf: Math.sin(halfRad)
    readonly property real cosHalf: Math.cos(halfRad)
    // A savok a nyugvo lap hosszahoz kotottek, nem a kihuzotthoz: igy a
    // szomszedos lapok ivei egy vonalba esnek.
    readonly property real bandsOuter: baseLength * 0.6
    readonly property real bandsInner: hubRadius * 0.8
    readonly property real bandWidth: (bandsOuter - bandsInner) / bandColors.length

    // Gyuru-szelet a lap ekjeben, `inner`..`outer` sugar kozott.
    component Band: ShapePath {
        id: band

        property real inner: 0
        property real outer: 0
        property color tone: "transparent"

        strokeWidth: -1
        fillColor: tone
        startX: blade.cx - inner * blade.sinHalf
        startY: blade.cy - inner * blade.cosHalf
        PathArc {
            x: blade.cx + band.inner * blade.sinHalf
            y: blade.cy - band.inner * blade.cosHalf
            radiusX: band.inner
            radiusY: band.inner
            direction: PathArc.Clockwise
        }
        PathLine {
            x: blade.cx + band.outer * blade.sinHalf
            y: blade.cy - band.outer * blade.cosHalf
        }
        PathArc {
            x: blade.cx - band.outer * blade.sinHalf
            y: blade.cy - band.outer * blade.cosHalf
            radiusX: band.outer
            radiusY: band.outer
            direction: PathArc.Counterclockwise
        }
        PathLine {
            x: blade.cx - band.inner * blade.sinHalf
            y: blade.cy - band.inner * blade.cosHalf
        }
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // A felso, egyenes vegu resz a tema hatterszinevel.
        ShapePath {
            strokeWidth: -1
            fillColor: blade.background
            startX: blade.cx - blade.bandsOuter * blade.sinHalf
            startY: blade.cy - blade.bandsOuter * blade.cosHalf
            PathArc {
                x: blade.cx + blade.bandsOuter * blade.sinHalf
                y: blade.cy - blade.bandsOuter * blade.cosHalf
                radiusX: blade.bandsOuter
                radiusY: blade.bandsOuter
                direction: PathArc.Clockwise
            }
            PathLine { x: blade.width; y: 0 }
            PathLine { x: 0; y: 0 }
            PathLine {
                x: blade.cx - blade.bandsOuter * blade.sinHalf
                y: blade.cy - blade.bandsOuter * blade.cosHalf
            }
        }

        Band { inner: blade.bandsOuter - blade.bandWidth; outer: blade.bandsOuter; tone: blade.bandColors[0] }
        Band { inner: blade.bandsOuter - 2 * blade.bandWidth; outer: blade.bandsOuter - blade.bandWidth; tone: blade.bandColors[1] }
        Band { inner: blade.bandsOuter - 3 * blade.bandWidth; outer: blade.bandsOuter - 2 * blade.bandWidth; tone: blade.bandColors[2] }
        Band { inner: blade.bandsOuter - 4 * blade.bandWidth; outer: blade.bandsOuter - 3 * blade.bandWidth; tone: blade.bandColors[3] }
        Band { inner: blade.bandsInner; outer: blade.bandsOuter - 4 * blade.bandWidth; tone: blade.bandColors[4] }
    }

    // Betuminta a tema eloterszineben, a felso resz kozepen.
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round((blade.height - blade.bandsOuter) * 0.27 - height / 2)
        text: "Aa"
        color: blade.foreground
        font.family: blade.serifFamily
        font.italic: true
        font.weight: Font.Medium
        font.pixelSize: Math.round(blade.width * 0.34)
    }
}
