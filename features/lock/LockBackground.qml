import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "." as LockUi

// A zarolas nem egy uj kepernyo, hanem a meglevo asztal befagyasztasa.
// Nyugalomban a hatterkep eles marad, csak egy allo vignetta kerul ra (az
// ora olvashatosagaert); semmi nem mozog.
//
// Amint a felhasznalo gepelni kezd (`lockRoot.live`), a kep "filmme" valik:
// a 2,39:1-es savok becsusznak, a kep elmosodik es kicsit kozelebb jon, a
// beviteli oszlop moge pedig egy helyi arnyek kerul. Feloldaskor (`thawing`)
// ugyanez visszafele, igy az utolso kocka pontosan az asztali hatterkep.
Item {
    id: backgroundView

    required property var lockRoot

    readonly property bool frozen: lockRoot.ready && !lockRoot.thawing
    readonly property bool filmed: frozen && lockRoot.live
    readonly property bool hasWallpaper: wallpaperImage.status === Image.Ready
    // Felengedeskor rovidebb: a zarolast 500 ms-nal engedjuk el, es a felulet
    // addigra mar pontosan az asztali hatterkep legyen.
    readonly property int settleDuration: lockRoot.closing ? 340 : 480
    readonly property color shadeColor: lockRoot.matteColor
    readonly property var bezier: [0.22, 0.72, 0.24, 1, 1, 1]

    readonly property string wallpaperSource: {
        var path = backgroundView.lockRoot.wallpaper
        if (!path || path === "") return ""
        return path.startsWith("file:") ? path : "file://" + path
    }

    LockUi.LockFrame {
        id: frame

        width: backgroundView.width
        height: backgroundView.height
    }

    Rectangle {
        anchors.fill: parent
        color: backgroundView.lockRoot.background

        Behavior on color { ColorAnimation { duration: 180 } }
    }

    readonly property real targetW: width > 0 ? width : Screen.width
    readonly property real targetH: height > 0 ? height : Screen.height

    // Az eles kep. A `sourceSize` szandekosan ugyanaz a keplet, mint a
    // core/WallpaperController-ben: igy a zaraskor letrejovo kep ugyanabbol a
    // pixmap-gyorsitotarbol jon, mint az asztali hatterkep, es nem kell ujra
    // dekodolni. Lathato marad, mert ez a biztos alap: ha a MultiEffect
    // barmiert nem all elo, ez latszik -- nem fekete lap.
    Image {
        id: wallpaperImage

        anchors.fill: parent
        source: backgroundView.wallpaperSource
        sourceSize: Qt.size(
            Math.round(backgroundView.targetW * Screen.devicePixelRatio),
            Math.round(backgroundView.targetH * Screen.devicePixelRatio))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        visible: backgroundView.hasWallpaper
        // Ha megis dekodolni kell, a kep ne pattanjon be: a temaszinrol usztatjuk.
        opacity: status === Image.Ready ? 1 : 0

        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }

    // A "fokuszvaltas": homaly es 2%-os kozelites, csak gepeles kozben. A
    // homaly kicsi (a kep formai megmaradnak), igy a MultiEffect racsa sem
    // latszik.
    MultiEffect {
        anchors.fill: parent
        source: wallpaperImage
        // Nyugalmi (ambient) allapotban blur=0: ne tartson aktiv blur FBO-t.
        visible: backgroundView.hasWallpaper && (blur > 0 || scale > 1.0001 || saturation !== 0)
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 32
        blur: backgroundView.filmed ? 0.55 : 0
        saturation: backgroundView.filmed ? -0.15 : 0
        scale: backgroundView.filmed ? 1.02 : 1

        Behavior on blur { NumberAnimation { duration: backgroundView.settleDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: backgroundView.bezier } }
        Behavior on saturation { NumberAnimation { duration: backgroundView.settleDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: backgroundView.bezier } }
        Behavior on scale { NumberAnimation { duration: backgroundView.settleDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: backgroundView.bezier } }
    }

    // Allo vignetta: felul enyhe, alul erosebb, hogy az ora barmilyen kepen
    // olvashato legyen. A zarolas sajat retege, tehat feloldaskor elenged.
    Rectangle {
        anchors.fill: parent
        opacity: backgroundView.frozen ? 1 : 0

        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(backgroundView.shadeColor.r, backgroundView.shadeColor.g, backgroundView.shadeColor.b, 0.22) }
            GradientStop { position: 0.4; color: "transparent" }
            GradientStop { position: 0.76; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(backgroundView.shadeColor.r, backgroundView.shadeColor.g, backgroundView.shadeColor.b, 0.72) }
        }

        Behavior on opacity { NumberAnimation { duration: backgroundView.settleDuration; easing.type: Easing.InOutQuad } }
    }

    // Gepeles kozben: halvany fatyol az egesz kepen ...
    Rectangle {
        anchors.fill: parent
        color: backgroundView.shadeColor
        opacity: backgroundView.filmed ? 0.2 : 0

        Behavior on opacity { NumberAnimation { duration: 280 } }
    }

    // ... es helyi arnyek a beviteli oszlop mogott, hogy a csik es a szoveg
    // vilagos kepen is olvashato legyen. Kor alaku gradiens, fuggolegesen
    // ellipszisse nyomva.
    Shape {
        id: shade

        readonly property real rx: Math.max(1, Math.min(820, backgroundView.width * 0.45))
        readonly property real ry: 380

        x: frame.sideMargin + 204 - rx
        y: frame.lineY - rx
        width: rx * 2
        height: rx * 2
        visible: opacity > 0
        opacity: backgroundView.filmed ? 1 : 0
        transform: Scale {
            origin.x: shade.rx
            origin.y: shade.rx
            yScale: shade.ry / shade.rx
        }

        Behavior on opacity { NumberAnimation { duration: 280 } }

        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: shade.rx
                centerY: shade.rx
                centerRadius: shade.rx
                focalX: shade.rx
                focalY: shade.rx

                GradientStop { position: 0.0; color: Qt.rgba(backgroundView.shadeColor.r, backgroundView.shadeColor.g, backgroundView.shadeColor.b, 0.86) }
                GradientStop { position: 0.48; color: Qt.rgba(backgroundView.shadeColor.r, backgroundView.shadeColor.g, backgroundView.shadeColor.b, 0.5) }
                GradientStop { position: 1.0; color: Qt.rgba(backgroundView.shadeColor.r, backgroundView.shadeColor.g, backgroundView.shadeColor.b, 0) }
            }

            startX: 0
            startY: 0
            PathLine { x: shade.width; y: 0 }
            PathLine { x: shade.width; y: shade.height }
            PathLine { x: 0; y: shade.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // Szemcse. A homalyos, majdnem egyszinu feluleten a 8 bites szinek
    // lepcsoi a MultiEffect belso racsat kovetik, es negyzetes konturkent
    // latszanak. Egy szemmel alig eszreveheto zaj (par szintnyi, pixelenkent
    // veletlen) feltori ezeket a konturokat. A homallyal egyutt jon es megy.
    Image {
        anchors.fill: parent
        // 128 px-es, elore generalt zaj (fekete/feher, 0-3-as alfa: 1-2 szint).
        source: Qt.resolvedUrl("grain.png")
        fillMode: Image.Tile
        smooth: false
        cache: true
        visible: backgroundView.hasWallpaper && opacity > 0
        opacity: backgroundView.filmed ? 1 : 0

        Behavior on opacity { NumberAnimation { duration: backgroundView.settleDuration; easing.type: Easing.InOutQuad } }
    }

    // A 2,39:1-es savok. A nezetek oraja az also sav kozepvonalan all.
    Rectangle {
        width: parent.width
        height: frame.matte
        y: backgroundView.filmed ? 0 : -height
        color: backgroundView.shadeColor

        Behavior on y { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: backgroundView.bezier } }
    }

    Rectangle {
        width: parent.width
        height: frame.matte
        y: backgroundView.filmed ? parent.height - height : parent.height
        color: backgroundView.shadeColor

        Behavior on y { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: backgroundView.bezier } }
    }
}
