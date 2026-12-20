pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import "PluginManifest.js" as Manifest

// A plugin-rendszer kozponti allapota. A `plugins/<id>/plugin.json`
// manifesteket esemenyvezerelten figyeli (FolderListModel + FileView), a
// ki/be kapcsolt allapotot es a pluginok sajat beallitasait a kozos
// `settings.json` `plugins` szekciojaba irja:
//
//     "plugins": {
//         "enabled": ["uptime"],
//         "config": { "uptime": { "compact": true } }
//     }
//
// Uj plugin alapbol ki van kapcsolva: a plugin a shell jogaival fut, ezert
// csak a felhasznalo kapcsolhatja be. Egy hibas manifest vagy egy le nem
// fordulo QML fajl csak az adott pluginra hat, a shell tovabb indul.
//
// Belepesi pontok (manifest `entryPoints`):
//   main      -- egyszer peldanyosodik, amig a plugin be van kapcsolva
//   barWidget -- a topbar modulkatalogusaba kerul `plugin:<id>` neven
//   settings  -- a Settings > Plugins oldalon, a plugin sora alatt
// Mindegyik egy `api` (core/PluginApi.qml) kezdoerteket kap.
Item {
    id: registry

    required property string shellDir
    // A kozos `settings.json` (core/SettingsStore.qml).
    property var settings: null
    property var theme: null
    property var backend: null
    property int barHeight: 26
    // core/GameModeController.qml; null = nincs jatek mod (a pluginok `false`-t latnak).
    property var gameMode: null
    // function() -> ShellScreen; a fokuszalt monitor.
    property var focusedScreenProvider: null
    // function(pluginId); a Settings > Plugins oldalt nyitja.
    property var openSettingsProvider: null

    // A plugin API verzioja. Novelni csak visszafele nem kompatibilis
    // valtozasnal kell; a manifest `vellumApi` erteke legfeljebb ennyi lehet.
    readonly property int apiVersion: 1
    readonly property string pluginsDir: shellDir !== "" ? shellDir + "/plugins" : ""
    readonly property var entryKinds: Manifest.entryKinds

    // mappanev -> beolvasott manifest (ervenyes vagy hibas bejegyzes)
    property var manifests: ({})
    // plugin id -> futas kozbeni hiba (le nem fordulo QML, createObject hiba)
    property var runtimeErrors: ({})
    // plugin id -> a `main` belepesi pont peldanya
    property var mainInstances: ({})

    readonly property var section: {
        var data = settings ? settings.data : null;
        var group = data ? data.plugins : null;
        return group && typeof group === "object" && !Array.isArray(group) ? group : ({});
    }
    readonly property var enabledIds: Array.isArray(section.enabled)
        ? section.enabled.filter(id => typeof id === "string")
        : []

    // Minden felfedezett plugin, nev szerint rendezve, `enabled` es
    // `runtimeError` mezovel kiegeszitve.
    readonly property var plugins: {
        var list = [];
        for (var key in manifests) {
            var entry = Object.assign({}, manifests[key]);
            entry.enabled = entry.valid && enabledIds.indexOf(entry.id) >= 0;
            entry.runtimeError = runtimeErrors[entry.id] || "";
            list.push(entry);
        }
        list.sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
        return list;
    }
    readonly property var activePlugins: plugins.filter(entry => entry.enabled)
    readonly property var activeMainIds: activePlugins.filter(entry => entry.entryPoints.main !== "").map(entry => entry.id)
    // A bekapcsolt pluginok QML fajljai. A Quickshell csak a sajat, statikusan
    // importalt fajljait figyeli, a QML motor pedig a leforditott komponenst
    // gyorsitotarazza -- egy szerkesztes utan ezert az egesz shellt toltjuk
    // ujra, ugyanugy, mint amikor a shell egy sajat fajlja valtozik.
    readonly property var watchedSources: {
        var paths = [];
        for (var i = 0; i < activePlugins.length; i++) {
            var entry = activePlugins[i];
            for (var j = 0; j < entryKinds.length; j++) {
                var file = entry.entryPoints[entryKinds[j]];
                if (file !== "" && paths.indexOf(entry.dir + "/" + file) < 0)
                    paths.push(entry.dir + "/" + file);
            }
        }
        return paths;
    }
    // A topbar katalogusanak kiegeszitese (core/BarLayoutController.qml).
    readonly property var barModules: activePlugins.filter(entry => entry.entryPoints.barWidget !== "").map(entry => ({
        "id": "plugin:" + entry.id,
        "label": entry.name,
        "icon": entry.icon,
        "defaultZone": entry.bar.defaultZone,
        "plugin": entry.id
    }))

    // Egy plugin ujra lett olvasva (manifest-valtozas, ki/bekapcsolas):
    // a PluginSlot-ok ujraepitik a peldanyukat.
    signal pluginReloaded(string pluginId)

    width: 0
    height: 0
    visible: false

    // -- lekerdezesek -----------------------------------------------------

    function pluginById(id) {
        for (var i = 0; i < plugins.length; i++) {
            if (plugins[i].id === id)
                return plugins[i];
        }
        return null;
    }

    function isActive(id) {
        var entry = pluginById(id);
        return entry !== null && entry.enabled;
    }

    function pluginIdOfModule(moduleId) {
        var text = (moduleId || "").toString();
        return text.indexOf("plugin:") === 0 ? text.slice(7) : "";
    }

    function configFor(id) {
        var config = section.config;
        var group = config && typeof config === "object" ? config[id] : null;
        return group && typeof group === "object" && !Array.isArray(group) ? group : ({});
    }

    function focusedScreen() {
        return typeof focusedScreenProvider === "function" ? focusedScreenProvider() : null;
    }

    function openSettings(id) {
        if (typeof openSettingsProvider === "function")
            openSettingsProvider(id || "");
    }

    function fileUrl(path) {
        return "file://" + path.split("/").map(part => encodeURIComponent(part)).join("/");
    }

    // -- irasok -----------------------------------------------------------

    function writeSection(next) {
        if (!settings) {
            console.warn("Vellum plugins: no settings store, the change is not saved");
            return false;
        }
        settings.setSection("plugins", next);
        return true;
    }

    function setEnabled(id, on) {
        var entry = pluginById(id);
        if (on && (!entry || !entry.valid))
            return false;
        var ids = enabledIds.filter(existing => existing !== id);
        if (on)
            ids.push(id);
        clearRuntimeError(id);
        var next = Object.assign({}, section);
        next.enabled = ids;
        return writeSection(next);
    }

    function setConfigValue(id, key, value) {
        var config = Object.assign({}, section.config && typeof section.config === "object" ? section.config : {});
        var group = Object.assign({}, configFor(id));
        if (value === undefined)
            delete group[key];
        else
            group[key] = value;
        config[id] = group;
        var next = Object.assign({}, section);
        next.config = config;
        return writeSection(next);
    }

    function setRuntimeError(id, message) {
        var next = Object.assign({}, runtimeErrors);
        next[id] = message;
        runtimeErrors = next;
        console.warn("Vellum plugin " + id + ": " + message);
    }

    function clearRuntimeError(id) {
        if (runtimeErrors[id] === undefined)
            return;
        var next = Object.assign({}, runtimeErrors);
        delete next[id];
        runtimeErrors = next;
    }

    // -- manifestek -------------------------------------------------------

    function invalidEntry(dirName, message) {
        return Manifest.invalidEntry(dirName, message, pluginsDir);
    }

    // Egy `plugin.json` ellenorzese (core/PluginManifest.js). Ervenytelen
    // manifest eseten is bejegyzest ad vissza, hogy a Settings oldalon
    // latsszon, mi a baj vele.
    function parseManifest(dirName, text) {
        return Manifest.parse(dirName, text, pluginsDir, apiVersion);
    }

    function ingest(dirName, text) {
        var previous = manifests[dirName];
        var entry = parseManifest(dirName, text);
        entry.revision = previous ? previous.revision + 1 : 0;
        var next = Object.assign({}, manifests);
        next[dirName] = entry;
        manifests = next;
        clearRuntimeError(entry.id);
        if (previous)
            reloadPlugin(entry.id);
    }

    function ingestFailure(dirName, message) {
        var previous = manifests[dirName];
        var entry = invalidEntry(dirName, message);
        entry.revision = previous ? previous.revision + 1 : 0;
        var next = Object.assign({}, manifests);
        next[dirName] = entry;
        manifests = next;
    }

    function forget(dirName) {
        if (manifests[dirName] === undefined)
            return;
        var next = Object.assign({}, manifests);
        delete next[dirName];
        manifests = next;
    }

    // A mappa ujraolvasasa: a manifestek ujra betoltodnek, a futo peldanyok
    // ujraepulnek.
    function rescan() {
        for (var i = 0; i < manifestWatchers.count; i++) {
            var watcher = manifestWatchers.objectAt(i);
            if (watcher)
                watcher.reload();
        }
    }

    // -- peldanyositas ----------------------------------------------------

    property var _components: ({})
    property var _apis: ({})

    function apiFor(id) {
        if (!_apis[id])
            _apis[id] = apiComponent.createObject(registry, { "registry": registry, "pluginId": id });
        return _apis[id];
    }

    // A plugin belepesi pontjanak komponense, vagy null. A hibat a plugin
    // bejegyzesere irjuk, nem dobjuk tovabb.
    function component(id, kind) {
        var entry = pluginById(id);
        if (!entry || !entry.enabled)
            return null;
        var file = entry.entryPoints[kind];
        if (!file)
            return null;
        var key = id + "/" + kind + "/" + entry.revision;
        if (_components[key])
            return _components[key];
        var created = Qt.createComponent(fileUrl(entry.dir + "/" + file), Component.PreferSynchronous);
        if (created.status === Component.Error) {
            setRuntimeError(id, file + ": " + created.errorString().trim());
            return null;
        }
        _components[key] = created;
        return created;
    }

    // Az `api` mellett a `properties` kezdoertekeit kapja (pl. `barScreen`).
    function instantiate(id, kind, parent, properties) {
        var created = component(id, kind);
        if (!created)
            return null;
        if (created.status !== Component.Ready) {
            setRuntimeError(id, created.url + " is still loading");
            return null;
        }
        var initial = Object.assign({ "api": apiFor(id) }, properties || {});
        var instance = created.createObject(parent, initial);
        if (!instance)
            setRuntimeError(id, entryFile(id, kind) + ": the component could not be created");
        return instance;
    }

    function entryFile(id, kind) {
        var entry = pluginById(id);
        return entry ? entry.entryPoints[kind] : kind;
    }

    function reloadPlugin(id) {
        if (mainInstances[id] !== undefined) {
            stopMain(id);
            syncMains();
        }
        pluginReloaded(id);
    }

    function startMain(id) {
        var instance = instantiate(id, "main", registry, {});
        if (!instance)
            return;
        var next = Object.assign({}, mainInstances);
        next[id] = instance;
        mainInstances = next;
    }

    function stopMain(id) {
        var instance = mainInstances[id];
        var next = Object.assign({}, mainInstances);
        delete next[id];
        mainInstances = next;
        if (instance)
            instance.destroy();
    }

    // Csak a valtozast kovetjuk: egy plugin bekapcsolasa nem inditja ujra a
    // tobbit (egy Instantiator a teljes tombcseren mindet ujraepitene).
    function syncMains() {
        var wanted = activeMainIds;
        for (var id in mainInstances) {
            if (wanted.indexOf(id) < 0)
                stopMain(id);
        }
        for (var i = 0; i < wanted.length; i++) {
            if (mainInstances[wanted[i]] === undefined)
                startMain(wanted[i]);
        }
    }

    onActiveMainIdsChanged: Qt.callLater(syncMains)

    Component.onDestruction: {
        for (var id in mainInstances) {
            if (mainInstances[id])
                mainInstances[id].destroy();
        }
    }

    Component {
        id: apiComponent

        PluginApi {}
    }

    Timer {
        id: sourceReload

        interval: 400
        onTriggered: {
            console.info("Vellum plugins: a plugin source file changed, reloading the shell");
            Quickshell.reload(false);
        }
    }

    Instantiator {
        model: Quickshell.watchFiles ? registry.watchedSources : []

        delegate: FileView {
            required property string modelData

            path: modelData
            watchChanges: true
            printErrors: false
            onFileChanged: sourceReload.restart()
        }
    }

    FolderListModel {
        id: pluginFolders

        folder: registry.pluginsDir !== "" ? registry.fileUrl(registry.pluginsDir) : ""
        showDirs: true
        showFiles: false
        showHidden: false
        showDotAndDotDot: false
        sortField: FolderListModel.Name
    }

    Instantiator {
        id: manifestWatchers

        model: pluginFolders

        delegate: FileView {
            id: watcher

            required property string fileName
            property string dirName: ""

            path: registry.pluginsDir + "/" + fileName + "/plugin.json"
            watchChanges: true
            printErrors: false
            onLoaded: registry.ingest(fileName, text())
            onLoadFailed: registry.ingestFailure(fileName, "plugin.json is missing or unreadable.")
            onFileChanged: reload()
            Component.onCompleted: dirName = fileName
            Component.onDestruction: registry.forget(dirName)
        }
    }
}
