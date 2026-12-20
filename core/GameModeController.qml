import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

// Jatek mod: amig egy teljes kepernyos alkalmazas (jatek, film) vagy egy
// ismert jatekablak van elol, a shell visszaveszi a sajat munkajat, hogy a
// jateknak maradjon a CPU es a GPU.
//
// Ez a kontroller csak eldonti, hogy aktiv-e, es a kompozitor-reszt (Hyprland
// animaciok, blur, arnyek) a backendnek adja at. A tobbi hatast (cava, rendszer-
// statisztika, elo hatter, ertesitesek, kepernyovedo) a shell.qml koti az
// `active`-hoz, mert azok a sajat controlleruk dontesei.
//
// Az eszleles ket lepcsos. A foreign-toplevel protokoll olcson, esemenyre
// megmondja, van-e egyaltalan teljes kepernyos ablak (a maximalizalast
// megkulonbozteti). Hogy az latszik-e, vagy egy masik munkaterulet melyen
// var, azt csak a Hyprland tudja: ilyenkor -- es csak ilyenkor -- egy
// `hyprctl` lekerdezes dont, ablak- es munkaterulet-esemenyekre. A Quickshell
// sajat Hyprland monitor- es munkaterulet-modellje a Lua-s Hyprlanddel ures
// vagy -1-es azonositokat ad, ezert arra nem epitunk.
Item {
    id: controller

    property var settings: null
    property var backend: null

    // Kezi felulbiralas: "" = automatikus, "on" / "off" = a felhasznalo dontott.
    // Futasideju, nem mentjuk: egy ujrainditas utan ismet az eszleles dont.
    property string manualState: ""

    readonly property bool autoDetect: setting("auto", true) !== false
    readonly property bool tuneCompositor: setting("compositor", true) !== false
    readonly property bool silenceNotifications: setting("silenceNotifications", true) !== false
    // Ablakosan futo jatekok is (pl. Minecraft ablakban). A Steam/Proton
    // `steam_app_<id>`, a gamescope es a Wine `.exe` osztalyt ad.
    readonly property string windowClassPattern: setting("windowClasses", "^(steam_app_\\d+|gamescope|.*[Mm]inecraft.*|.*\\.exe)$")

    // Van-e barhol teljes kepernyos ablak (latszik-e, az mas kerdes).
    readonly property bool anyFullscreen: {
        var toplevels = ToplevelManager.toplevels.values
        for (var i = 0; i < toplevels.length; i++) {
            if (toplevels[i] && toplevels[i].fullscreen) return true
        }
        return false
    }
    // Fut-e valahol ismert jatekablak (ablakosan is).
    readonly property bool anyGameWindow: {
        var toplevels = ToplevelManager.toplevels.values
        for (var i = 0; i < toplevels.length; i++) {
            if (toplevels[i] && matchesGameClass(toplevels[i].appId || "")) return true
        }
        return false
    }
    // Azon monitorok neve, ahol most tenyleg egy teljes kepernyos ablak latszik.
    // Ott a felso sav is takarasban van.
    property var visibleFullscreenMonitors: []
    // Latszik-e egy jatekablak valamelyik monitoron. Szandekosan nem a fokusz:
    // `follow_mouse` mellett az egerrel atnyulva a masik ablakra a jatek mod
    // kepkockankent ki-be kapcsolna, pedig a jatek ugyanugy latszik es fut.
    property bool visibleGameWindow: false
    readonly property var fullscreenMonitors: anyFullscreen ? visibleFullscreenMonitors : []
    readonly property bool fullscreenActive: fullscreenMonitors.length > 0
    readonly property bool gameVisible: anyGameWindow && visibleGameWindow
    readonly property bool detected: fullscreenActive || gameVisible

    // Az eszleles bekapcsolaskor azonnal, kikapcsolaskor csak `releaseDelay`
    // csend utan ervenyes: egy gyors oda-vissza munkaterulet-valtas igy nem
    // kapcsolgatja a Hyprland-effekteket es az ertesiteseket.
    property bool detectedSettled: false
    readonly property int releaseDelay: 4000

    readonly property bool active: manualState === "on" || (manualState !== "off" && autoDetect && detectedSettled)
    // Mi tartja bekapcsolva: a settings oldal es az IPC `status` ezt mutatja.
    readonly property string reason: manualState === "on" ? "manual"
        : !active ? "" : fullscreenActive ? "fullscreen" : gameVisible ? "game" : "releasing"
    readonly property bool compositorWanted: active && tuneCompositor

    function setting(key, fallback) {
        return settings ? settings.value("gameMode", key, fallback) : fallback
    }

    // A `hyprctl -j monitors` es `clients` kimenetebol: melyik monitor aktiv
    // (vagy nyitott special) munkateruleten all egy valodi teljes kepernyos
    // ablak, es latszik-e jatekablak. A Hyprland `fullscreen` mezoje:
    // 1 maximalizalt, 2 teljes kepernyo, 3 mindketto.
    function parseVisibility(text) {
        var result = { "fullscreen": [], "game": false }
        var parts = (text || "").split("\n---\n")
        if (parts.length !== 2) return result
        var monitors, clients
        try {
            monitors = JSON.parse(parts[0])
            clients = JSON.parse(parts[1])
        } catch (error) {
            return result
        }
        for (var i = 0; i < monitors.length; i++) {
            var monitor = monitors[i]
            var shown = []
            if (monitor.activeWorkspace) shown.push(monitor.activeWorkspace.id)
            if (monitor.specialWorkspace && monitor.specialWorkspace.id) shown.push(monitor.specialWorkspace.id)
            var covered = false
            for (var j = 0; j < clients.length; j++) {
                var client = clients[j]
                if (!client.workspace || shown.indexOf(client.workspace.id) < 0) continue
                if (client.fullscreen >= 2) covered = true
                if (matchesGameClass(client["class"] || "")) result.game = true
            }
            if (covered) result.fullscreen.push(monitor.name)
        }
        return result
    }

    // Lekerdezes csak akkor kell, ha van mit eldonteni: kulonben egyetlen
    // folyamat sem indul, barmennyit valt az ember ablakot.
    readonly property bool needsQuery: anyFullscreen || anyGameWindow

    function scheduleQuery() {
        if (needsQuery) queryTimer.restart()
    }

    // A minta csak beallitasvaltáskor fordul le ujra, nem minden ablakellenorzesnel.
    readonly property var windowClassRegex: {
        if (windowClassPattern === "") return null
        try {
            return new RegExp(windowClassPattern)
        } catch (error) {
            return null
        }
    }

    function matchesGameClass(appId) {
        if (appId === "" || !windowClassRegex) return false
        return windowClassRegex.test(appId)
    }

    // Takarja-e teljes kepernyos ablak az adott kepernyot (es vele a savot).
    function fullscreenOn(screen) {
        return !!screen && fullscreenMonitors.indexOf(screen.name) >= 0
    }

    function setActive(on) {
        // Ha a kert allapot egyezik az eszlelessel, visszaadjuk a dontest az
        // automatikanak; kulonben a kovetkezo jateknal nem kapcsolna magatol.
        var automatic = autoDetect && detectedSettled
        manualState = on === automatic ? "" : (on ? "on" : "off")
    }

    function toggle() {
        setActive(!active)
    }

    function syncCompositor() {
        if (!backend || !backend.connected) return
        backend.call("hypr", "gameMode", { "enabled": compositorWanted }, null)
    }

    // Egy kikapcsolt jatek utan (vagy a kovetkezo teljes kepernyonel) ujra az
    // automatika dont: a "kikapcsoltam ezt a jatekot" nem tart orokke.
    onDetectedChanged: {
        if (detected) {
            releaseTimer.stop()
            detectedSettled = true
        } else {
            releaseTimer.restart()
        }
    }
    onDetectedSettledChanged: if (manualState === "off" && !detectedSettled) manualState = ""
    onCompositorWantedChanged: syncCompositor()

    Connections {
        target: controller.backend
        ignoreUnknownSignals: true

        // Minden friss kapcsolatnal kimondjuk az allapotot: igy egy jatek kozben
        // osszeomlott shell utan a backend visszaallitja az eredeti ertekeket.
        function onConnectedChanged() {
            if (controller.backend.connected) controller.syncCompositor()
        }
    }

    onNeedsQueryChanged: {
        if (needsQuery) {
            queryTimer.restart()
        } else {
            visibleFullscreenMonitors = []
            visibleGameWindow = false
        }
    }

    Timer {
        id: releaseTimer

        interval: controller.releaseDelay
        onTriggered: controller.detectedSettled = controller.detected
    }

    // Fokuszvaltas (munkaterulet-valtaskor is valtozik) es a teljes kepernyo
    // ki-be kapcsolasa a Wayland oldalrol is megerkezik.
    Connections {
        target: ToplevelManager

        function onActiveToplevelChanged() {
            controller.scheduleQuery()
        }
    }

    // Ami fokuszvaltas nelkul is valtoztathat a lathatosagon.
    Connections {
        target: Hyprland

        function onRawEvent(event) {
            switch (event.name) {
            case "fullscreen":
            case "workspacev2":
            case "focusedmonv2":
            case "activespecialv2":
            case "movewindowv2":
            case "openwindow":
            case "closewindow":
            case "monitorremovedv2":
                controller.scheduleQuery()
                break
            }
        }
    }

    // Egy valtas tobb esemenyt is kivalt: egyetlen lekerdezesbe gyujtjuk.
    Timer {
        id: queryTimer

        interval: 120
        onTriggered: {
            if (fullscreenQuery.running) restart()
            else fullscreenQuery.running = true
        }
    }

    Process {
        id: fullscreenQuery

        command: ["sh", "-c", "hyprctl -j monitors && printf '\\n---\\n' && hyprctl -j clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                var seen = controller.needsQuery ? controller.parseVisibility(this.text) : { "fullscreen": [], "game": false }
                controller.visibleFullscreenMonitors = seen.fullscreen
                controller.visibleGameWindow = seen.game
            }
        }
    }

    Component.onCompleted: syncCompositor()
}
