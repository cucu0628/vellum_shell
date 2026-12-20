pragma ComponentBehavior: Bound

import QtQuick
import "GlyphMetrics.js" as GlyphMetrics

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
    // visszaskalazzuk a cella magassagara. A meres jelenkent egyszer fut le
    // a kozos JS gyorsitotarban, utana a TextMetrics azonnal felszabadul.
    property real fit: lookupFit()
    property bool needsMeasure: nerd && text !== "" && GlyphMetrics.get(text) === undefined

    function lookupFit() {
        if (!nerd || text === "") return 1
        var cached = GlyphMetrics.get(text)
        return cached !== undefined ? cached : 1
    }

    onTextChanged: () => {
        fit = lookupFit()
        needsMeasure = nerd && text !== "" && GlyphMetrics.get(text) === undefined
    }
    onNerdChanged: {
        fit = lookupFit()
        needsMeasure = nerd && text !== "" && GlyphMetrics.get(text) === undefined
    }

    font.family: "OpenMono Nerd"
    font.pixelSize: nerd ? Math.max(1, Math.round(iconSize * 5 / 3 * fit)) : iconSize

    Loader {
        active: glyph.needsMeasure
        sourceComponent: Component {
            TextMetrics {
                font.family: glyph.font.family
                font.pixelSize: 100
                text: glyph.text
                Component.onCompleted: {
                    var h = tightBoundingRect.height
                    var ratio = h > 60 ? 60 / h : 1
                    GlyphMetrics.set(glyph.text, ratio)
                    glyph.fit = ratio
                    Qt.callLater(() => { if (glyph) glyph.needsMeasure = false })
                }
            }
        }
    }
}
