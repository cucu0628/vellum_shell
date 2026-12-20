import QtQuick
import Quickshell
import Quickshell.Io
import "LauncherCache.js" as Cache

// Alkalmazasikon feloldasa: eloszor a Qt ikontemaja, utana egy sajat
// fajlindex a hicolor- es pixmaps-konyvtarakrol. Az index azert kell, mert a
// futo shell Qt-ja nem koveti a `vellum-a`/`vellum-b` temacseret: a regi tema
// konyvtara eltunik, es onnantol a temakereses minden nevre uresen ter vissza
// (a flatpakos es a pixmaps-ikonok igy betu-csempeve valnak).
Item {
    id: resolver

    property var iconCache: Cache.iconCache
    property var iconCacheKeys: Cache.iconCacheKeys
    readonly property int maxCacheEntries: 256
    // ikonnev -> { path, rank }; a hicolor `apps` es a pixmaps fajljai.
    property var fileIndex: Cache.fileIndex || ({})
    // Novekszik, amikor a fajlindex elkeszul: a kotesek ettol ujraszamolnak.
    property int revision: Cache.fileIndex !== null ? 1 : 0

    width: 0
    height: 0
    visible: false

    // Egyszer indul el: ha a megosztott cache-ben mar megvan az index, egy
    // kesobbi launcher-ujratoltesnel mar nem futtatunk uj `find -L` folyamatot.
    property bool eager: false
    property bool _started: Cache.fileIndex !== null

    function ensureLoaded() {
        if (_started) return
        _started = true
        indexer.running = true
    }

    Component.onCompleted: if (eager) ensureLoaded()

    // Egyszeri bejaras indulaskor, nem ismetlodo lekerdezes.
    Process {
        id: indexer

        command: ["sh", "-c", "for d in \"${XDG_DATA_HOME:-$HOME/.local/share}\" $(printf %s \"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}\" | tr : ' '); do [ -d \"$d/icons/hicolor\" ] && find -L \"$d/icons/hicolor\" -path '*/apps/*' -type f \\( -name '*.svg' -o -name '*.png' \\) 2>/dev/null; [ -d \"$d/pixmaps\" ] && find -L \"$d/pixmaps\" -maxdepth 1 -type f \\( -name '*.svg' -o -name '*.png' \\) 2>/dev/null; done; true"]

        stdout: StdioCollector {
            onStreamFinished: resolver.loadFileIndex(this.text || "")
        }
    }

    // scalable > nagyobb meret (256-ig) > kisebb > pixmaps. Az elso talalat
    // nyer azonos rangnal: az XDG-sorrend (sajat, flatpak, rendszer) szamit.
    function fileRank(path) {
        if (path.indexOf("/scalable/") >= 0) return 1000
        var size = /\/(\d+)x\d+(@\d+)?\//.exec(path)
        if (size) {
            var n = parseInt(size[1])
            return n <= 256 ? n : 256 - n / 1000
        }
        return 1
    }

    function loadFileIndex(text) {
        var index = {}
        var lines = text.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var path = lines[i]
            if (path === "") continue
            var name = path.slice(path.lastIndexOf("/") + 1).replace(/\.(svg|png)$/, "")
            var rank = fileRank(path)
            var known = index[name]
            if (known === undefined || rank > known.rank) index[name] = { "path": path, "rank": rank }
        }
        Cache.fileIndex = index
        Cache.iconCache = {}
        Cache.iconCacheKeys = []
        fileIndex = index
        iconCache = Cache.iconCache
        iconCacheKeys = Cache.iconCacheKeys
        revision++
    }

    function indexedIconPath(icon) {
        if (!icon || icon === "" || icon.indexOf("/") >= 0) return ""
        var entry = fileIndex[icon]
        return entry ? "file://" + entry.path : ""
    }

    function fallbackIcon(app) {
        var text = app ? (app.name || app.id || "") : ""
        return text && text.length > 0 ? text.charAt(0).toUpperCase() : "?"
    }

    function addIconCandidate(candidates, icon) {
        if (!icon || icon === "") return
        for (var i = 0; i < candidates.length; i++) {
            if (candidates[i] === icon) return
        }
        candidates.push(icon)
    }

    function addIconFallbacks(candidates, app) {
        var id = (app.id || "").replace(/\.desktop$/, "")
        var name = (app.name || "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "")
        var generic = (app.genericName || "").toLowerCase()

        addIconCandidate(candidates, id)
        addIconCandidate(candidates, id.replace(/^org\.kde\./, ""))
        addIconCandidate(candidates, id.replace(/^org\.gnome\./, ""))
        addIconCandidate(candidates, name)

        if (generic.indexOf("settings") >= 0 || name.indexOf("settings") >= 0) addIconCandidate(candidates, "preferences-system")
        if (generic.indexOf("monitor") >= 0 || name.indexOf("monitor") >= 0) addIconCandidate(candidates, "utilities-system-monitor")
        if (generic.indexOf("terminal") >= 0 || name.indexOf("terminal") >= 0) addIconCandidate(candidates, "utilities-terminal")
        if (generic.indexOf("text editor") >= 0 || name.indexOf("vim") >= 0) addIconCandidate(candidates, "accessories-text-editor")
        if (name.indexOf("virtual-machine") >= 0 || name.indexOf("virt") >= 0) addIconCandidate(candidates, "virt-manager")
    }

    function usableIconPath(icon) {
        if (!icon || icon === "") return ""

        var path = ""
        if (icon.startsWith("file:")) path = icon
        else if (icon.startsWith("/")) path = "file://" + icon
        else path = Quickshell.iconPath(icon, true)

        if (path.indexOf("/Humanity/devices/48/") !== -1) return ""
        // This Breeze asset contains a path element without path data and QtSvg warns on every load.
        if (path.indexOf("/breeze/devices/64/printer.svg") !== -1) return ""
        return path
    }

    function cacheIcon(key, path) {
        if (iconCache[key] === undefined) {
            if (iconCacheKeys.length >= maxCacheEntries) delete iconCache[iconCacheKeys.shift()]
            iconCacheKeys.push(key)
        }
        iconCache[key] = path
        return path
    }

    function deepIconSearch(app, candidates) {
        var id = (app.id || "").replace(/\.desktop$/, "")
        var strippedId = id.replace(/-bin$/, "").toLowerCase()
        var allEntries = DesktopEntries.applications.values
        if (strippedId === "") return

        // Csak pontos egyezes (pl. `foo-bin` -> `foo`): reszszo-egyezesre a
        // `steam` egy Steam-jatek ikonjat kapta volna.
        for (var i = 0; i < allEntries.length; i++) {
            var entry = allEntries[i]
            var entryId = (entry.id || "").replace(/\.desktop$/, "").toLowerCase()
            var entryName = (entry.name || "").toLowerCase()

            if (entry !== app && (entryId === strippedId || entryName === strippedId)) {
                addIconCandidate(candidates, entry.icon)
            }
        }
    }

    // Eloszor a tema minden jeloltre, utana a fajlindex: a tema ikonja
    // (pl. a Yaru) elsobbseget kap a hicolor-fajllal szemben.
    function firstUsable(candidates, start) {
        for (var i = start; i < candidates.length; i++) {
            var path = usableIconPath(candidates[i])
            if (path !== "") return path
        }
        for (var j = start; j < candidates.length; j++) {
            var indexed = indexedIconPath(candidates[j])
            if (indexed !== "") return indexed
        }
        return ""
    }

    function resolve(app) {
        if (!app) return ""
        var cacheKey = (app.id || app.name || "") + "|" + (app.icon || "")
        if (iconCache[cacheKey] !== undefined) return iconCache[cacheKey]

        var candidates = []
        addIconCandidate(candidates, app.icon)
        addIconFallbacks(candidates, app)

        var found = firstUsable(candidates, 0)
        if (found !== "") return cacheIcon(cacheKey, found)

        var fallbackStart = candidates.length
        deepIconSearch(app, candidates)
        found = firstUsable(candidates, fallbackStart)
        if (found !== "") return cacheIcon(cacheKey, found)

        // Amig a fajlindex nem kesz, nem jegyezzuk meg a kudarcot: a
        // `revision` novelese ujra lekeri.
        if (revision === 0) return ""
        return cacheIcon(cacheKey, "")
    }

}
