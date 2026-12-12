import QtQuick
import Quickshell

// Amit egy plugin a shellbol lat. Minden belepesi pont (main, barWidget,
// settings) ugyanazt a pluginonkent egy peldanyt kapja `api` neven. Ez a
// plugin API 1. verzioja: uj tag hozzaadhato, meglevo nem tavolithato el es
// nem valtoztathatja a jelenteset (core/PluginRegistry.qml `apiVersion`).
QtObject {
    id: api

    required property var registry
    required property string pluginId

    // A plugin.json ellenorzott, normalizalt bejegyzese.
    readonly property var manifest: {
        var list = registry.plugins;
        for (var i = 0; i < list.length; i++) {
            if (list[i].id === pluginId)
                return list[i];
        }
        return ({});
    }
    readonly property string dir: manifest.dir || ""
    readonly property bool enabled: manifest.enabled === true

    // A shell kozos allapota. A `theme` szinei: background, foreground,
    // accent, surface, muted, outline, warning.
    readonly property var theme: registry.theme
    // core/Backend.qml: call(domain, method, params, callback), topics.*;
    // a daemon nelkul `backend.connected` hamis -- a plugin is degradaljon.
    readonly property var backend: registry.backend
    readonly property string shellDir: registry.shellDir
    readonly property int barHeight: registry.barHeight
    // Igaz, amig a jatek mod aktiv: a pluginok engedjek el a GPU-t es a
    // nehez munkat (pl. betoltott modellt), es ne nyissanak ablakot.
    readonly property bool gameModeActive: registry.gameMode ? registry.gameMode.active === true : false

    // A `main` belepesi pont peldanya (vagy null): a bar widget es a settings
    // ezen keresztul eri el a plugin kozos allapotat.
    readonly property var main: registry.mainInstances[pluginId] || null

    // A plugin sajat beallitasai (`settings.json` -> plugins.config.<id>).
    // Reaktiv: kulso szerkesztes vagy `setSetting` utan frissul.
    readonly property var config: {
        registry.section;
        return registry.configFor(pluginId);
    }

    function setting(key, fallback) {
        var value = config[key];
        return value === undefined || value === null ? fallback : value;
    }

    // JSON-ba irhato ertek; `undefined` torli a kulcsot.
    function setSetting(key, value) {
        return registry.setConfigValue(pluginId, key, value);
    }

    // A plugin mappajan beluli fajl utvonala, illetve URL-je (kepekhez,
    // tovabbi QML fajlokhoz).
    function path(relativePath) {
        return dir + "/" + (relativePath || "");
    }

    function url(relativePath) {
        return registry.fileUrl(path(relativePath));
    }

    function focusedScreen() {
        return registry.focusedScreen();
    }

    // Levalasztott parancs, pl. ["notify-send", "Hello"]. Kimenetet olvasni
    // a plugin sajat Quickshell.Io Process-evel lehet.
    function run(command) {
        if (Array.isArray(command) && command.length > 0)
            Quickshell.execDetached(command);
    }

    function openSettings() {
        registry.openSettings(pluginId);
    }

    function log(message) {
        console.info("[plugin:" + pluginId + "]", message);
    }

    function warn(message) {
        console.warn("[plugin:" + pluginId + "]", message);
    }
}
