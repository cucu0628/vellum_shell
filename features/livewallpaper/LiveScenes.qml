import QtQuick

// Az elo hatterek listaja. Az `id` egyben a shader neve (shaders/<id>.frag),
// a `name` a valaszto feliratja. A hatterkep-valaszto a kepek ele teszi oket.
// A `music: false` jelenet all: nem kapja a hang-elemzest, igy csak
// temavaltaskor rajzolodik ujra, es miatta nem indul el a cava. A
// `motion: true` jelenet kivalasztaskor egyszer lehullamzik, aztan all;
// alap hatterkent egyaltalan nem mozdul.
QtObject {
    readonly property var scenes: [
        { id: "silk", name: "Silk", music: false, motion: true },
        { id: "horizon", name: "Horizon", music: true },
        { id: "enso", name: "Ensō", music: true }
    ]

    function find(id) {
        for (var i = 0; i < scenes.length; i++) {
            if (scenes[i].id === id) return scenes[i]
        }
        return null
    }

    function reactsToMusic(id) {
        var scene = find(id)
        return scene !== null && scene.music !== false
    }

    function moves(id) {
        var scene = find(id)
        return scene !== null && scene.motion === true
    }
}
