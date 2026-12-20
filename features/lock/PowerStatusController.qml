import QtQuick
import Quickshell.Io

QtObject {
    id: root

    // Csak akkus gepen nem ures ("82%, charging"); asztali gepen nincs mit
    // mutatni.
    property string powerText: ""

    function refreshPowerStatus() {
        powerFetcher.command = ["sh", "-c", "for b in /sys/class/power_supply/BAT*; do [ -r \"$b/capacity\" ] || continue; cap=$(cat \"$b/capacity\"); status=$(cat \"$b/status\" 2>/dev/null); status=$(printf '%s' \"$status\" | tr '[:upper:]' '[:lower:]'); if [ -n \"$status\" ]; then printf '%s%%, %s\\n' \"$cap\" \"$status\"; else printf '%s%%\\n' \"$cap\"; fi; exit; done"]
        powerFetcher.running = true
    }

    property Process powerFetcher: Process {
        stdout: StdioCollector {
            onStreamFinished: root.powerText = (this.text || "").trim()
        }
    }
}
