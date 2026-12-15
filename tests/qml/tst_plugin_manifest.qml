import QtQuick
import QtTest
import "../../core/PluginManifest.js" as Manifest

TestCase {
    name: "PluginManifest"

    readonly property string pluginsDir: "/opt/vellum shell/plugins"

    function manifest(overrides) {
        var base = {
            "id": "hello",
            "name": "Hello",
            "version": "1.0.0",
            "author": "Someone",
            "description": "Says hello.",
            "vellumApi": 1,
            "entryPoints": { "barWidget": "BarWidget.qml" }
        };
        return JSON.stringify(Object.assign(base, overrides || {}));
    }

    function parse(text, dirName) {
        return Manifest.parse(dirName || "hello", text, pluginsDir, 1);
    }

    function test_valid_manifest_is_normalized() {
        var entry = parse(manifest({ "author": { "name": " Ada " }, "bar": { "defaultZone": "left" } }));
        verify(entry.valid, entry.error);
        compare(entry.error, "");
        compare(entry.dir, "/opt/vellum shell/plugins/hello");
        compare(entry.author, "Ada");
        compare(entry.entryPoints.barWidget, "BarWidget.qml");
        compare(entry.entryPoints.main, "");
        compare(entry.bar.defaultZone, "left");
        compare(entry.icon, "\u{f0431}");
    }

    function test_id_must_match_folder() {
        var entry = parse(manifest(), "other");
        verify(!entry.valid);
        verify(entry.error.indexOf("folder name") >= 0, entry.error);
    }

    function test_required_metadata() {
        var entry = parse(JSON.stringify({ "id": "hello" }));
        verify(!entry.valid);
        verify(entry.error.indexOf("\"version\" is missing") >= 0, entry.error);
        verify(entry.error.indexOf("\"author\" is missing") >= 0, entry.error);
        verify(entry.error.indexOf("\"description\" is missing") >= 0, entry.error);
        verify(entry.error.indexOf("\"entryPoints\" is missing") >= 0, entry.error);
        compare(entry.name, "hello");
    }

    function test_newer_api_is_rejected() {
        var entry = parse(manifest({ "vellumApi": 2 }));
        verify(!entry.valid);
        verify(entry.error.indexOf("needs plugin API 2") >= 0, entry.error);
    }

    function test_entry_points_stay_inside_the_folder() {
        verify(!parse(manifest({ "entryPoints": { "main": "../evil.qml" } })).valid);
        verify(!parse(manifest({ "entryPoints": { "main": "/tmp/evil.qml" } })).valid);
        verify(!parse(manifest({ "entryPoints": { "main": "script.js" } })).valid);
        verify(!parse(manifest({ "entryPoints": {} })).valid);
        verify(parse(manifest({ "entryPoints": { "main": "src/Main.qml" } })).valid);
    }

    function test_bad_json_and_zone() {
        var broken = parse("{ not json");
        verify(!broken.valid);
        verify(broken.error.indexOf("not valid JSON") >= 0, broken.error);
        verify(!parse("[]").valid);
        verify(!parse(manifest({ "bar": { "defaultZone": "top" } })).valid);
    }
}
