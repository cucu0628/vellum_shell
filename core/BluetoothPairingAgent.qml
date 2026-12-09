import QtQuick
import Quickshell.Io

// BlueZ csak akkor tud megerositest igenylo parositast befejezni, ha a buszon
// van regisztralt agent. A rendszeren ezt semmi mas nem adja, ezert amig egy
// felulet (a Bluetooth popup vagy a Settings > Bluetooth oldal) parositani
// akar, egy `bluetoothctl` munkamenet fut mellette agentkent, es a passkey
// kerdeset ez a komponens adja tovabb.
//
// A BlueZ a `Pair` hivast a hivo sajat agentjehez iranyitja, igy ket egyszerre
// futo peldany sem veszi el egymas kerdeseit.
Item {
    id: agent

    // Amig igaz, fut a bluetoothctl munkamenet.
    property bool active: false
    property string pairingAddress: ""
    property string pairingLabel: ""
    property string pairingPasskey: ""
    property string pairingPrompt: ""
    property bool pairingWaiting: false
    property bool pairingBusy: false
    property string agentStatus: ""
    readonly property bool running: session.running

    property string _tail: ""
    property int _consumed: 0

    // Hibauzenet a feluletnek (sikertelen vagy idotullepett parositas).
    signal failed(string message)

    function stripControl(line) {
        return (line || "")
            .replace(/\u001b\[[0-9;?]*[A-Za-z]/g, "")
            .replace(/\r/g, "")
            .replace(/^\[[^\]]*\]# ?/, "")
            .replace(/^\[bluetoothctl\]> ?/, "")
            .trim()
    }

    // A bluetoothctl a passkey kerdest sorvege nelkuli readline promptkent
    // irja ki, ezert a kimenetet darabonkent dolgozzuk fel, es a lezaratlan
    // farok is atnezesre kerul.
    function consume(text) {
        var full = text || ""
        if (full.length < _consumed) _consumed = 0
        var fresh = full.slice(_consumed)
        _consumed = full.length
        if (fresh === "") return

        _tail += fresh
        var parts = _tail.split("\n")
        _tail = parts.pop()
        for (var i = 0; i < parts.length; i++) handleLine(parts[i])
        if (_tail !== "") handleLine(_tail)
    }

    function send(command) {
        if (!session.running) return false
        session.write(command + "\n")
        return true
    }

    function startPairing(address, label) {
        if (!address) return false
        if (!session.running) {
            failed("Pairing service is not running")
            return false
        }
        pairingAddress = address
        pairingLabel = label || address
        pairingPasskey = ""
        pairingPrompt = ""
        pairingWaiting = false
        pairingBusy = true
        send("pair " + address)
        return true
    }

    function confirmPairing(accept) {
        if (!pairingWaiting) return
        send(accept ? "yes" : "no")
        pairingWaiting = false
        pairingPrompt = accept ? "Confirming..." : "Cancelled"
        if (!accept) pairingBusy = false
    }

    function cancelPairing() {
        if (pairingAddress !== "") send("cancel-pairing " + pairingAddress)
        resetPairing()
    }

    function resetPairing() {
        agentStatus = ""
        pairingAddress = ""
        pairingLabel = ""
        pairingPasskey = ""
        pairingPrompt = ""
        pairingWaiting = false
        pairingBusy = false
    }

    function handleLine(raw) {
        var line = stripControl(raw)
        if (line === "") return
        if (pairingBusy && !/^\[(NEW|CHG|DEL)\]/.test(line)) agentStatus = line

        var passkey = /Confirm passkey (\d+)/i.exec(line)
        if (passkey) {
            pairingPasskey = passkey[1]
            pairingPrompt = "Confirm this code on the device"
            pairingWaiting = true
            return
        }

        if (/Authorize service/i.test(line)) {
            send("yes")
            return
        }

        if (/Request (PIN code|passkey)/i.test(line)) {
            pairingPrompt = "Enter the code shown on the device"
            return
        }

        if (/Pairing successful/i.test(line)) {
            pairingPrompt = "Paired successfully"
            pairingWaiting = false
            if (pairingAddress !== "") {
                send("trust " + pairingAddress)
                send("connect " + pairingAddress)
            }
            doneTimer.restart()
            return
        }

        var failure = /Failed to pair:?\s*(.*)$/i.exec(line)
        if (failure) {
            resetPairing()
            failed("Pairing failed: " + (failure[1] !== "" ? failure[1].replace("org.bluez.Error.", "") : "Unknown error"))
        }
    }

    onActiveChanged: if (!active) resetPairing()

    width: 0
    height: 0
    visible: false

    Process {
        id: session

        command: ["bluetoothctl"]
        running: agent.active
        stdinEnabled: true

        onRunningChanged: {
            agent._consumed = 0
            agent._tail = ""
        }

        stdout: StdioCollector {
            waitForEnd: false
            onDataChanged: agent.consume(this.text || "")
        }
    }

    Timer {
        id: doneTimer

        interval: 1500
        onTriggered: agent.resetPairing()
    }

    // A BlueZ nem jelez hibat, ha a tuloldal egyszeruen nem valaszol: a
    // kiserletet ilyenkor feladjuk, nem porog orokke.
    Timer {
        interval: 60000
        running: agent.pairingBusy
        onTriggered: {
            agent.cancelPairing()
            agent.failed("Pairing timed out")
        }
    }
}
