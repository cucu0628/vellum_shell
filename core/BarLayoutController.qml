import QtQuick

// A topbar moduljainak kozos, monitorfuggetlen elrendezese. A teljes katalogus
// minden modulja pontosan egy zonaban szerepel; a `hidden` ugyanennek a negyedik,
// nem renderelt zonaja. Az elrendezes a `settings.json` `bar` szekcioja; a
// tarolo figyeli a fajlt, igy egy kulso szerkesztes is eloben megjelenik, de
// iras csak egy szerkesztoi muvelet (huzas, gomb, billentyu) utan tortenik.
Item {
    id: controller

    // A kozos `settings.json` (core/SettingsStore.qml).
    property var settings: null
    // A bekapcsolt pluginok sav-moduljai (core/PluginRegistry.qml
    // `barModules`), `plugin:<id>` azonositoval. A katalogus vegere kerulnek.
    property var extraModules: []

    readonly property var moduleCatalog: [{
        "id": "workspaces",
        "label": "Workspaces",
        "icon": "󰍹",
        "defaultZone": "left"
    }, {
        "id": "privacy",
        "label": "Privacy",
        "icon": "󰒃",
        "defaultZone": "left"
    }, {
        "id": "clock",
        "label": "Clock / media",
        "icon": "󰥔",
        "defaultZone": "center"
    }, {
        "id": "tray",
        "label": "System tray",
        "icon": "󰀻",
        "defaultZone": "right"
    }, {
        "id": "connectivity",
        "label": "Network / VPN",
        "icon": "󰤨",
        "defaultZone": "right"
    }, {
        "id": "bluetooth",
        "label": "Bluetooth",
        "icon": "󰂯",
        "defaultZone": "right"
    }, {
        "id": "removable",
        "label": "Removable drives",
        "icon": "󰕓",
        "defaultZone": "right"
    }, {
        "id": "audio",
        "label": "Audio",
        "icon": "",
        "defaultZone": "right"
    }, {
        "id": "notifications",
        "label": "Notifications",
        "icon": "󰂞",
        "defaultZone": "right"
    }, {
        "id": "ai",
        "label": "AI usage",
        "icon": "󰚩",
        "defaultZone": "right"
    }, {
        "id": "system-monitor",
        "label": "System monitor",
        "icon": "󰍛",
        "defaultZone": "right"
    }, {
        "id": "battery",
        "label": "Battery",
        "icon": "󰁹",
        "defaultZone": "right"
    }]
    readonly property var catalog: moduleCatalog.concat(extraModules)
    readonly property var zoneNames: ["left", "center", "right", "hidden"]

    property var leftModules: ["workspaces", "privacy"]
    property var centerModules: ["clock"]
    property var rightModules: ["tray", "connectivity", "bluetooth", "removable", "audio", "notifications", "ai", "system-monitor", "battery"]
    property var hiddenModules: []
    readonly property bool ready: settings !== null && settings.loaded
    property string errorMessage: ""

    width: 0
    height: 0
    visible: false

    function defaultLayout() {
        var result = {
            "left": [],
            "center": [],
            "right": [],
            "hidden": []
        };
        for (var i = 0; i < catalog.length; i++)
            result[catalog[i].defaultZone].push(catalog[i].id);
        return result;
    }

    function knownModule(id) {
        for (var i = 0; i < catalog.length; i++) {
            if (catalog[i].id === id)
                return true;
        }
        return false;
    }

    function moduleInfo(id) {
        for (var i = 0; i < catalog.length; i++) {
            if (catalog[i].id === id)
                return catalog[i];
        }
        return {
            "id": id,
            "label": id,
            "icon": "?",
            "defaultZone": "hidden"
        };
    }

    function items(zone) {
        if (zone === "left") return leftModules;
        if (zone === "center") return centerModules;
        if (zone === "right") return rightModules;
        return hiddenModules;
    }

    function sanitizedLayout(candidate) {
        var result = {
            "left": [],
            "center": [],
            "right": [],
            "hidden": []
        };
        var seen = {};
        for (var z = 0; z < zoneNames.length; z++) {
            var zone = zoneNames[z];
            var source = candidate && Array.isArray(candidate[zone]) ? candidate[zone] : [];
            for (var i = 0; i < source.length; i++) {
                var id = (source[i] || "").toString();
                if (!knownModule(id) || seen[id])
                    continue;
                seen[id] = true;
                result[zone].push(id);
            }
        }

        // Egy uj Vellum-verzio uj modulja regi config mellett se tunjon el.
        for (var j = 0; j < catalog.length; j++) {
            var module = catalog[j];
            if (!seen[module.id])
                result[module.defaultZone].push(module.id);
        }
        return result;
    }

    function zonesEqual(left, right) {
        if (!left || !right || left.length !== right.length)
            return false;
        for (var i = 0; i < left.length; i++) {
            if (left[i] !== right[i])
                return false;
        }
        return true;
    }

    function applyLayout(layout) {
        if (!zonesEqual(leftModules, layout.left))
            leftModules = layout.left.slice();
        if (!zonesEqual(centerModules, layout.center))
            centerModules = layout.center.slice();
        if (!zonesEqual(rightModules, layout.right))
            rightModules = layout.right.slice();
        if (!zonesEqual(hiddenModules, layout.hidden))
            hiddenModules = layout.hidden.slice();
    }

    function currentLayout() {
        return {
            "left": leftModules,
            "center": centerModules,
            "right": rightModules,
            "hidden": hiddenModules
        };
    }

    // Barmelyik beallitas valtozasa uj `data`-t ad; a zonakat csak tenyleges
    // elteres eseten csereljuk, kulonben a sav modulai feleslegesen ujraepulnenek.
    function syncFromSettings() {
        if (!settings || !settings.loaded)
            return;
        if (settings.invalid) {
            errorMessage = "settings.json is invalid; the bar layout cannot be saved.";
            return;
        }
        var layout = sanitizedLayout(settings.section("bar"));
        if (JSON.stringify(layout) !== JSON.stringify(currentLayout()))
            applyLayout(layout);
        errorMessage = "";
    }

    function zoneOf(id) {
        for (var z = 0; z < zoneNames.length; z++) {
            var zone = zoneNames[z];
            if (items(zone).indexOf(id) >= 0)
                return zone;
        }
        return "";
    }

    function moveModule(id, targetZone, targetIndex) {
        if (!knownModule(id) || zoneNames.indexOf(targetZone) < 0)
            return;

        var layout = {
            "left": leftModules.slice(),
            "center": centerModules.slice(),
            "right": rightModules.slice(),
            "hidden": hiddenModules.slice()
        };
        var sourceZone = zoneOf(id);
        var sourceIndex = sourceZone === "" ? -1 : layout[sourceZone].indexOf(id);
        if (sourceIndex >= 0)
            layout[sourceZone].splice(sourceIndex, 1);

        var requestedIndex = Number(targetIndex);
        if (isNaN(requestedIndex))
            requestedIndex = layout[targetZone].length;
        if (sourceZone === targetZone && sourceIndex >= 0 && sourceIndex < requestedIndex)
            requestedIndex--;
        var index = Math.max(0, Math.min(layout[targetZone].length, Math.round(requestedIndex)));
        layout[targetZone].splice(index, 0, id);

        applyLayout(layout);
        errorMessage = "";
        saveTimer.restart();
    }

    function reset() {
        applyLayout(defaultLayout());
        errorMessage = "";
        saveTimer.restart();
    }

    // Egy korabbi `currentLayout()` visszaallitasa (pl. a Reset visszavonasa).
    function restoreLayout(layout) {
        applyLayout(sanitizedLayout(layout));
        errorMessage = "";
        saveTimer.restart();
    }

    function hideModule(id) {
        if (zoneOf(id) !== "hidden")
            moveModule(id, "hidden", hiddenModules.length);
    }

    // Az alapertelmezett zonaja vegere kerul; ami alapbol rejtett, jobbra.
    function showModule(id) {
        if (zoneOf(id) !== "hidden")
            return;
        var zone = moduleInfo(id).defaultZone;
        if (zone === "hidden" || zoneNames.indexOf(zone) < 0)
            zone = "right";
        moveModule(id, zone, items(zone).length);
    }

    // Egy lepes a savon balra (-1) vagy jobbra (+1). A zona szelen a
    // szomszedos zonaba lep at, ugy, ahogy a savon latszik.
    function moveBy(id, delta) {
        var zone = zoneOf(id);
        if (zone === "" || zone === "hidden")
            return;
        var visibleZones = ["left", "center", "right"];
        var index = items(zone).indexOf(id);
        var zoneAt = visibleZones.indexOf(zone);
        if (delta < 0) {
            if (index > 0)
                moveModule(id, zone, index - 1);
            else if (zoneAt > 0)
                moveModule(id, visibleZones[zoneAt - 1], items(visibleZones[zoneAt - 1]).length);
        } else {
            if (index < items(zone).length - 1)
                moveModule(id, zone, index + 2);
            else if (zoneAt < visibleZones.length - 1)
                moveModule(id, visibleZones[zoneAt + 1], 0);
        }
    }

    // Masik zonaba: jobbra lepve az elejere, balra lepve a vegere kerul, igy
    // a savon a leheto legkevesebbet ugrik.
    function moveToZone(id, targetZone) {
        var zone = zoneOf(id);
        if (zone === targetZone)
            return;
        var order = ["left", "center", "right"];
        var towardsRight = order.indexOf(targetZone) > order.indexOf(zone);
        moveModule(id, targetZone, towardsRight && zone !== "hidden" ? 0 : items(targetZone).length);
    }

    function save() {
        if (!settings) {
            errorMessage = "The bar layout could not be saved.";
            return;
        }
        var layout = currentLayout();
        settings.setSection("bar", {
            "left": withStoredPluginModules("left", layout.left),
            "center": withStoredPluginModules("center", layout.center),
            "right": withStoredPluginModules("right", layout.right),
            "hidden": withStoredPluginModules("hidden", layout.hidden)
        });
    }

    // Egy eppen kikapcsolt (vagy meg be nem toltott) plugin mentett helye ne
    // vesszen el, amikor a felhasznalo kozben atrendezi a savot: a regi
    // indexere kerul vissza.
    function withStoredPluginModules(zone, modules) {
        var result = modules.slice();
        var stored = settings ? settings.section("bar")[zone] : null;
        if (!Array.isArray(stored))
            return result;
        for (var i = 0; i < stored.length; i++) {
            var id = stored[i];
            if (typeof id === "string" && id.indexOf("plugin:") === 0 && !knownModule(id) && result.indexOf(id) < 0)
                result.splice(Math.min(i, result.length), 0, id);
        }
        return result;
    }

    Timer {
        id: saveTimer

        interval: 120
        onTriggered: controller.save()
    }

    Connections {
        target: controller.settings

        function onDataChanged() {
            controller.syncFromSettings();
        }

        function onLoadedChanged() {
            controller.syncFromSettings();
        }

        function onInvalidChanged() {
            controller.syncFromSettings();
        }

        function onSaveFailed() {
            controller.errorMessage = "The bar layout could not be saved.";
        }
    }

    // A pluginok a beallitasok utan, aszinkron toltodnek be: a mentett
    // helyuket ilyenkor kell visszaallitani.
    onExtraModulesChanged: syncFromSettings()
    onSettingsChanged: syncFromSettings()
    Component.onCompleted: syncFromSettings()
}
