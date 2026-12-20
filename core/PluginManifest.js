.pragma library

// A `plugin.json` manifest ellenorzese es normalizalasa. Tiszta JS, hogy a
// qmltestrunner Quickshell nelkul is tesztelhesse (tests/qml/
// tst_plugin_manifest.qml); a core/PluginRegistry.qml hasznalja.

var entryKinds = ["main", "barWidget", "settings"];
var barZones = ["left", "center", "right", "hidden"];
var defaultIcon = "\u{f0431}";

function relativeQml(value) {
    if (value === undefined || value === null || value === "")
        return "";
    if (typeof value !== "string" || !/\.qml$/.test(value) || value.charAt(0) === "/" || value.split("/").indexOf("..") >= 0)
        return null;
    return value;
}

function authorName(value) {
    if (typeof value === "string")
        return value.trim();
    if (value && typeof value === "object" && typeof value.name === "string")
        return value.name.trim();
    return "";
}

function textField(value) {
    return typeof value === "string" ? value.trim() : "";
}

function invalidEntry(dirName, message, pluginsDir) {
    return {
        "id": dirName,
        "dirName": dirName,
        "dir": pluginsDir + "/" + dirName,
        "name": dirName,
        "version": "",
        "author": "",
        "description": "",
        "license": "",
        "homepage": "",
        "icon": defaultIcon,
        "apiVersion": 0,
        "entryPoints": { "main": "", "barWidget": "", "settings": "" },
        "bar": { "defaultZone": "right" },
        "valid": false,
        "error": message,
        "revision": 0
    };
}

// Egy `plugin.json` ellenorzese. Ervenytelen manifest eseten is bejegyzest
// adunk vissza, hogy a Settings oldalon latsszon, mi a baj vele.
function parse(dirName, text, pluginsDir, apiVersion) {
    var raw;
    try {
        raw = JSON.parse(text);
    } catch (error) {
        return invalidEntry(dirName, "plugin.json is not valid JSON: " + error.message, pluginsDir);
    }
    if (!raw || typeof raw !== "object" || Array.isArray(raw))
        return invalidEntry(dirName, "plugin.json must contain a JSON object.", pluginsDir);

    var entry = invalidEntry(dirName, "", pluginsDir);
    entry.name = textField(raw.name) || dirName;
    entry.version = textField(raw.version);
    entry.author = authorName(raw.author);
    entry.description = textField(raw.description);
    entry.license = textField(raw.license);
    entry.homepage = textField(raw.homepage);
    entry.icon = textField(raw.icon) || defaultIcon;
    entry.apiVersion = Number(raw.vellumApi);

    var problems = [];
    if (raw.id !== dirName)
        problems.push("\"id\" must equal the folder name \"" + dirName + "\"");
    if (!/^[a-z0-9][a-z0-9-]{0,47}$/.test(dirName))
        problems.push("the folder name may only use a-z, 0-9 and -");
    if (entry.version === "")
        problems.push("\"version\" is missing");
    if (entry.author === "")
        problems.push("\"author\" is missing");
    if (entry.description === "")
        problems.push("\"description\" is missing");
    if (!Number.isInteger(entry.apiVersion) || entry.apiVersion < 1)
        problems.push("\"vellumApi\" must be a whole number");
    else if (entry.apiVersion > apiVersion)
        problems.push("needs plugin API " + entry.apiVersion + ", this Vellum provides " + apiVersion);

    var points = raw.entryPoints && typeof raw.entryPoints === "object" && !Array.isArray(raw.entryPoints) ? raw.entryPoints : null;
    if (!points) {
        problems.push("\"entryPoints\" is missing");
    } else {
        for (var i = 0; i < entryKinds.length; i++) {
            var kind = entryKinds[i];
            var file = relativeQml(points[kind]);
            if (file === null)
                problems.push("entryPoints." + kind + " must be a .qml path inside the plugin folder");
            else
                entry.entryPoints[kind] = file;
        }
        if (entry.entryPoints.main === "" && entry.entryPoints.barWidget === "" && entry.entryPoints.settings === "")
            problems.push("\"entryPoints\" names no main, barWidget or settings file");
    }

    var bar = raw.bar && typeof raw.bar === "object" ? raw.bar : {};
    if (bar.defaultZone !== undefined && barZones.indexOf(bar.defaultZone) < 0)
        problems.push("bar.defaultZone must be left, center, right or hidden");
    else if (bar.defaultZone !== undefined)
        entry.bar.defaultZone = bar.defaultZone;

    entry.valid = problems.length === 0;
    entry.error = problems.length > 0 ? problems.join("; ") + "." : "";
    return entry;
}
