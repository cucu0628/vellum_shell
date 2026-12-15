.pragma library

// A Caps Lock allapota a begepelt betubol. A Wayland nem adja at a
// billentyuzet LED-jeit a kliensnek, de egy betu elarulja: nagybetu Shift
// nelkul (vagy kisbetu Shifttel) csak bekapcsolt Caps Lockkal jon. Nem betu
// eseten `null`: az allapot ismeretlen, a korabbi ertek marad.
function capsFromEvent(event, current) {
    if (event.key === Qt.Key_CapsLock) return !current
    var text = event.text
    if (!text || text.length !== 1) return null
    var lower = text.toLowerCase()
    var upper = text.toUpperCase()
    if (lower === upper) return null
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    return (text === upper) !== shift
}
