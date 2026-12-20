pragma ComponentBehavior: Bound

import QtQuick
import "../../ui" as SharedUi

// Egy elo hatter-jelenet: egyetlen, a teljes feluletet kitolto shader
// (shaders/<scene>.frag). A hatterkep-ablak es a valaszto kartyaja is ezt
// hozza letre; a hang-elemzes (LiveAudio) kozos.
Item {
    id: live

    // A LiveScenes egyik azonositoja.
    property string scene: ""
    property var audio: null
    property var theme: null
    // Igaz, ha a jelenet csak alap hatterkent latszik (nincs kivalasztva):
    // ilyenkor a mozgo jelenet sem mozdul.
    property bool still: false
    // Hamis, amig nem kell bemutato (pl. a shell indulasakor): a jelenet
    // ilyenkor rogton a nyugalmi helyzeteben jelenik meg.
    property bool intro: true

    // A `motion` jelenetek bemutatoja: kivalasztaskor a jelenet egyszer
    // lehullamzik, es lassulva megall a nyugalmi helyzeteben (clock = 0),
    // utana all. A shader `time`-ja ez az ora.
    property real clock: 0

    NumberAnimation {
        id: settle

        target: live
        property: "clock"
        from: -6
        to: 0
        duration: 3000
        easing.type: Easing.OutCubic
    }

    function play() {
        if (catalog.moves(scene) && !still && intro) {
            settle.restart()
        } else {
            settle.stop()
            clock = 0
        }
    }

    onSceneChanged: play()
    onStillChanged: play()

    // A hatterablak sajat koordinatai: nincs globalis egerlekerdezes.
    // Az asztalt elhagyva a retegek finoman visszacsusznak kozepre.
    HoverHandler {
        id: pointer
        enabled: live.scene === "parallax" && !live.still
        blocking: false
    }

    readonly property bool tracking: pointer.enabled && pointer.hovered
    readonly property real parallaxStrength: 0.25
    property real panX: tracking ? parallaxStrength * (2 * pointer.point.position.x / Math.max(1, width) - 1) : 0
    property real panY: tracking ? parallaxStrength * (2 * pointer.point.position.y / Math.max(1, height) - 1) : 0
    Behavior on panX { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    Behavior on panY { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    readonly property var feed: catalog.reactsToMusic(scene) ? audio : null

    LiveScenes {
        id: catalog
    }

    // A `logoMask` texturat csak az `enso` jelenet hasznalja; a tobbi jelenetnel
    // ne foglaljunk 512x512-es CurveRenderer + FBO texturat, es statikuskent
    // (`live: false`) egyszer rajzoljuk ki.
    Loader {
        id: logoLoader

        active: live.scene === "enso"
        width: 0
        height: 0
        sourceComponent: Component {
            Item {
                readonly property alias texture: logoTexture

                SharedUi.ShellLogo {
                    id: logo

                    size: 512
                    color: "white"
                }

                ShaderEffectSource {
                    id: logoTexture

                    sourceItem: logo
                    hideSource: true
                    live: false
                    textureSize: Qt.size(512, 512)
                    smooth: true
                    width: 0
                    height: 0
                }
            }
        }
    }

    // Jelenet nelkul nincs ShaderEffect: ures `fragmentShader` mellett a
    // beepitett alapshader egy `source` texturat varna.
    Loader {
        anchors.fill: parent
        active: live.scene !== ""
        sourceComponent: sceneEffect
    }

    Component {
        id: sceneEffect

        ShaderEffect {
            visible: status !== ShaderEffect.Error

            property vector4d b0: live.feed ? live.feed.packed[0] : Qt.vector4d(0, 0, 0, 0)
            property vector4d b1: live.feed ? live.feed.packed[1] : Qt.vector4d(0, 0, 0, 0)
            property vector4d b2: live.feed ? live.feed.packed[2] : Qt.vector4d(0, 0, 0, 0)
            property vector4d b3: live.feed ? live.feed.packed[3] : Qt.vector4d(0, 0, 0, 0)
            property vector4d b4: live.feed ? live.feed.packed[4] : Qt.vector4d(0, 0, 0, 0)
            property vector4d b5: live.feed ? live.feed.packed[5] : Qt.vector4d(0, 0, 0, 0)
            property vector4d b6: live.feed ? live.feed.packed[6] : Qt.vector4d(0, 0, 0, 0)
            property vector4d b7: live.feed ? live.feed.packed[7] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s0: live.feed ? live.feed.packedSlow[0] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s1: live.feed ? live.feed.packedSlow[1] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s2: live.feed ? live.feed.packedSlow[2] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s3: live.feed ? live.feed.packedSlow[3] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s4: live.feed ? live.feed.packedSlow[4] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s5: live.feed ? live.feed.packedSlow[5] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s6: live.feed ? live.feed.packedSlow[6] : Qt.vector4d(0, 0, 0, 0)
            property vector4d s7: live.feed ? live.feed.packedSlow[7] : Qt.vector4d(0, 0, 0, 0)
            readonly property real aspect: width / Math.max(1, height)
            readonly property real pixelHeight: Math.max(1, height)
            readonly property real time: live.feed ? live.feed.elapsed : live.clock
            readonly property real bass: live.feed ? live.feed.bass : 0
            readonly property real mid: live.feed ? live.feed.mid : 0
            readonly property real high: live.feed ? live.feed.high : 0
            readonly property real kick: live.feed ? live.feed.kick : 0
            readonly property real presence: live.feed ? live.feed.presence : 0
            readonly property color bgColor: live.theme ? live.theme.background : "#131318"
            readonly property color fgColor: live.theme ? live.theme.foreground : "#e8ddc7"
            readonly property color accentColor: live.theme ? live.theme.accent : "#c2c1ff"
            readonly property vector2d pan: Qt.vector2d(live.panX, live.panY)
            readonly property var logoMask: logoLoader.item ? logoLoader.item.texture : null

            fragmentShader: Qt.resolvedUrl("shaders/" + live.scene + ".frag.qsb")
        }
    }
}
