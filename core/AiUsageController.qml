import QtQuick

// AI-elofizetesek hasznalata a Rust backend `ai` topicjabol.
//
// A szolgaltatok katalogusa, a valasztas, a sajat parancsok es a lekerdezes
// mind a daemonban el (backend/src/modules/ai.rs); ez a fajl binding, plusz a
// hivasok. Daemon nelkul minden ures, a panel ezt egy mondattal jelzi.
Item {
    id: ai

    required property var backend
    property bool active: false

    readonly property var topic: backend && backend.topics.ai ? backend.topics.ai : ({})

    readonly property bool available: backend ? backend.connected : false
    readonly property bool refreshing: topic.refreshing === true
    // A panelen latszo szolgaltatok, hasznalati adatokkal.
    readonly property var shown: topic.shown || []
    // A Settings oldal listai: { id, name, requirement, enabled, status } es
    // { id, name, command, enabled, status }.
    readonly property var builtins: topic.builtins || []
    readonly property var custom: topic.custom || []

    // Egy parancs sajat hibaja (pl. ures nev).
    property string callError: ""

    width: 0
    height: 0
    visible: false

    function refresh() {
        if (backend) backend.call("ai", "refresh", {})
    }

    function setEnabled(id, enabled) {
        if (backend) backend.call("ai", "setEnabled", { "id": id, "enabled": enabled })
    }

    // A callback igy hivodik: done(ok).
    function saveCustom(id, name, command, done) {
        if (!backend) return
        callError = ""
        var params = { "name": name, "command": command }
        if (id !== "") params.id = id
        backend.call("ai", id !== "" ? "updateCustom" : "addCustom", params, function(data, error) {
            if (error) ai.callError = error.message
            if (done) done(!error)
        })
    }

    function removeCustom(id) {
        if (backend) backend.call("ai", "removeCustom", { "id": id })
    }

    property bool _subscribed: false

    function syncSubscription() {
        if (!backend) return
        if (active && !_subscribed) {
            _subscribed = true
            backend.subscribe("ai")
        } else if (!active && _subscribed) {
            _subscribed = false
            backend.unsubscribe("ai")
        }
    }

    // Lazy topic: a daemon csak akkor kerdezi a szolgaltatokat, ha valaki nezi.
    onActiveChanged: syncSubscription()
    Component.onCompleted: syncSubscription()
    Component.onDestruction: {
        if (backend && _subscribed) {
            _subscribed = false
            backend.unsubscribe("ai")
        }
    }
}
