//@ pragma Env QSG_USE_SIMPLE_ANIMATION_DRIVER=1
//@ pragma Env mesa_glthread=false
//@ pragma Env QML_PIXMAP_CACHE_LIMIT=40960
// Vegyes frissitesu kijelzokon (pl. 60 Hz + 144 Hz) a `threaded` render loop
// mellett ez a driver valos eltelt idovel lepteti az animaciokat, igy a
// gyorsabb monitoron valoban 144 Hz-en futnak (nem 16 ms-os lepesekben).
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import "app" as App
import "core" as Core
import "features/about" as AboutFeature
import "features/ai" as AiFeature
import "features/appearance" as AppearanceFeature
import "features/audio" as AudioFeature
import "features/bar" as BarUi
import "features/clipboard" as ClipboardFeature
import "features/launcher" as LauncherFeature
import "features/livewallpaper" as LiveWallpaperFeature
import "features/lock" as LockFeature
import "features/media" as MediaFeature
import "features/settings" as SettingsFeature
import "features/splash" as SplashFeature
import "features/bluetooth" as BluetoothFeature
import "features/connectivity" as ConnectivityFeature
import "features/notifications" as NotificationFeature
import "features/osd" as OsdFeature
import "features/polkit" as PolkitFeature
import "features/portal" as PortalFeature
import "features/privacy" as PrivacyFeature
import "features/removable" as RemovableFeature
import "features/screensaver" as ScreensaverFeature
import "features/screenshot" as ScreenshotFeature
import "features/tray" as TrayFeature
import "features/welcome" as WelcomeFeature

ShellRoot {
    id: shellRoot

    // Globális beállítások
    property int barHeight: 26
    property alias audioVolumePercent: audioSummaryController.volumePercent
    property alias audioMuted: audioSummaryController.muted
    property alias visibleWorkspaceIds: workspaceController.visibleWorkspaceIds
    property alias occupiedWorkspaceIds: workspaceController.occupiedWorkspaceIds
    property alias vpnActive: vpnController.active
    property alias vpnName: vpnController.name
    property alias networkType: networkStatusController.connectionType
    property alias activePlayer: mprisController.activePlayer
    property var calendarNow: new Date()
    property bool audioOsdReady: false
    readonly property string homeDir: paths.homeDir
    readonly property string shellDir: paths.shellDir
    readonly property var monthNames: localizedMonthNames()
    readonly property var dayNames: localizedDayNames()

    function localizedMonthNames() {
        var names = [];
        for (var month = 0; month < 12; month++)
            names.push(Qt.formatDate(new Date(2024, month, 15), "MMMM"));
        return names;
    }

    function localizedDayNames() {
        var names = [];
        // 2024-01-01 hetfo volt, igy az eredmeny tovabbra is hetfovel kezdodik.
        for (var day = 1; day <= 7; day++)
            names.push(Qt.formatDate(new Date(2024, 0, day), "ddd"));
        return names;
    }

    Core.Paths {
        id: paths
        homeDir: Quickshell.env("HOME")
        configHomeOverride: Quickshell.env("XDG_CONFIG_HOME")
        stateHomeOverride: Quickshell.env("XDG_STATE_HOME")
        cacheHomeOverride: Quickshell.env("XDG_CACHE_HOME")
        shellDirOverride: Quickshell.env("VELLUM_SHELL_DIR")
    }

    // A Rust backend kliense. Legelol jon letre, hogy a tobbi controller mar
    // atvehesse. Ha a daemon nem fut, a shell degradaltan, de mukodik.
    Core.Backend {
        id: backend

        // Az offline parancsokat szandekosan nem jatszuk vissza. A prepare
        // idempotens startup-muvelet, ezert minden friss kapcsolatnal explicit
        // ujra kiadjuk.
        onConnectedChanged: {
            if (connected) backend.call("hypr", "prepare", {}, null)
        }
    }
    readonly property var shellBackend: backend

    Core.ThemeStore {
        id: theme
        backend: shellRoot.shellBackend
        shellDir: shellRoot.shellDir
    }
    readonly property var shellTheme: theme

    // A felhasznaloi beallitasok kozos `settings.json`-ja. Egyetlen peldany ir,
    // a tobbiek ezt kapjak meg.
    Core.SettingsStore {
        id: settingsStore

        shellDir: shellRoot.shellDir
        migrateLegacy: true
    }
    readonly property var shellSettings: settingsStore

    // Pluginok: `plugins/<id>/plugin.json` + QML belepesi pontok. A
    // bekapcsolt allapot a settings.json `plugins` szekcioja; egy hibas
    // plugin csak magat tiltja le, a shell tovabb fut.
    Core.PluginRegistry {
        id: pluginRegistry

        shellDir: shellRoot.shellDir
        settings: shellRoot.shellSettings
        theme: shellRoot.shellTheme
        backend: shellRoot.shellBackend
        barHeight: shellRoot.barHeight
        gameMode: shellRoot.gameModeState
        focusedScreenProvider: function() { return shellRoot.focusedScreen() }
        openSettingsProvider: function(pluginId) {
            settingsApp.pluginFocus = pluginId
            popupCoordinator.openSettingsPage("plugins")
        }
    }
    readonly property var shellPlugins: pluginRegistry

    Core.BarLayoutController {
        id: barLayoutController

        settings: shellRoot.shellSettings
        extraModules: pluginRegistry.barModules
    }
    readonly property var barLayoutState: barLayoutController

    Core.WallpaperController {
        id: wallpaperStore
        backend: shellRoot.shellBackend
        shellDir: shellRoot.shellDir
        settings: shellRoot.shellSettings
        screens: shellRoot.uniqueScreens
        onDoubleClicked: (targetScreen) => popupCoordinator.setThemeSwitcherOpen(true, "wallpaper", targetScreen)
        liveScenes: liveScenes.scenes
        // Kivalasztott kep nelkul a beepitett selyem hatter latszik.
        fallbackScene: "silk"
        // A hatterkep-ablakok es a valaszto kartyai is ebbol epitik a jelenetet.
        liveComponent: Component {
            LiveWallpaperFeature.LiveWallpaper {
                audio: liveAudio
                theme: shellRoot.shellTheme
            }
        }
    }

    // Elo hatterek (kiserleti): a hatterkep helyett a shell rajzolja, es a
    // zenere reagal. A hang-elemzes kozos, csak akkor fut, ha egy latszik.
    LiveWallpaperFeature.LiveScenes {
        id: liveScenes
    }

    LiveWallpaperFeature.LiveAudio {
        id: liveAudio
        spectrum: running ? cavaController.spectrum : []
        // Jatek kozben a hatter ugyis takarasban van: a kepkockankenti
        // elemzes all, a jelenet a nyugalmi helyzeteben marad. A temavalaszto
        // csak hatterkep-modban mutat elo hatteret.
        running: (liveScenes.reactsToMusic(wallpaperStore.shownScene) && !gameMode.active)
            || (themeSwitcher.opened && themeSwitcher.mode === "wallpaper")
    }

    // A munkamenet eleji inditokepernyot (SplashShell.qml) az elso kesz
    // hatterkep zarja le.
    SplashFeature.SplashHandoff {
        shellDir: shellRoot.shellDir
        desktopReady: wallpaperStore.settled
    }

    Core.WorkspaceController {
        id: workspaceController
    }

    // Jatek mod: teljes kepernyos jatek (vagy film) alatt a shell es a
    // kompozitor visszaveszi a sajat munkajat. Lent tobb controller koti magat
    // az `active`-hoz; a Hyprland-reszt a backend allitja es allitja vissza.
    Core.GameModeController {
        id: gameMode
        settings: shellRoot.shellSettings
        backend: shellRoot.shellBackend
    }
    readonly property var gameModeState: gameMode

    // A Settings > Default apps-ban valasztott terminal; a launcher ezzel nyitja
    // a terminalt es a Terminal=true alkalmazasokat.
    Core.TerminalController {
        id: terminalController
        configHome: paths.configHome
    }

    Core.BrightnessController {
        id: brightnessController
        backend: shellRoot.shellBackend
        onPercentChanged: shellRoot.showBrightnessOsd()
    }

    Core.AudioSummaryController {
        id: audioSummaryController
        onSinkChanged: audioSinkRefreshTimer.restart()
    }

    Core.VpnController {
        id: vpnController
        backend: shellRoot.shellBackend
    }

    Core.NetworkStatusController {
        id: networkStatusController
        backend: shellRoot.shellBackend
    }

    Core.BluetoothStatusController {
        id: bluetoothStatusController
    }

    Core.BatteryStatusController {
        id: batteryStatusController
    }

    Core.PrivacyController {
        id: privacyController
        backend: shellRoot.shellBackend
    }

    Core.RemovableDeviceController {
        id: removableDeviceController
        backend: shellRoot.shellBackend
        onDeviceAdded: popupCoordinator.setRemovableOpen(true, shellRoot.focusedScreen())
    }

    Core.MprisController {
        id: mprisController
        settings: shellRoot.shellSettings
    }

    // Mindig fut (masodpercenkent egy /proc-olvasas a backendben), hogy a
    // dashboard CPU-grafikonja megnyitaskor mar teljes legyen. Jatek modban
    // csak a nyitott dashboardnak.
    MediaFeature.SystemStatsController {
        id: systemStats
        backend: shellRoot.shellBackend
        active: !gameMode.active || mediaPopup.opened
    }

    Core.CavaController {
        id: cavaController
        // A hangpanel fo csuszkaja is a spektrumot mutatja: amig nyitva van,
        // akkor is fut, ha nem az aktiv MPRIS-lejatszo szol (pl. egy bongeszo).
        // A dashboard viszont csak tenyleges lejatszas kozben rajzol spektrumot:
        // csendben ne inditson 30 fps-es cava folyamatot megnyitaskor.
        readonly property bool playerPlaying: !!(shellRoot.activePlayer
            && shellRoot.activePlayer.playbackState === MprisPlaybackState.Playing)
        active: (playerPlaying && !gameMode.active)
            || audioPopup.opened
            || (mediaPopup.opened && playerPlaying)
            || liveAudio.running
    }

    Component.onCompleted: {
        audioOsdReadyTimer.start()
    }

    onAudioVolumePercentChanged: showVolumeOsd()
    onAudioMutedChanged: showVolumeOsd()

    // Az elso ertek (inditas, daemon-ujracsatlakozas) nem allitas: csak a
    // mar ismert ertekhez kepesti valtozasra mutatjuk.
    property int lastBrightness: -1

    function showBrightnessOsd() {
        var percent = brightnessController.percent
        var previous = lastBrightness
        lastBrightness = percent
        if (!audioOsdReady || percent < 0 || previous < 0 || percent === previous) return
        volumeOsd.showBrightness(percent, focusedScreen())
    }

    function showVolumeOsd() {
        if (!audioOsdReady) return
        volumeOsd.showVolume(audioVolumePercent, audioMuted, focusedScreen(), audioSummaryController.deviceName)
    }

    // A zene sajat (MPRIS) hangereje kulon OSD-valtozatot kap, barhonnan
    // allitjak (lejatszo, dashboard, Ctrl + hangerogomb). A billentyus lepes
    // azonnal, a kert ertekkel jelez; a kivulrol jovo valtozast a jelentett
    // ertekbol vesszuk. Lejatszovaltas utan egy masodpercig csak megjegyezzuk
    // az erteket: ekkor toltodnek be a lejatszo tulajdonsagai, az nem allitas.
    property real lastPlayerVolume: -1

    onActivePlayerChanged: {
        lastPlayerVolume = activePlayer && activePlayer.volumeSupported ? activePlayer.volume : -1
        playerVolumeSettleTimer.restart()
    }

    Timer {
        id: playerVolumeSettleTimer
        interval: 1000
    }

    Connections {
        target: mprisController

        function onVolumeStepped(player, volume) {
            shellRoot.lastPlayerVolume = volume
            shellRoot.showPlayerVolumeOsd(player, volume)
        }
    }

    Connections {
        target: shellRoot.activePlayer

        function onVolumeChanged() {
            shellRoot.playerVolumeChanged()
        }
    }

    function playerVolumeChanged() {
        var player = activePlayer
        if (!player || !player.volumeSupported) return
        var volume = player.volume
        // Nehany lejatszo valtozatlan hangerot is jelent; a sajat lepesunk
        // visszaigazolasa is ide fut be.
        if (lastPlayerVolume >= 0 && Math.abs(volume - lastPlayerVolume) < 0.005) return
        lastPlayerVolume = volume
        if (playerVolumeSettleTimer.running) return
        showPlayerVolumeOsd(player, volume)
    }

    function showPlayerVolumeOsd(player, volume) {
        if (!audioOsdReady) return
        volumeOsd.showPlayerVolume(Math.round(Math.max(0, Math.min(1, volume)) * 100), player, focusedScreen())
    }

    Timer {
        id: audioOsdReadyTimer
        interval: 500
        onTriggered: shellRoot.audioOsdReady = true
    }

    Timer {
        id: audioSinkRefreshTimer
        interval: 200
        onTriggered: shellRoot.showVolumeOsd()
    }

    // Levalasztva indul: egy kozos Process-szel a gyors masodik kattintas
    // elveszett volna, mert a futo peldanyt nem lehet ujrainditani.
    function launchBarCommand(command) {
        Quickshell.execDetached(command)
    }

    function focusedScreen() {
        var monitor = Hyprland.focusedMonitor
        if (monitor && monitor.name) {
            for (var i = 0; i < uniqueScreens.length; i++) {
                if (uniqueScreens[i] && uniqueScreens[i].name === monitor.name) return uniqueScreens[i]
            }
        }
        return uniqueScreens.length > 0 ? uniqueScreens[0] : null
    }

    // Az xdg-toplevel ablakot Hyprland alapbol csempezne. A backend egy pontos
    // class/title szabalyt regisztral meg az elso megnyitas elott; regi vagy
    // hianyzo daemon eseten ez szandekosan hangtalanul degradalodik.

    // A settings app igazi ablak, nem layer-shell overlay, ezert nem az
    // App.LazyPopup kezeli. A Loader viszont ugyanugy csak akkor epiti fel az
    // objektumfat, amikor tenyleg kell.
    Item {
        id: settingsApp

        property bool opened: false
        // A kovetkezo nyitaskor (vagy azonnal, ha mar nyitva van) ez az oldal
        // latszik; ures = ahol a felhasznalo legutobb hagyta.
        property string requestedPage: ""
        // A Network oldalon rogton megnyitando 802.1X bejelentkezes halozata.
        property string networkFocus: ""
        // A Plugins oldalon lenyitando plugin (egy plugin `api.openSettings()`-e).
        property string pluginFocus: ""

        function showPage(page) {
            requestedPage = page
            if (settingsLoader.item) settingsLoader.item.activePage = page
        }

        width: 0
        height: 0
        visible: false

        Loader {
            id: settingsLoader
            asynchronous: true
            active: settingsApp.opened
            sourceComponent: Component {
                SettingsFeature.SettingsWindow {
                    backend: shellRoot.shellBackend
                    mpris: mprisController
                    barLayout: shellRoot.barLayoutState
                    settings: shellRoot.shellSettings
                    theme: shellRoot.shellTheme
                    terminal: terminalController
                    networkStatus: networkStatusController
                    bluetoothStatus: bluetoothStatusController
                    networkFocus: settingsApp.networkFocus
                    onNetworkFocusConsumed: settingsApp.networkFocus = ""
                    plugins: shellRoot.shellPlugins
                    pluginFocus: settingsApp.pluginFocus
                    onPluginFocusConsumed: settingsApp.pluginFocus = ""
                    shellDir: shellRoot.shellDir
                    visible: settingsApp.opened
                    Component.onCompleted: if (settingsApp.requestedPage !== "") activePage = settingsApp.requestedPage
                    onClosed: settingsApp.opened = false
                    onCloseRequested: settingsApp.opened = false
                }
            }
        }
    }

    // A Welcome ablak: elso indulaskor bemutatkozik, kesobb akkor nyilik meg
    // magatol, ha egy kotelezo elem hianyzik (scripts/doctor). Ugyanugy igazi
    // ablak, mint a settings app, ezert sajat Loadert kap.
    WelcomeFeature.WelcomeController {
        id: welcomeState

        shellDir: shellRoot.shellDir
        settings: shellRoot.shellSettings
        terminal: terminalController
        onOpenRequested: popupCoordinator.setWelcomeOpen(true)
        onWindowRuleReady: welcomeApp.finishOpening()
    }

    // Egyszer, amikor az asztal mar kesz (az inditokepernyo lezarult) es a
    // beallitasok is betoltodtek: igy az ablak nem a splash ala nyilik. Kep
    // nelkul a hatterkep sosem all be -- ilyenkor ugyanaz a 6 mp-es tartalek
    // dont, mint a SplashHandoff-ban, kulonben egy friss gepen sose nyilna meg.
    Timer {
        id: welcomeFallback

        property bool elapsed: false

        running: true
        interval: 6000
        onTriggered: elapsed = true
    }

    Timer {
        id: welcomeStartupDelay

        property bool done: false
        readonly property bool ready: (wallpaperStore.settled || welcomeFallback.elapsed) && settingsStore.loaded

        interval: 1200
        onReadyChanged: if (ready && !done) restart()
        Component.onCompleted: if (ready && !done) restart()
        onTriggered: {
            done = true
            welcomeState.checkAtStartup()
        }
    }

    Item {
        id: welcomeApp

        property bool opened: false
        // A lebegtetes Hyprland-szabalyara var (WelcomeController.prepareWindow).
        property bool opening: false

        // Nyitaskor frissen merunk, kiveve ha epp most futott (indulaskor).
        function open() {
            if (opened || opening) return
            if (!welcomeState.loading && !welcomeState.startupPending)
                welcomeState.refresh()
            opening = true
            welcomeState.prepareWindow()
        }

        function finishOpening() {
            if (!opening) return
            opening = false
            opened = true
        }

        function close() {
            if (opened) welcomeState.markSeen()
            opening = false
            opened = false
        }

        function recheck() {
            welcomeState.refresh()
        }

        function runAction(action) {
            switch (action) {
            case "wallpaper":
                popupCoordinator.setThemeSwitcherOpen(true, "wallpaper", shellRoot.focusedScreen())
                break
            case "theme":
                popupCoordinator.setThemeSwitcherOpen(true, "theme", shellRoot.focusedScreen())
                break
            case "keybindings":
                popupCoordinator.openSettingsPage("keybindings")
                break
            case "settings":
                popupCoordinator.setSettingsOpen(true)
                break
            }
        }

        width: 0
        height: 0
        visible: false

        Loader {
            asynchronous: true
            active: welcomeApp.opened
            sourceComponent: Component {
                WelcomeFeature.WelcomeWindow {
                    controller: welcomeState
                    theme: shellRoot.shellTheme
                    visible: welcomeApp.opened
                    onClosed: welcomeApp.close()
                    onCloseRequested: welcomeApp.close()
                    onActionRequested: (action) => welcomeApp.runAction(action)
                }
            }
        }
    }

    // Popup shells stay lightweight while their full object trees are unloaded.
    // A launcher szinkronban toltodik (azonnali nyitas), 15 mp tetlenseg utan
    // viszont elengedi a teljes kepernyos Wayland-feluletet es az EmojiData-t;
    // az ikonindex es a frecency kozos JS cache-ben marad.
    App.LazyPopup {
        id: appLauncher
        loaded: false
        unloadOnClose: true
        unloadDelay: 15000
        asynchronous: false
        popupComponent: Component {
            LauncherFeature.LauncherPopup {
                theme: shellRoot.shellTheme
                barHeight: shellRoot.barHeight
                screen: appLauncher.screen
                barHidden: shellRoot.gameModeState.fullscreenOn(appLauncher.screen)
                homeDir: shellRoot.homeDir
                shellDir: shellRoot.shellDir
                terminal: terminalController
            }
        }
    }

    ClipboardFeature.ClipboardController {
        id: clipboardStore
        backend: shellRoot.shellBackend
        active: clipboardHistory.opened
    }

    App.LazyPopup {
        id: clipboardHistory
        popupComponent: Component {
            ClipboardFeature.ClipboardPopup {
                theme: shellRoot.shellTheme
                barHeight: shellRoot.barHeight
                clipboardController: clipboardStore
                screen: clipboardHistory.screen
                barHidden: shellRoot.gameModeState.fullscreenOn(clipboardHistory.screen)
            }
        }
    }

    App.LazyPopup {
        id: themeSwitcher
        popupComponent: Component {
            AppearanceFeature.AppearanceStudio {
                backend: shellRoot.shellBackend
                theme: shellRoot.shellTheme
                wallpaperController: wallpaperStore
                barHeight: shellRoot.barHeight
                mode: themeSwitcher.mode
                screen: themeSwitcher.screen
                onModeRequested: (nextMode) => themeSwitcher.mode = nextMode
            }
        }
    }

    App.LazyPopup {
        id: audioPopup
        unloadDelay: 2000
        popupComponent: Component {
            AudioFeature.AudioPopup {
                theme: shellRoot.shellTheme
                barHeight: shellRoot.barHeight
                cavaSpectrum: visible ? cavaController.spectrum : []
                screen: audioPopup.screen
                onAdvancedRequested: popupCoordinator.openSettingsPage("sound")
            }
        }
    }

    App.LazyPopup {
        id: connectivityPopup
        mode: "network"
        popupComponent: Component {
            ConnectivityFeature.ConnectivityPopup {
                theme: shellRoot.shellTheme
                barHeight: shellRoot.barHeight
                backend: shellRoot.shellBackend
                statusController: networkStatusController
                vpnCli: vpnController
                screen: connectivityPopup.screen
                currentTab: connectivityPopup.mode === "vpn" ? 1 : 0
                onCurrentTabChanged: connectivityPopup.mode = currentTab === 1 ? "vpn" : "network"
                onAdvancedRequested: (ssid) => {
                    settingsApp.networkFocus = ssid
                    popupCoordinator.openSettingsPage("network")
                }
            }
        }
    }

    App.LazyPopup {
        id: privacyPopup
        popupComponent: Component {
            PrivacyFeature.PrivacyPopup {
                theme: shellRoot.shellTheme
                barHeight: shellRoot.barHeight
                statusController: privacyController
                screen: privacyPopup.screen
            }
        }
    }

    App.LazyPopup {
        id: bluetoothPopup
        popupComponent: Component {
            BluetoothFeature.BluetoothPopup {
                theme: shellRoot.shellTheme
                barHeight: shellRoot.barHeight
                statusController: bluetoothStatusController
                screen: bluetoothPopup.screen
                onAdvancedRequested: popupCoordinator.openSettingsPage("bluetooth")
            }
        }
    }

    App.LazyPopup {
        id: removablePopup
        popupComponent: Component {
            RemovableFeature.RemovableDevicePopup {
                theme: shellRoot.shellTheme
                barHeight: shellRoot.barHeight
                deviceController: removableDeviceController
                screen: removablePopup.screen
            }
        }
    }

    // Az about nem popup: egy lebego kitty ablak, amiben a fastfetch fut.
    AboutFeature.FastfetchTerminal {
        id: aboutTerminal
        shellDir: shellRoot.shellDir
    }

    App.LazyPopup {
        id: aiPopup
        popupComponent: Component {
            AiFeature.AiUsagePopup {
                theme: shellRoot.shellTheme
                backend: shellRoot.shellBackend
                barHeight: shellRoot.barHeight
                screen: aiPopup.screen
                onSettingsRequested: popupCoordinator.openSettingsPage("ai")
            }
        }
    }

    ScreenshotFeature.ScreenshotController {
        id: screenshotController
        shellDir: shellRoot.shellDir
    }

    LockFeature.LockRoot {
        id: lockRoot
        backend: shellRoot.shellBackend
        shellSettings: shellRoot.shellSettings
        idleInhibited: portal.idleInhibited
    }

    ScreensaverFeature.ScreensaverController {
        id: screensaver
        shellDir: shellRoot.shellDir
        settings: shellRoot.shellSettings
        theme: shellRoot.shellTheme
        screens: shellRoot.uniqueScreens
        focusedScreenProvider: function() { return shellRoot.focusedScreen() }
        // Kontrollerrel jatszva nincs billentyu- vagy egerbemenet.
        blocked: lockRoot.sessionActive || gameMode.active
        idleInhibited: portal.idleInhibited
    }

    NotificationFeature.NotificationsHost {
        id: notifications
        theme: theme
        barHeight: shellRoot.barHeight
        // A kritikus ertesites jatek kozben is megjelenik; a tobbi csendben a
        // kozpontba kerul.
        quiet: gameMode.active && gameMode.silenceNotifications
    }

    OsdFeature.VolumeOsd {
        id: volumeOsd
        theme: theme
    }

    // A NetworkManager jelszokerese. Az ablak csak egy fuggo kerdes idejere
    // epul fel; az agent a backend topicra iratkozik, es csak addig el.
    ConnectivityFeature.NetworkSecretAgent {
        id: networkSecretAgent
        backend: shellRoot.shellBackend
    }

    Item {
        width: 0
        height: 0
        visible: false

        Loader {
            active: networkSecretAgent.request !== null
            sourceComponent: Component {
                ConnectivityFeature.NetworkSecretDialog {
                    agent: networkSecretAgent
                    theme: shellRoot.shellTheme
                    screenProvider: function() { return shellRoot.focusedScreen() }
                }
            }
        }
    }

    // Az xdg-desktop-portal kerdesei (fajl, alkalmazas, engedely, fiok,
    // indito, hatterkep). A backend csak addig kuldi ide a kerdest, amig a
    // controller feliratkozik; kulonben a GTK ablakai nyilnak meg.
    PortalFeature.PortalController {
        id: portal
        backend: shellRoot.shellBackend
    }

    Item {
        width: 0
        height: 0
        visible: false

        Loader {
            active: portal.dialog === "file"
            sourceComponent: Component {
                PortalFeature.FileChooserDialog {
                    agent: portal
                    theme: shellRoot.shellTheme
                    screenProvider: function() { return shellRoot.focusedScreen() }
                }
            }
        }

        Loader {
            active: portal.dialog === "appChooser"
            sourceComponent: Component {
                PortalFeature.AppChooserDialog {
                    agent: portal
                    theme: shellRoot.shellTheme
                    screenProvider: function() { return shellRoot.focusedScreen() }
                }
            }
        }

        Loader {
            active: ["access", "account", "launcher", "wallpaper"].indexOf(portal.dialog) >= 0
            sourceComponent: Component {
                PortalFeature.PortalPromptDialog {
                    agent: portal
                    theme: shellRoot.shellTheme
                    screenProvider: function() { return shellRoot.focusedScreen() }
                }
            }
        }
    }

    PolkitFeature.PolkitDialog {
        theme: shellRoot.shellTheme
        screenProvider: function() { return shellRoot.focusedScreen() }
    }

    App.PopupCoordinator {
        id: popupCoordinator
        settings: settingsApp
        welcome: welcomeApp
        launcher: appLauncher
        clipboard: clipboardHistory
        themeSwitcher: themeSwitcher
        mediaPopup: mediaPopup
        audioPopup: audioPopup
        connectivityPopup: connectivityPopup
        bluetoothPopup: bluetoothPopup
        removablePopup: removablePopup
        privacyPopup: privacyPopup
        aiPopup: aiPopup
        vpnCli: vpnController
        aboutTerminal: aboutTerminal
        notifications: notifications
        trayMenu: trayMenu
        onCalendarRefreshRequested: shellRoot.calendarNow = new Date()
    }

    App.ShellIpc {
        coordinator: popupCoordinator
        lockProvider: lockRoot
        focusedScreenProvider: function() { return shellRoot.focusedScreen() }
        screenshotCaptureProvider: function(mode) { screenshotController.capture(mode) }
        screensaverProvider: screensaver
        activePlayer: shellRoot.activePlayer
        mediaController: mprisController
        audioController: audioSummaryController
        brightnessController: brightnessController
        gameMode: gameMode
        plugins: shellRoot.shellPlugins
    }

    // AGRESSZÍV MONITOR SZŰRÉS (Csak egyedi nevű monitorok)
    readonly property var uniqueScreens: {
        var screens = Quickshell.screens
        var seenNames = {}
        var result = []
        for (var i = 0; i < screens.length; i++) {
            var s = screens[i]
            if (s && s.name && !seenNames[s.name]) {
                seenNames[s.name] = true
                result.push(s)
            }
        }
        return result
    }

    // TOPBAR LÉTREHOZÁSA (DMS stílusú Instantiatorral)
    Instantiator {
        model: shellRoot.uniqueScreens
        delegate: BarUi.BarWindow {
            required property var modelData

            targetScreen: modelData
            theme: shellRoot.shellTheme
            barHeight: shellRoot.barHeight
            shellDir: shellRoot.shellDir
            visibleWorkspaceIds: shellRoot.visibleWorkspaceIds
            occupiedWorkspaceIds: shellRoot.occupiedWorkspaceIds
            layoutController: shellRoot.barLayoutState
            pluginRegistry: shellRoot.shellPlugins
            activePlayer: shellRoot.activePlayer
            hasMediaSource: mprisController.players.length > 0
            cavaValues: (shellRoot.activePlayer
                && shellRoot.activePlayer.playbackState === MprisPlaybackState.Playing
                && !gameMode.active)
                ? cavaController.values
                : []
            settingsOpen: settingsApp.opened
            centerPopupOpen: mediaPopup.opened && mediaPopup.screen === targetScreen
            audioPopupOpen: audioPopup.opened && audioPopup.screen === targetScreen
            audioVolumePercent: shellRoot.audioVolumePercent
            vpnActive: shellRoot.vpnActive
            vpnName: shellRoot.vpnName
            networkType: shellRoot.networkType
            connectivityPopupOpen: connectivityPopup.opened && connectivityPopup.screen === targetScreen
            bluetoothAvailable: bluetoothStatusController.available
            bluetoothEnabled: bluetoothStatusController.adapterEnabled
            bluetoothConnected: bluetoothStatusController.connected
            bluetoothPopupOpen: bluetoothPopup.opened && bluetoothPopup.screen === targetScreen
            removableDeviceCount: removableDeviceController.deviceCount
            mountedRemovableCount: removableDeviceController.mountedCount
            removablePopupOpen: removablePopup.opened && removablePopup.screen === targetScreen
            batteryAvailable: batteryStatusController.available
            batteryPercentage: batteryStatusController.percentage
            batteryCharging: batteryStatusController.charging
            notificationsDnd: notifications.dnd
            notificationsQuiet: notifications.quiet
            notificationsHasToast: notifications.hasToast
            notificationsUnreadCount: notifications.unreadCount
            notificationsMenuOpened: notifications.menuOpened
            aiPopupOpen: aiPopup.opened && aiPopup.screen === targetScreen
            trayMenuOpen: trayMenu.visible && trayMenu.screen === targetScreen
            micActive: privacyController.micActive
            cameraActive: privacyController.cameraActive
            privacyPopupOpen: privacyPopup.opened && privacyPopup.screen === targetScreen

            onSettingsToggleRequested: popupCoordinator.toggleSettings()
            onCenterToggleRequested: popupCoordinator.toggleCenterPopup(targetScreen)
            onAudioToggleRequested: popupCoordinator.toggleAudio(targetScreen)
            onPrivacyToggleRequested: popupCoordinator.togglePrivacy(targetScreen)
            onConnectivityToggleRequested: popupCoordinator.toggleConnectivity(connectivityPopup.mode, targetScreen)
            onConnectivityVpnRequested: popupCoordinator.toggleConnectivity("vpn", targetScreen)
            onBluetoothToggleRequested: popupCoordinator.toggleBluetooth(targetScreen)
            onRemovableToggleRequested: popupCoordinator.toggleRemovable(targetScreen)
            onNotificationsToggleRequested: popupCoordinator.toggleNotifications(targetScreen)
            onAiToggleRequested: popupCoordinator.toggleAi(targetScreen)
            onLaunchCommand: command => launchBarCommand(command)
            onAudioVolumeStepRequested: increase => audioSummaryController.stepVolume(increase)
            onTrayMenuRequested: (model, globalX) => popupCoordinator.openTrayMenu(targetScreen, model, globalX)
        }
    }

    App.LazyPopup {
        id: mediaPopup
        // A valasztott lejatszo a kozos MprisControllerben el: a sav jelzoje is
        // ugyanazt mutatja, es a popup lebontasa utan is megmarad.
        property alias selectedPlayerDbusName: mprisController.pinnedDbusName
        // Az IPC kerhet kinagyitott kartyat ("calendar" / "weather"); csak az
        // adott megnyitasra szol, zaraskor torlodik.
        property string initialCard: ""
        onOpenedChanged: if (!opened) initialCard = ""
        popupComponent: Component {
            MediaFeature.MediaPopup {
                stats: systemStats
                players: mprisController.players
                initialCard: mediaPopup.initialCard
                backend: shellRoot.shellBackend
                theme: shellRoot.shellTheme
                screen: mediaPopup.screen
                selectedPlayerDbusName: mediaPopup.selectedPlayerDbusName
                barHeight: shellRoot.barHeight
                activePlayer: shellRoot.activePlayer
                cavaValues: visible ? cavaController.spectrum : []
                calendarNow: shellRoot.calendarNow
                monthNames: shellRoot.monthNames
                dayNames: shellRoot.dayNames
                onSelectedPlayerDbusNameChanged: mediaPopup.selectedPlayerDbusName = selectedPlayerDbusName
            }
        }
    }

    TrayFeature.TrayMenu {
        id: trayMenu
        theme: theme
        barHeight: shellRoot.barHeight
    }
}
