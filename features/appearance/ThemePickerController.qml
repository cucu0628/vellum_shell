import QtQuick

// A temavalaszto allapota.
//
// Bongeszes kozben semmi nem kerul lemezre: a ThemeStore ratolja a jelolt
// szineket az elo palettara, igy a bar es maga a valaszto mar az uj temaban
// latszik. A `theme apply` (generatorok, portal ujrainditas) csak Enterre fut;
// barmilyen mas kilepes visszaallitja az eredeti szineket.
Item {
    id: controller

    required property var backend
    property var theme: null
    property var wallpaperController: null
    property bool active: false

    property var items: []
    property int currentIndex: 0
    property int confirmingIndex: -1
    property bool applying: false
    // Enter utan a bezaras mar nem allithatja vissza az elonezetet.
    property bool committed: false
    property bool loaded: false
    property string originalSlug: ""
    property int loadGeneration: 0

    // A dinamikus tema `theme.conf`-ja a legutobb ALKALMAZOTT palettat orzi,
    // ami egy azota lecserelt hatterkepbol szarmazhat. A kartya es az elonezet
    // ezert a jelenlegi kepbol frissen szamolt palettat hasznalja (`theme/preview`).
    property var dynamicColors: null
    property string dynamicWallpaper: ""
    // Melyik kepre fut eppen szamolas: ugyanarra nem inditunk masodikat.
    property string dynamicPending: ""
    property int dynamicGeneration: 0
    // A hatterkep-nezetben kijelolt, de meg nem alkalmazott kep (vagy elo
    // jelenet). Enterre a temaval egyutt all be; a dinamikus tema elonezete
    // mar ebbol szamol.
    property var pendingWallpaper: null
    // A kijelzo, amelyen a studio maga jatssza le a valtast: ott a hatterkep
    // atmenet nelkul cserel. Null, ha a studio nem animal (nincs shader).
    property var instantScreen: null
    // A megerosites es a bezaras kozti ido; a studio a sajat animaciojahoz igazitja.
    property int confirmDelay: 320
    readonly property string pendingImage: pendingWallpaper && pendingWallpaper.kind !== "live"
        ? pendingWallpaper.path : ""
    // Amibol a dinamikus paletta szamol: a fuggo kep, kulonben az aktualis.
    readonly property string currentWallpaper: pendingImage !== ""
        ? pendingImage
        : (wallpaperController ? wallpaperController.currentWallpaper : "")
    readonly property bool dynamicFresh: !!dynamicColors && dynamicWallpaper === currentWallpaper
    // A dinamikus bejegyzes a friss szinekkel, a lista bejegyzeseivel azonos alakban.
    readonly property var dynamicSummary: dynamicFresh ? summaryFromColors(dynamicColors) : null

    readonly property var visibleItems: items
    readonly property var currentEntry: items.length > 0
        ? items[Math.max(0, Math.min(currentIndex, items.length - 1))]
        : null

    signal closeRequested

    width: 0
    height: 0
    visible: false

    onActiveChanged: {
        if (active) begin()
        else if (!committed) restoreOriginal()
    }

    onCurrentEntryChanged: if (active && !committed) previewNow()
    onCurrentWallpaperChanged: if (active) refreshDynamic()

    function begin() {
        committed = false
        confirmingIndex = -1
        originalSlug = theme && theme.slug ? theme.slug : ""
        load()
        refreshDynamic()
    }

    function load() {
        loadGeneration++
        var generation = loadGeneration
        backend.call("theme", "list", {}, (result, error) => {
            if (generation !== controller.loadGeneration) return
            controller.loaded = true
            if (error) {
                console.warn("Appearance: a temak nem olvashatoak:", error.message)
                controller.items = []
                return
            }
            controller.applyItems(result || [])
        })
    }

    function release() {
        loadGeneration++
        dynamicGeneration++
        items = []
        loaded = false
        dynamicColors = null
        dynamicWallpaper = ""
        dynamicPending = ""
    }

    function refreshDynamic() {
        var wallpaper = currentWallpaper
        if (wallpaper === "" || dynamicFresh || dynamicPending === wallpaper) return

        dynamicGeneration++
        dynamicPending = wallpaper
        var generation = dynamicGeneration
        backend.call("theme", "preview", { wallpaper: wallpaper }, (result, error) => {
            if (generation !== controller.dynamicGeneration) return
            controller.dynamicPending = ""
            if (error || !result || !result.colors) {
                // Marad a lista (esetleg elavult) dinamikus palettaja.
                if (error) console.warn("Appearance: a dinamikus paletta nem szamolhato:", error.message)
                return
            }
            controller.dynamicColors = result.colors
            controller.dynamicWallpaper = wallpaper
            if (controller.active && !controller.committed && controller.currentEntry
                    && controller.currentEntry.kind === "dynamic")
                controller.previewNow()
        })
    }

    function summaryFromColors(colors) {
        return {
            kind: "dynamic",
            background: colors.BACKGROUND,
            foreground: colors.FOREGROUND,
            accent: colors.ACCENT,
            surface: colors.SURFACE,
            muted: colors.LIGHT_FOREGROUND || colors.MUTED,
            terminal: {
                red: colors.RED,
                yellow: colors.YELLOW,
                green: colors.GREEN,
                cyan: colors.CYAN,
                blue: colors.BLUE,
                magenta: colors.MAGENTA
            }
        }
    }

    // Amit a felulet egy bejegyzeshez mutat: a dinamikusnal a friss szinek.
    function displayEntry(entry) {
        if (entry && entry.kind === "dynamic" && dynamicSummary) return dynamicSummary
        return entry
    }

    function applyItems(list) {
        var index = 0
        for (var i = 0; i < list.length; i++) {
            if (list[i].slug === originalSlug || (originalSlug === "" && list[i].current)) index = i
        }
        if (originalSlug === "" && list.length > 0) originalSlug = list[index].slug
        items = list
        currentIndex = index
    }

    function select(index) {
        if (items.length === 0 || confirmingIndex >= 0) return
        currentIndex = Math.max(0, Math.min(index, items.length - 1))
    }

    function step(delta) {
        var count = items.length
        if (count === 0 || confirmingIndex >= 0) return
        currentIndex = ((currentIndex + delta) % count + count) % count
    }

    function isCurrent(entry) {
        return !!entry && entry.slug === originalSlug
    }

    // A jelolt tema latvanya: csak a shell sajat szinei. Semmi lemez, semmi
    // kulso alkalmazas.
    function previewNow() {
        var entry = currentEntry
        if (!theme || !entry) return

        if (entry.kind === "dynamic") {
            // A dinamikus paletta a kepbol szuletik: a backend szamolja ki,
            // iras nelkul. Ha mar megvan erre a kepre, nem kerjuk ujra. Kep
            // nelkul nincs mibol, olyankor marad az elozo.
            if (dynamicFresh) theme.setPreview(dynamicColors)
            else refreshDynamic()
            return
        }

        theme.setPreview({
            BACKGROUND: entry.background,
            FOREGROUND: entry.foreground,
            ACCENT: entry.accent,
            SURFACE: entry.surface,
            LIGHT_FOREGROUND: entry.muted
        })
    }

    function restoreOriginal() {
        if (theme) theme.setPreview({})
    }

    // A tema rakerul mindenre (GTK, kitty, btop, ikonok, Zen, greeter...). Az
    // elonezet a helyen marad, amig a backend ki nem tolja az igazi palettat,
    // igy a shell nem villan. Ha a hatterkep-nezetbol fuggo kep jott at, az
    // ugyanabban a hivasban all be (`theme apply` + `wallpaper`).
    function pick() {
        var entry = currentEntry
        if (!entry || confirmingIndex >= 0) return
        var pending = pendingWallpaper
        var image = pendingImage
        var themeChanges = !isCurrent(entry)
        if (!themeChanges && !pending) {
            closeRequested()
            return
        }

        committed = true
        confirmingIndex = currentIndex

        var previous = wallpaperController ? wallpaperController.currentWallpaper : ""
        var previousLive = wallpaperController ? wallpaperController.liveScene : ""
        if (pending && wallpaperController) {
            wallpaperController.setLiveScene(pending.kind === "live" ? pending.id : "")
            if (image !== "") wallpaperController.setCurrentWallpaper(image, instantScreen)
        }

        var method = ""
        var params = {}
        if (themeChanges || (image !== "" && entry.kind === "dynamic")) {
            method = "apply"
            params = { slug: entry.slug }
            if (image !== "") params.wallpaper = image
        } else if (image !== "") {
            method = "setWallpaper"
            params = { path: image }
        }
        // A tema nem valtozik, es a paletta sem szamolodik ujra: az elonezet
        // ugyanaz, mint az eredeti, nincs mire varni.
        if (!themeChanges && (entry.kind !== "dynamic" || image === "")) restoreOriginal()

        if (method !== "") {
            applying = true
            backend.call("theme", method, params, (result, error) => {
                controller.applying = false
                if (!error) return
                // Bezarva mar nincs hova kiirni a hibat, ezert legalabb ne
                // hagyjuk az asztalt hazug allapotban: vissza az eredetire.
                console.warn("Appearance: a tema nem alkalmazhato:", error.message)
                controller.restoreOriginal()
                if (controller.wallpaperController && pending) {
                    controller.wallpaperController.setLiveScene(previousLive)
                    if (previous !== "") controller.wallpaperController.setCurrentWallpaper(previous)
                }
            })
        }

        confirmTimer.restart()
    }

    Timer {
        id: confirmTimer
        interval: controller.confirmDelay
        onTriggered: controller.closeRequested()
    }
}
