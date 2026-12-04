import QtQuick
import "."

// Hatterkep-kartya a ferde carouselben: maga a kep, egyenesen allva. Felirat
// nincs rajta -- a nevet a carousel alatti sor mondja ki, egyszer. Az elo
// hattereknel a kartya maga a futo jelenet (a WallpaperController adja).
Item {
    id: card

    property var entry: null
    property bool focused: false
    property real skew: -0.35
    // Amig a carousel meg nem adta meg, nem kerunk kepet: kulonben egyszer
    // rossz meretben, aztan ujra toltene.
    property size textureSize: Qt.size(0, 0)
    readonly property bool sized: textureSize.width > 0 && textureSize.height > 0
    property var imageSource: function (path) { return path }
    property Component liveComponent: null
    readonly property bool live: !!entry && entry.kind === "live"

    Upright {
        skew: card.skew

        Loader {
            anchors.fill: parent
            active: card.live && !!card.liveComponent
            sourceComponent: card.liveComponent
            onLoaded: item.scene = Qt.binding(() => card.entry ? card.entry.id : "")
        }

        Image {
            anchors.fill: parent
            visible: !card.live
            source: card.entry && card.sized && !card.live ? card.imageSource(card.entry.path) : ""
            // A carousel adja, allandoan: a kijeloles valtasa ne toltse ujra a kepet.
            sourceSize: card.textureSize
            retainWhileLoading: true
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            cache: true
        }
    }
}
