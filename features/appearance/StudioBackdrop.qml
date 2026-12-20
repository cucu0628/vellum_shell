import QtQuick

// A studio teljes kepernyos hattere: a kijelolt (vagy az aktualis) hatterkep,
// atuszassal. Gyors lapozasnal rovid kesleltetessel tolt, hogy ne dekodoljon
// minden atfutott kepet teljes meretben. Az elo hattereknel a futo jelenet
// kerul ide a WallpaperController komponensebol.
Item {
    id: backdrop

    // Hatterkep utvonala vagy `live:<jelenet>`.
    property string target: ""
    property var imageSource: function (path) { return path }
    property Component liveComponent: null
    // Amig nulla, nem tolt: a kepernyo merete meg nem ismert.
    property size textureSize: Qt.size(0, 0)
    property color fallback: "#11130f"

    readonly property bool live: target.indexOf("live:") === 0
    readonly property string liveId: live ? target.slice(5) : ""
    readonly property bool sized: textureSize.width > 0 && textureSize.height > 0

    property bool frontIsA: true
    readonly property Image front: frontIsA ? layerA : layerB
    readonly property Image back: frontIsA ? layerB : layerA
    property string pending: ""

    clip: true

    onTargetChanged: settle.restart()
    onSizedChanged: if (sized) load()
    Component.onCompleted: load()

    Timer {
        id: settle
        interval: 90
        onTriggered: backdrop.load()
    }

    function load() {
        if (!sized || live || target === "") return
        var source = imageSource(target)
        if (String(front.source) === source) {
            pending = ""
            return
        }
        pending = source
        back.source = source
        if (back.status === Image.Ready) swap()
    }

    function swap() {
        pending = ""
        frontIsA = !frontIsA
        fadeIn.target = front
        fadeIn.restart()
    }

    function settled(layer) {
        if (layer === back && pending !== "" && String(layer.source) === pending
                && layer.status === Image.Ready)
            swap()
    }

    Rectangle {
        anchors.fill: parent
        color: backdrop.fallback
    }

    Image {
        id: layerA

        anchors.fill: parent
        z: backdrop.frontIsA ? 1 : 0
        visible: !backdrop.live && source.toString() !== ""
        sourceSize: backdrop.textureSize
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        onStatusChanged: backdrop.settled(layerA)
    }

    Image {
        id: layerB

        anchors.fill: parent
        z: backdrop.frontIsA ? 0 : 1
        opacity: 0
        visible: !backdrop.live && source.toString() !== ""
        sourceSize: backdrop.textureSize
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        onStatusChanged: backdrop.settled(layerB)
    }

    NumberAnimation {
        id: fadeIn
        property: "opacity"
        from: 0
        to: 1
        duration: 320
        easing.type: Easing.OutCubic
        // Az atuszas vegen elengedjuk a takart regi hatterkep texturajat.
        onFinished: if (backdrop.pending === "") backdrop.back.source = ""
    }

    Loader {
        anchors.fill: parent
        z: 2
        active: backdrop.live && !!backdrop.liveComponent
        sourceComponent: backdrop.liveComponent
        onLoaded: item.scene = Qt.binding(() => backdrop.liveId)
    }
}
