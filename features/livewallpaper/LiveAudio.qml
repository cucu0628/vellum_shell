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

    property var levels: []
    property var slowLevels: []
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

    function target(index) {
        var value = spectrum && spectrum.length > index ? spectrum[index] : 0
        return Math.max(0, Math.min(1, value / 100))
    }

    function approach(current, goal, up, down, dt) {
        var rate = goal > current ? up : down
        var next = current + (goal - current) * (1 - Math.exp(-rate * dt))
        return Math.abs(next) < 0.0005 ? 0 : next
    }

    function step(dt) {
        var fast = []
        var slow = []
        var sums = [0, 0, 0]
        var total = 0

        for (var i = 0; i < bandCount; i++) {
            var goal = target(i)
            var level = approach(levels.length > i ? levels[i] : 0, goal, 22, 5, dt)
            fast.push(level)
            slow.push(approach(slowLevels.length > i ? slowLevels[i] : 0, goal, 3, 1.2, dt))
            if (i < 5) sums[0] += level
            else if (i < 16) sums[1] += level
            else sums[2] += level
            total += level
        }

        levels = fast
        slowLevels = slow
        packed = pack(fast)
        packedSlow = pack(slow)

        bass = approach(bass, Math.pow(sums[0] / 5, 1.3), 14, 3, dt)
        mid = approach(mid, sums[1] / 11, 6, 2, dt)
        high = approach(high, Math.min(1, sums[2] / 16 * 1.6), 12, 3, dt)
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
