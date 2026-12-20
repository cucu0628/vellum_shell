import QtQuick
import QtQuick.Shapes

// Hatterkep-lap a legyezoben: a kep egy fuggoleges szelete, a lap ekjebe
// vagva. Felirat nincs rajta -- a nevet a bal oldali cim mondja ki, egyszer.
// Az elo hattereknel a lap maga a futo jelenet (a WallpaperController adja).
Item {
    id: blade

    property var entry: null
    property bool focused: false
    property real length: height
    property real baseLength: height
    property real maxLength: height
    property real tanHalf: 0.1
    property real hubRadius: 38
    property string serifFamily: ""
    // Amig a legyezo meg nem adta meg, nem kerunk kepet: kulonben egyszer
    // rossz meretben, aztan ujra toltene.
    property size textureSize: Qt.size(0, 0)
    readonly property bool sized: textureSize.width > 0 && textureSize.height > 0
    property var imageSource: function (path) { return path }
    property Component liveComponent: null
    readonly property bool live: !!entry && entry.kind === "live"

    // A textura a legnagyobb lap keretenek meretu, aljaval a csapon: igy a
    // lap hosszanak valtozasa csak tobbet vagy kevesebbet mutat a kepbol, nem
    // nyujtja.
    readonly property real frameWidth: 2 * maxLength * tanHalf
    readonly property real frameHeight: maxLength

    Image {
        id: picture

        visible: false
        width: blade.frameWidth
        height: blade.frameHeight
        source: blade.entry && blade.sized && !blade.live ? blade.imageSource(blade.entry.path) : ""
        sourceSize: blade.textureSize
        fillMode: Image.PreserveAspectCrop
        // A puszta Image texturaja a teljes dekodolt kep, a vagas nelkul: a
        // reteg viszont azt adja, amit a Crop mutatna. A reteget nem szabad
        // menet kozben kapcsolgatni, mert a ShapePath.fillItem csak a kezdeti
        // textureProvider-re iratkozik fel, kulonben feher eket rajzol.
        layer.enabled: true
        layer.smooth: true
        retainWhileLoading: true
        asynchronous: true
        smooth: true
        cache: false
    }

    Item {
        id: liveLayer

        visible: false
        width: blade.frameWidth
        height: blade.frameHeight
        layer.enabled: scene.active
        layer.smooth: true

        Loader {
            id: scene

            anchors.fill: parent
            active: blade.live && !!blade.liveComponent
            sourceComponent: blade.liveComponent
            onLoaded: item.scene = Qt.binding(() => blade.entry ? blade.entry.id : "")
        }
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        visible: blade.live ? scene.status === Loader.Ready : picture.status === Image.Ready

        ShapePath {
            strokeWidth: -1
            fillItem: blade.live ? liveLayer : picture
            fillTransform: PlanarTransform.fromTranslate((blade.width - blade.frameWidth) / 2,
                                                         blade.height - blade.frameHeight)
            startX: blade.width / 2
            startY: blade.height
            PathLine { x: 0; y: 0 }
            PathLine { x: blade.width; y: 0 }
            PathLine { x: blade.width / 2; y: blade.height }
        }
    }
}
