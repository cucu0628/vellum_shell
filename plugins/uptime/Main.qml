import QtQuick
import Quickshell.Io

// Shared state: one instance while the plugin is enabled. The bar widget on
// every monitor and the settings panel read it through `api.main`.
QtObject {
    id: root

    property var api: null

    property real seconds: 0
    readonly property bool compact: api ? api.setting("compact", false) : false
    readonly property string label: format(seconds, compact)

    function format(total, short) {
        var minutes = Math.floor(total / 60) % 60;
        var hours = Math.floor(total / 3600) % 24;
        var days = Math.floor(total / 86400);
        if (short)
            return (days > 0 ? days + "d " : "") + hours + ":" + (minutes < 10 ? "0" : "") + minutes;
        if (days > 0)
            return days + "d " + hours + "h";
        return hours > 0 ? hours + "h " + minutes + "m" : minutes + "m";
    }

    // /proc/uptime has no change notification, so a minute timer re-reads
    // it. Keep timers this slow: a plugin runs inside the shell process.
    property FileView source: FileView {
        path: "/proc/uptime"
        printErrors: false
        onLoaded: root.seconds = parseFloat(text().split(" ")[0]) || 0
    }

    property Timer tick: Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.source.reload()
    }

    Component.onCompleted: if (api) api.log("started")
}
