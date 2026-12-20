import QtQuick

// Gorgos gorgetes Flickable-hoz es ListView-hoz, lendulet nelkul.
//
// A Qt sajat kerek-kezelese egy "flick"-et indit: amig az lecseng, a lista
// moving allapotban van, es az elso kattintast csak a megallitasra hasznalja,
// a sor nem kapja meg. Ez a kezelo a contentY-t rovid animacioval allitja,
// igy a lista nem kerul moving allapotba, es gorgetes utan azonnal lehet
// kattintani. Huzasra (erintes) a Flickable maga marad felelos.
//
// A lista szelen a kereket a legkozelebbi kulso, meg gorgetheto Flickable
// kapja meg (a WheelHandler elfogadott esemenyet a Qt nem adja tovabb).
//
// Hasznalat a Flickable/ListView gyerekekent:
//     SharedUi.WheelScroll { flickable: page }
WheelHandler {
    id: handler

    property Flickable flickable: null
    // Egy kerek-kattanas (120 egyseg) ennyi pixelt gorget.
    property real step: 72
    property real destination: 0

    function clamp(view, y) {
        var top = view.originY - view.topMargin
        var bottom = Math.max(top, view.originY + view.contentHeight + view.bottomMargin - view.height)
        return Math.max(top, Math.min(bottom, y))
    }

    function outerFlickable(view) {
        for (var item = view.parent; item; item = item.parent) {
            if (item.contentItem !== undefined && item.contentY !== undefined && item.flickableDirection !== undefined)
                return item
        }
        return null
    }

    // Igaz, ha a view gorgetheto volt ebbe az iranyba.
    function scrollView(view, delta, precise) {
        var animating = scrollAnimation.running && scrollAnimation.target === view
        // Csak az azonos iranyu kereklepeseket gyujtjuk. Iranyvaltaskor es
        // touchpadnel a lathato helyrol indulunk, a szelen is megallitva a mozgast.
        if (animating && (precise || (handler.destination - view.contentY) * delta > 0)) {
            scrollAnimation.stop()
            animating = false
        }
        var from = animating ? handler.destination : view.contentY
        var to = handler.clamp(view, from - delta)
        if (to === from)
            return false
        view.cancelFlick()
        scrollAnimation.stop()
        handler.destination = to
        if (precise) {
            view.contentY = to
        } else {
            scrollAnimation.target = view
            scrollAnimation.from = view.contentY
            scrollAnimation.to = to
            scrollAnimation.start()
        }
        return true
    }

    // Nelkule a WheelHandler a szulo elemet nagyitana.
    target: null
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

    onWheel: (event) => {
        if (event.angleDelta.y === 0 && event.pixelDelta.y === 0)
            return
        // A touchpad pixelben jelez, azt kozvetlenul kovetjuk.
        var precise = event.pixelDelta.y !== 0
        var delta = precise ? event.pixelDelta.y : event.angleDelta.y / 120 * handler.step
        for (var view = handler.flickable; view; view = handler.outerFlickable(view)) {
            if (view.interactive && handler.scrollView(view, delta, precise))
                return
        }
    }

    property NumberAnimation scrollAnimation: NumberAnimation {
        property: "contentY"
        duration: 160
        easing.type: Easing.OutCubic
    }

    property Connections dragWatcher: Connections {
        target: handler.flickable

        function onMovementStarted() {
            handler.scrollAnimation.stop()
        }
    }
}
