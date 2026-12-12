import QtQuick

// Egy plugin belepesi pontjanak (barWidget, settings) helye egy feluleten.
// A peldanyt maga epiti a registrybol, es lebontja, ha a plugin kikapcsol
// vagy ujratoltodik. A merete a peldany implicit merete; a szulo csak a
// masik tengelyt adja (a savban a magassagot, a beallitasokban a
// szelesseget).
Item {
    id: slot

    property var registry: null
    property string pluginId: ""
    property string kind: "barWidget"
    // Az `api` melletti kezdoertekek (pl. `barScreen`).
    property var properties: ({})
    property var instance: null

    readonly property bool active: registry !== null && pluginId !== "" && registry.isActive(pluginId)

    implicitWidth: instance ? (instance.implicitWidth > 0 ? instance.implicitWidth : instance.width) : 0
    implicitHeight: instance ? (instance.implicitHeight > 0 ? instance.implicitHeight : instance.height) : 0

    function rebuild() {
        if (instance) {
            instance.destroy();
            instance = null;
        }
        if (!active)
            return;
        instance = registry.instantiate(pluginId, kind, slot, properties);
    }

    onActiveChanged: Qt.callLater(rebuild)
    onPluginIdChanged: Qt.callLater(rebuild)
    Component.onCompleted: rebuild()
    Component.onDestruction: if (instance) instance.destroy()

    Connections {
        target: slot.registry

        function onPluginReloaded(id) {
            if (id === slot.pluginId)
                Qt.callLater(slot.rebuild);
        }
    }
}
