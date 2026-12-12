import QtQuick

// Az elo hatterek kozos hang-elemzese. A cava 30 fps-sel jelez; itt,
// kepkockankent simitjuk (igy nagy frissitesu kijelzon is folyamatos), es
// ebbol szamoljuk a jelenetek bemeneteit:
//
//   levels / slowLevels: a gyors es a lomha spektrum, 0..1, negyesevel
//                        csomagolva a shadernek (packed / packedSlow);
//   bass, mid, high:     a harom tartomany energiaja;
//   kick:                basszus-utes, 1-rol gyorsan lecseng;
//   presence:            az osszhangero lassan simitva -- csendben 0.
//
// Az ido (`elapsed`) akkor is halad, ha csend van: az elo hatter zene nelkul is
// lassan mozog; zene alatt kisse gyorsabban.
Item {
    id: audio

    // A cava 0..100 erteku spektruma (core/CavaController.qml).
    property var spectrum: []
    // Igaz, amig legalabb egy elo hatter latszik.
    property bool running: false
    readonly property int bandCount: 32

    readonly property var levels: Array(bandCount).fill(0)
    readonly property var slowLevels: Array(bandCount).fill(0)
    property var packed: zeroPack()
    property var packedSlow: zeroPack()
    property real bass: 0
    property real mid: 0
    property real high: 0
    property real kick: 0
    property real presence: 0
    property real elapsed: 0

    // A basszus lassu atlaga: ehhez kepest ugrik meg egy utes.
    property real bassFloor: 0
    property real kickCooldown: 0

    width: 0
    height: 0
    visible: false

    function zeroPack() {
        var result = []
        for (var i = 0; i < 8; i++) result.push(Qt.vector4d(0, 0, 0, 0))
        return result
    }

    function pack(values) {
        var result = []
        for (var i = 0; i < 8; i++)
            result.push(Qt.vector4d(values[i * 4], values[i * 4 + 1], values[i * 4 + 2], values[i * 4 + 3]))
        return result
    }

    // A bemenet 30 Hz-en valtozik, a simitas a kijelzo sebessegevel fut.
    readonly property var targets: {
        var result = []
        for (var i = 0; i < bandCount; i++) {
            var value = spectrum && spectrum.length > i ? spectrum[i] : 0
            result.push(Math.max(0, Math.min(1, value / 100)))
        }
        return result
    }

    function approach(current, goal, up, down, dt) {
        var rate = goal > current ? up : down
        var next = current + (goal - current) * (1 - Math.exp(-rate * dt))
        return Math.abs(next) < 0.0005 ? 0 : next
    }

    function step(dt) {
        // A ket munkatomb helyben frissul. A shaderek csak a csomagolt
        // vektorokat latjak, azokat is csak valtozaskor kell ujraepiteni.
        var fast = levels
        var slow = slowLevels
        var goals = targets
        var fastUp = 1 - Math.exp(-22 * dt)
        var fastDown = 1 - Math.exp(-5 * dt)
        var slowUp = 1 - Math.exp(-3 * dt)
        var slowDown = 1 - Math.exp(-1.2 * dt)
        var fastChanged = false
        var slowChanged = false
        var lowSum = 0, midSum = 0, highSum = 0
        var total = 0

        for (var i = 0; i < bandCount; i++) {
            var goal = goals[i]
            var level = fast[i] + (goal - fast[i]) * (goal > fast[i] ? fastUp : fastDown)
            var tail = slow[i] + (goal - slow[i]) * (goal > slow[i] ? slowUp : slowDown)
            if (level < 0.0005) level = 0
            if (tail < 0.0005) tail = 0
            if (fast[i] !== level) {
                fast[i] = level
                fastChanged = true
            }
            if (slow[i] !== tail) {
                slow[i] = tail
                slowChanged = true
            }
            if (i < 5) lowSum += level
            else if (i < 16) midSum += level
            else highSum += level
            total += level
        }

        if (fastChanged) packed = pack(fast)
        if (slowChanged) packedSlow = pack(slow)

        bass = approach(bass, Math.pow(lowSum / 5, 1.3), 14, 3, dt)
        mid = approach(mid, midSum / 11, 6, 2, dt)
        high = approach(high, Math.min(1, highSum / 16 * 1.6), 12, 3, dt)
        presence = approach(presence, Math.min(1, total / bandCount * 3), 3, 0.5, dt)

        bassFloor = approach(bassFloor, bass, 1.3, 1.3, dt)
        kickCooldown = Math.max(0, kickCooldown - dt)
        if (kickCooldown === 0 && bass > 0.35 && bass - bassFloor > 0.1) {
            kick = 1
            kickCooldown = 0.22
        } else {
            kick = approach(kick, 0, 0, 4, dt)
        }

        elapsed += dt * (1 + 0.8 * presence)
    }

    FrameAnimation {
        running: audio.running
        // Egy elakadt kepkocka (pl. monitor-ebredes) utan ne ugorjon.
        onTriggered: audio.step(Math.min(frameTime, 0.1))
    }
}
