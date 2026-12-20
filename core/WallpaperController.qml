pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland

Item {
    id: controller

    required property string shellDir
    required property var backend
    // A kozos `settings.json` (core/SettingsStore.qml). Az `effects.shaders`
    // kikapcsolasa gyengebb gepen a tus-shader helyett sima atusztatast ad.
    property var settings: null
    readonly property bool shadersEnabled: !settings || settings.value("effects", "shaders", true) !== false
    property var screens: []
    // Empty until the backend reports a real file, so the wallpaper windows
    // never try to open a path that may not exist.
    property string currentWallpaper: ""

    // Elo hatter: a kep helyett egy, a shell altal rajzolt jelenet. A `core`
    // nem tudhat a `features`-rol, ezert a jelenetet a shell.qml adja at
    // komponenskent (egy `scene` property-vel); a listat ugyanigy. A valasztas
    // a `settings.json` `wallpaper.live` kulcsa; a backend kozben a legutobbi
    // kepet tartja meg, igy a dinamikus tema es a zarkepernyo azt hasznalja.
    property Component liveComponent: null
    property var liveScenes: []
    readonly property string liveScene: {
        var id = settings ? settings.value("wallpaper", "live", "") : ""
        return hasScene(id) ? id : ""
    }

    // A beepitett alap hatter: ha nincs kivalasztott kep (a backend ureset
    // jelent, vagy nem fut), ez a jelenet latszik. A turelmi ido azert kell,
    // hogy indulaskor ne villanjon fel a valodi kep elott.
    property string fallbackScene: ""
    readonly property bool wallpaperReported: !!(backend && backend.topics.theme)
    property bool fallbackGraceOver: false
    readonly property string shownScene: liveScene !== ""
        ? liveScene
        : (currentWallpaper === "" && (wallpaperReported || fallbackGraceOver) && hasScene(fallbackScene)
            ? fallbackScene
            : "")

    Timer {
        interval: 2000
        running: true
        onTriggered: controller.fallbackGraceOver = true
    }

    function hasScene(id) {
        if (!liveComponent || typeof id !== "string" || id === "") return false
        for (var i = 0; i < liveScenes.length; i++) {
            if (liveScenes[i].id === id) return true
        }
        return false
    }

    function setLiveScene(id) {
        if (settings) settings.setValue("wallpaper", "live", id || "")
    }

    // A hatterkepre valo dupla kattintas. A `core` nem tudhat a `features`-rol,
    // ezert csak jelez -- hogy mit jelent, azt a shell.qml donti el.
    signal doubleClicked(var targetScreen)

    width: 0
    height: 0
    visible: false

    // A backend `theme` topicja hordozza az aktiv hatterkepet is, igy nem kell
    // kulon lekerdezni: temavaltaskor magatol frissul.
    readonly property string reportedWallpaper: backend && backend.topics.theme && backend.topics.theme.wallpaper
        ? backend.topics.theme.wallpaper
        : ""

    onReportedWallpaperChanged: setCurrentWallpaper(reportedWallpaper)

    Component.onCompleted: if (backend) backend.subscribe("theme")

    // `instantOn`: ezen a kijelzon atmenet nelkul cserel. Az Appearance Studio
    // a sajat legyezojevel mutatja meg a valtast; alatta a hatterkep csendben
    // all at, hogy bezaraskor mar ugyanaz a kep legyen ott.
    function setCurrentWallpaper(path, instantOn) {
        if (!path || path === "") return
        if (instantOn) {
            instantScreen = instantOn
            instantReset.restart()
        }
        currentWallpaper = path
    }

    property var instantScreen: null

    // Ha a kep nem toltodik be, a kovetkezo, kulso valtas mar animaljon.
    Timer {
        id: instantReset
        interval: 4000
        onTriggered: controller.instantScreen = null
    }

    function source(path) {
        if (!path || path === "") return ""
        if (path.startsWith("file:")) return path
        return "file://" + path
    }


    // Igaz, amint minden kijelzon latszik hatterkep. Az inditokepernyo erre
    // var: addig takarja az asztalt, amig az meg ures.
    property bool settled: false

    function updateSettled() {
        var count = windows.count
        for (var i = 0; i < count; i++) {
            var window = windows.objectAt(i)
            if (!window || !window.showing) {
                settled = false
                return
            }
        }
        settled = count > 0
    }

    // Az atmenet hossza (ms). A ThemeStore szinatmenete ennel kicsit rovidebb,
    // igy dinamikus temanal a felulet a kep terulese alatt er at.
    property int transitionDuration: 1100

    Instantiator {
        id: windows

        model: controller.screens
        onObjectAdded: Qt.callLater(controller.updateSettled)
        onObjectRemoved: Qt.callLater(controller.updateSettled)

        delegate: PanelWindow {
            id: wallpaperWindow
            required property var modelData

            // Ket kepreteg, szerepcserevel: az "elol" levo latszik, a masikba
            // toltodik a kovetkezo kep. Amig az uj nem all, a regi marad, igy a
            // valtas sosem fekete villanason at tortenik. Amikor all, a
            // legyezo-shader kinyitja rajta, utana a szerepek megcserelodnek --
            // forras-masolas nelkul, ami ujratoltest (es villanast) okozna.
            property bool frontIsA: true
            readonly property Image frontImage: frontIsA ? layerA : layerB
            readonly property Image backImage: frontIsA ? layerB : layerA
            readonly property bool showing: frontImage.status === Image.Ready
                || (liveLayer.active && liveLayer.status === Loader.Ready)
            onShowingChanged: controller.updateSettled()
            // Atmenet kozben ide kerul a kesobb kert kep; a folyo atmenet
            // vegen indul. A kozbulso kerelmek elesnek, csak az utolso szamit.
            property string pendingSource: ""
            property bool transitioning: false
            property real progress: 0

            // A monitor logikai meretet hasznaljuk, amig a Wayland configure nem
            // allitja be az ablak meretet -- kulonben 0x0 sourceSize miatt a
            // Qt egyszer teljes nativ felbontasban dekodolna, majd ujra.
            readonly property real screenW: width > 0 ? width : (modelData ? modelData.width : 0)
            readonly property real screenH: height > 0 ? height : (modelData ? modelData.height : 0)
            readonly property size textureSize: Qt.size(
                Math.round(screenW * wallpaperWindow.screen.devicePixelRatio),
                Math.round(screenH * wallpaperWindow.screen.devicePixelRatio))

            function request(path) {
                var target = controller.source(path)
                if (target === "") return
                if (transitioning) {
                    pendingSource = target === backImage.source.toString() ? "" : target
                    return
                }
                // Ha a mar lathato kep jon vissza (pl. a backend elutasitotta az
                // ujat), a meg toltodo bejovo kep ne induljon el utolag.
                if (target === frontImage.source.toString()) {
                    backImage.source = ""
                    return
                }
                // Az elso kepet (vagy a meg be sem toltottet) nincs mibol
                // atuszni: egyszeruen megjelenik.
                if (frontImage.source.toString() === "" || frontImage.status !== Image.Ready) {
                    backImage.source = ""
                    frontImage.source = target
                    return
                }
                // A cache-elt kep szinkronban is Ready lehet: ezt is a
                // layerStatusChanged inditja.
                backImage.source = target
            }

            function begin() {
                progress = 0
                transitioning = true
                fanAnimation.restart()
            }

            function finish() {
                var old = frontImage
                frontIsA = !frontIsA
                transitioning = false
                progress = 0
                // A regi textura felszabadul; a cache miatt egy visszavaltas
                // akkor is gyors.
                old.source = ""
                var next = pendingSource
                pendingSource = ""
                if (next !== "") request(next)
            }

            // Ha az uj kep nem toltheto be, ne ragadjon be a valtas.
            function abandon() {
                backImage.source = ""
                var next = pendingSource
                pendingSource = ""
                if (next !== "") request(next)
            }

            Component.onCompleted: request(controller.currentWallpaper)

            Connections {
                target: controller
                function onCurrentWallpaperChanged() { wallpaperWindow.request(controller.currentWallpaper) }
            }

            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            color: "#000000"
            WlrLayershell.layer: WlrLayershell.Background
            WlrLayershell.namespace: "quickshell.wallpaper"
            WlrLayershell.exclusiveZone: -1

            readonly property bool fanShaderUsable: controller.shadersEnabled
                && (!fanEffectLoader.item || fanEffectLoader.item.status !== ShaderEffect.Error)

            // A shader alatt mindket reteg lathato marad: igy a textura-szolgaltato
            // biztosan friss. A bejovo reteg csak tartalek-modban latszik (ha a
            // shader nem toltheto vagy ki van kapcsolva), ott sima keresztusztatassal.
            function layerOpacity(layer, front) {
                if (layer.status !== Image.Ready) return 0
                if (front || fanShaderUsable) return 1
                return progress
            }

            function imageAspect(layer) {
                return layer.implicitHeight > 0
                    ? layer.implicitWidth / layer.implicitHeight
                    : width / Math.max(1, height)
            }

            function layerStatusChanged(layer, front) {
                if (front || transitioning) return
                if (layer.status === Image.Ready) {
                    // Nev szerint: a studio es az ablak kepernyo-objektuma nem
                    // feltetlenul ugyanaz a peldany.
                    if (controller.instantScreen && wallpaperWindow.modelData
                            && controller.instantScreen.name === wallpaperWindow.modelData.name) {
                        controller.instantScreen = null
                        finish()
                    } else {
                        begin()
                    }
                } else if (layer.status === Image.Error) {
                    abandon()
                }
            }

            Image {
                id: layerA
                readonly property bool front: wallpaperWindow.frontIsA
                anchors.fill: parent
                z: front ? 0 : 1
                // Ha az elo hatter teljesen takarja, nem rajzoljuk ki alatta a statikus kepet.
                visible: source.toString() !== "" && liveLayer.opacity < 0.999 && (front || wallpaperWindow.transitioning)
                sourceSize: wallpaperWindow.textureSize
                fillMode: Image.PreserveAspectCrop
                smooth: true
                asynchronous: true
                // A lock-kepernyo (LockBackground) es az azonos meretu monitorok
                // kozvetlenul ebbol a pixmap-gyorsitotarbol veszik at a kepet.
                cache: true
                opacity: wallpaperWindow.layerOpacity(layerA, front)
                Behavior on opacity {
                    enabled: layerA.front
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
                onStatusChanged: wallpaperWindow.layerStatusChanged(layerA, front)
            }

            Image {
                id: layerB
                readonly property bool front: !wallpaperWindow.frontIsA
                anchors.fill: parent
                z: front ? 0 : 1
                visible: source.toString() !== "" && liveLayer.opacity < 0.999 && (front || wallpaperWindow.transitioning)
                sourceSize: wallpaperWindow.textureSize
                fillMode: Image.PreserveAspectCrop
                smooth: true
                asynchronous: true
                cache: true
                opacity: wallpaperWindow.layerOpacity(layerB, front)
                Behavior on opacity {
                    enabled: layerB.front
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
                onStatusChanged: wallpaperWindow.layerStatusChanged(layerB, front)
            }

            // Az uj kep a valaszto legyezojekent nyilik ki, ugyanabbol a lenti
            // csapbol. Csak az 1,1 mp-es atmenet idejere peldanyosul, kulonben
            // felesleges shader-allapotot tartana monitoronkent.
            Loader {
                id: fanEffectLoader
                anchors.fill: parent
                z: 2
                active: wallpaperWindow.transitioning && controller.shadersEnabled
                sourceComponent: Component {
                    ShaderEffect {
                        property var fromTexture: wallpaperWindow.frontImage
                        property var toTexture: wallpaperWindow.backImage
                        readonly property real progress: wallpaperWindow.progress
                        readonly property real aspect: width / Math.max(1, height)
                        // A csap a valaszto csapjanak helyen: lent kozepen, 56 px-re az
                        // aljatol (AppearanceStudio `fanPivotY`).
                        readonly property point origin: Qt.point(0.5, 1 - 56 / Math.max(1, height))
                        readonly property real texel: 1 / Math.max(1, height)
                        // Kulso valtasnal a legyezo a semmibol no ki, es a kep nem sotetul
                        // (a sotetitest a fole tett reteg adja).
                        readonly property real startLength: 0
                        readonly property real toShade: 0
                        readonly property real fromAspect: wallpaperWindow.imageAspect(wallpaperWindow.frontImage)
                        readonly property real toAspect: wallpaperWindow.imageAspect(wallpaperWindow.backImage)

                        visible: status !== ShaderEffect.Error
                        fragmentShader: Qt.resolvedUrl("shaders/wallpaper-fan.frag.qsb")
                    }
                }
            }

            NumberAnimation {
                id: fanAnimation
                target: wallpaperWindow
                property: "progress"
                from: 0
                to: 1
                duration: controller.transitionDuration
                easing.type: Easing.InOutSine
                onFinished: wallpaperWindow.finish()
            }

            // Az elo hatter a kep es a tus-atmenet folott; be- es kiuszik. A
            // kikapcsolt jelenet az elhalvanyulas utan bomlik le.
            Loader {
                id: liveLayer

                property string scene: controller.shownScene
                readonly property bool wanted: scene !== ""

                anchors.fill: parent
                z: 2.5
                active: wanted || opacity > 0
                sourceComponent: controller.liveComponent
                opacity: wanted && status === Loader.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutSine } }
                onSceneChanged: if (item && scene !== "") item.scene = scene
                onLoaded: {
                    // Alap hatterkent (nincs kivalasztott jelenet) a jelenet all;
                    // a shell indulasakor nincs bemutato, csak valasztaskor.
                    item.still = Qt.binding(() => controller.liveScene === "")
                    item.intro = Qt.binding(() => controller.fallbackGraceOver)
                    item.scene = scene
                }
                onStatusChanged: controller.updateSettled()
            }

            Rectangle {
                anchors.fill: parent
                z: 3
                color: "#000000"
                // Az elo jelenetek a sajat fenyuket maguk merik ki.
                opacity: liveLayer.wanted ? 0 : 0.10
                Behavior on opacity { NumberAnimation { duration: 700 } }
            }

            MouseArea {
                anchors.fill: parent
                z: 4
                acceptedButtons: Qt.LeftButton
                // A kattintott monitort adjuk tovabb, nem a fokuszaltat: a
                // valaszto ott nyiljon, ahova a felhasznalo kattintott.
                onDoubleClicked: controller.doubleClicked(wallpaperWindow.modelData)
            }
        }
    }
}
