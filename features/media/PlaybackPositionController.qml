import QtQuick
import Quickshell.Io

// Quickshell only learns about a seek when the player emits the MPRIS "Seeked"
// signal, and several players emit it for DBus initiated seeks only. Reading
// the Position property straight off the bus keeps the timeline honest no
// matter where the seek came from; between reads the value is extrapolated so
// the display still ticks smoothly.
Item {
    id: controller

    property var backend: null
    property bool pending: false
    property bool legacyBackend: false
    property bool active: false
    property string dbusName: ""
    property string trackKey: ""
    property bool playing: false

    readonly property bool valid: baseStamp > 0 && failures < 3
    property real position: 0

    property real baseSeconds: 0
    property real baseStamp: 0
    property int failures: 0
    property int generation: 0
    property int probeGeneration: -1

    readonly property bool probeAllowed: active && dbusName !== "" && failures < 3

    width: 0
    height: 0
    visible: false

    onProbeAllowedChanged: if (probeAllowed) Qt.callLater(controller.requestProbe)
    onDbusNameChanged: reset()
    onTrackKeyChanged: beginTrackChange()
    onPlayingChanged: {
        // Folytataskor a szunet hossza ne adodjon hozza a poziciohoz.
        if (valid) {
            baseSeconds = position
            baseStamp = Date.now()
        }
        Qt.callLater(controller.requestProbe)
    }

    function reset() {
        baseSeconds = 0
        baseStamp = dbusName !== "" ? Date.now() : 0
        failures = 0
        position = 0
        generation++
        Qt.callLater(controller.requestProbe)
    }

    function beginTrackChange() {
        failures = 0
        generation++
        adopt(0)
        Qt.callLater(controller.requestProbe)
    }

    // Adopt a position we caused ourselves, so our own seeks show up instantly
    // instead of waiting for the next probe.
    function adopt(seconds) {
        baseSeconds = Math.max(0, seconds)
        baseStamp = Date.now()
        position = baseSeconds
        failures = 0
    }

    // A nev, a szam es a lejatszasi allapot egyszerre is valtozhat.
    // A callLater osszevonja oket es megvarja a backend koteset is.
    function requestProbe() {
        if (!probeAllowed || pending || probe.running) return
        probeGeneration = generation
        if (!backend || !backend.connected || legacyBackend) {
            probe.running = true
            return
        }
        pending = true
        backend.call("audio", "position", { player: dbusName }, (data, error) => {
            if (!controller) return
            controller.pending = false
            if (!controller.active) return
            if (controller.probeGeneration !== controller.generation) {
                Qt.callLater(controller.requestProbe)
                return
            }
            if (!error && data && typeof data.seconds === "number") {
                controller.adopt(data.seconds)
                return
            }
            // Regebbi daemonnal a panel elettartama alatt eleg egyszer probalni.
            if (error && error.code === "unknown_method") controller.legacyBackend = true
            probe.running = true
        }, 1500)
    }

    function applyProbe(text) {
        if (probeGeneration !== generation) {
            Qt.callLater(controller.requestProbe)
            return
        }
        var match = /int64\s+(-?\d+)/.exec(text || "")
        if (!match) {
            controller.failures += 1
            return
        }
        controller.failures = 0
        controller.adopt(parseInt(match[1], 10) / 1000000)
    }

    Process {
        id: probe
        command: ["gdbus", "call", "--session", "--dest", controller.dbusName,
            "--object-path", "/org/mpris/MediaPlayer2",
            "--method", "org.freedesktop.DBus.Properties.Get",
            "org.mpris.MediaPlayer2.Player", "Position"]
        onExited: {
            if (probeGeneration !== controller.generation)
                Qt.callLater(controller.requestProbe)
        }
        stdout: StdioCollector { onStreamFinished: controller.applyProbe(this.text || "") }
    }

    // Szuneteltetett lejatszonal nem pollozunk 2 masodpercenkent: a nyitaskori
    // es allapotvaltaskori probe mar lekerte a pontos allast.
    Timer {
        interval: 2000
        running: controller.probeAllowed && controller.playing
        repeat: true
        onTriggered: Qt.callLater(controller.requestProbe)
    }

    Timer {
        interval: 500
        running: controller.active && controller.valid && controller.playing
        repeat: true
        onTriggered: controller.position = controller.baseSeconds + (Date.now() - controller.baseStamp) / 1000
    }
}
