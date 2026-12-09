import QtQuick

// Nerd Font ikon OpenMono Nerdben. A font minden ikont egy 0,6 em szeles
// cellaba illeszt: a szeles ikonok a regi negyzetes ikonfontok aranyait
// kapjak, a keskenyek (Bluetooth, lakat, csengo, akkumulator) viszont
// magasabbra nonek a tobbinel. Az `iconSize` a negyzetes ikonfontban megszokott
// meret; a jel tenyleges magassagabol szamolt szorzo tartja az ikonokat egy
// optikai meretben, akkor is, ha egy allapotvaltas mas formaju jelre cserel.
// Nem Nerd betunel (pl. orszagkod) az `iconSize` sima betumeret.
Text {
    id: glyph

    property real iconSize: 14
    readonly property bool nerd: font.family === "OpenMono Nerd"
    // 100 px-es betunel a cella 60 px szeles; ami ennel magasabb, azt
    // visszaskalazzuk a cella magassagara.
    readonly property real fit: probe.tightBoundingRect.height > 60
        ? 60 / probe.tightBoundingRect.height : 1

    font.family: "OpenMono Nerd"
    font.pixelSize: nerd ? Math.max(1, Math.round(iconSize * 5 / 3 * fit)) : iconSize

    TextMetrics {
        id: probe

        font.family: glyph.font.family
        font.pixelSize: 100
        text: glyph.nerd ? glyph.text : ""
    }
}
