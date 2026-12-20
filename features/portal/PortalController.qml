import QtQuick

// A backend `portal` topicja: az xdg-desktop-portal kerdesei, amiket a shell
// rajzol. A `request.dialog` mondja meg, melyik ablak kell:
//
//   file        megnyitas, mentes, mappa valasztasa (FileChooserDialog)
//   appChooser  megnyitas alkalmazassal (AppChooserDialog)
//   access      engedelykeres, pl. kamera vagy hatterben futas
//   account     a felhasznalo neve es kepe egy alkalmazasnak
//   launcher    indito (webalkalmazas) telepitese
//   wallpaper   hatterkep elonezete
//
// Az utolso negyet a PortalPromptDialog rajzolja. A backend csak addig kuldi
// ide a kerdest, amig ez a controller feliratkozik; shell nelkul a GTK
// ablakai nyilnak meg. Ugyanez a topic hordozza az alkalmazasok idle-gatlasat
// (pl. videolejatszas): `idleInhibited`.
Item {
    id: portal

    required property var backend

    readonly property var topic: backend && backend.topics.portal ? backend.topics.portal : null
    readonly property var request: topic && topic.request ? topic.request : null
    readonly property int requestId: request ? request.id : 0
    readonly property string dialog: request && request.dialog ? request.dialog : ""
    readonly property bool idleInhibited: topic ? topic.idleInhibited === true : false
    readonly property var inhibitors: topic && topic.inhibitors ? topic.inhibitors : []
    property bool busy: false
    property string error: ""
    // Mentesnel a mar letezo fajlok nevei: a valasz megerositesre var.
    property var conflicts: []

    width: 0
    height: 0
    visible: false

    // A topic minden pushra uj objektumot ad; csak a keres valtasa nullaz.
    onRequestIdChanged: {
        busy = false
        error = ""
        conflicts = []
    }

    // Valasz a nyitott kerdesre; a `fields` a parbeszed sajat mezoi (pl.
    // { choice: "org.gnome.Loupe" } vagy { grant: true, choices: {...} }).
    function respond(fields) {
        if (!request || busy) return
        var id = request.id
        var params = { "id": id }
        for (var key in fields) params[key] = fields[key]
        busy = true
        error = ""
        backend.call("portal", "respond", params, function(data, err) {
            if (portal.requestId !== id) return
            portal.busy = false
            if (err) {
                portal.error = err.message || "The answer could not be sent."
                return
            }
            if (data && data.accepted === false && data.exists) portal.conflicts = data.exists
        })
    }

    // Fajlvalasztas: paths abszolut utvonalak; choices { azonosito: ertek };
    // filter a szuro indexe (-1: nincs).
    function respondFiles(paths, choices, filter, replace) {
        var fields = { "paths": paths, "choices": choices || {}, "replace": replace === true }
        if (filter >= 0) fields.filter = filter
        respond(fields)
    }

    function clearConflicts() {
        conflicts = []
    }

    function cancel() {
        if (!request) return
        backend.call("portal", "cancel", { "id": request.id }, null)
    }

    // Beirt utvonal kiertekelese; callback(result) ahol result { path, exists, dir },
    // vagy null, ha a backend nem valaszolt.
    function resolve(text, base, callback) {
        backend.call("portal", "resolve", { "path": text, "base": base }, function(data, err) {
            callback(err ? null : data)
        })
    }

    Component.onCompleted: if (backend) backend.subscribe("portal")
}
