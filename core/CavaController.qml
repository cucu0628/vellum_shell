import QtQuick
import Quickshell.Io

Item {
    id: controller

    property bool active: false
    property bool available: false
    // A savbeli jelzo 6 erteke, 0..100: a spektrum atlagolva.
    property var values: [0, 0, 0, 0, 0, 0]
    // A teljes spektrum a dashboardnak, 0..100.
    property var spectrum: []
    // Egyetlen, allando beallitas: egy mod-valtas ujrainditana a cavat, es a
    // zene kozben egy pillanatra megallna a kijelzes. 32 sav 30 fps-sel
    // merve ~1% CPU.
    readonly property int barCount: 32

    width: 0
    height: 0
    visible: false

    function syncProcess() {
        var shouldRun = available && active
        if (cavaProcess.running !== shouldRun) cavaProcess.running = shouldRun
    }

    onActiveChanged: syncProcess()
    onAvailableChanged: syncProcess()
    // A spektrumbol a jelzo 6 erteke: egyenlo savok atlaga.
    function downsample(source) {
        var result = null
        var chunk = source.length / 6
        for (var i = 0; i < 6; i++) {
            var sum = 0
            var from = Math.floor(i * chunk)
            var to = Math.floor((i + 1) * chunk)
            for (var j = from; j < to; j++) sum += source[j]
            var average = Math.round(sum / Math.max(1, to - from))
            if (average !== values[i]) {
                if (!result) result = values.slice()
                result[i] = average
            }
        }
        return result
    }

    Process {
        id: availabilityCheck
        command: ["sh", "-c", "command -v cava >/dev/null 2>&1"]
        onExited: exitCode => controller.available = exitCode === 0
    }

    Process {
        id: cavaProcess
        // A konfig a mktemp sajat, 0600-as fajljaba kerul (nem egy kitalalhato
        // /tmp nevre). A torles kesleltetett: az `exec` utan mar nincs shell,
        // ami egy EXIT trapet lefuttatna, a cava pedig csak indulaskor olvas.
        command: ["sh", "-c", "cfg=$(mktemp \"${XDG_RUNTIME_DIR:-/tmp}/vellum-cava.XXXXXX\") || exit 1\n"
            + "cat > \"$cfg\" <<'EOF'\n"
            + "[general]\n"
            + "framerate=30\n"
            + "bars=" + controller.barCount + "\n"
            // Automatikus erzekenyseg: a csucsok halk es hangos zenenel is a
            // 0..100 tartomany felso reszebe esnek.
            + "autosens=1\n"
            + "sensitivity=100\n"
            + "lower_cutoff_freq=50\n"
            + "higher_cutoff_freq=12000\n\n"
            + "[output]\n"
            + "method=raw\n"
            + "raw_target=/dev/stdout\n"
            + "data_format=ascii\n"
            + "ascii_max_range=100\n"
            + "channels=mono\n"
            + "mono_option=average\n\n"
            + "[smoothing]\n"
            + "noise_reduction=35\n"
            + "integral=90\n"
            + "gravity=95\n"
            + "ignore=2\n"
            + "monstercat=1.5\n"
            + "EOF\n"
            + "(sleep 5; rm -f \"$cfg\") >/dev/null 2>&1 &\n"
            + "exec cava -p \"$cfg\" < /dev/null"]

        onRunningChanged: {
            if (running) return
            controller.values = [0, 0, 0, 0, 0, 0]
            controller.spectrum = []
            Qt.callLater(controller.syncProcess)
        }

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                var parts = data.split(";")
                var count = controller.barCount
                if (parts.length < count) return

                var previous = controller.spectrum
                var next = previous.length === count ? null : []
                for (var i = 0; i < count; i++) {
                    var value = parseInt(parts[i], 10) || 0
                    if (!next && value !== previous[i]) next = previous.slice(0, i)
                    if (next) next.push(value)
                }
                if (!next) return
                controller.spectrum = next
                var averages = controller.downsample(next)
                if (averages) controller.values = averages
            }
        }
    }

    Component.onCompleted: availabilityCheck.running = true
}
