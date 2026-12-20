import QtQuick

// A zarolas "filmkockaja": a 2,39:1-es kep folotti es alatti savok magassaga,
// az oldalmargo es a fenycsik helye. Minden nezet es a hatter ugyanebbol
// szamol, igy az ora, a savok es a csik minden kijelzon egy vonalban vannak.
QtObject {
    property real width: 0
    property real height: 0

    // 1920x1080-on 138 px. Szeles kijelzon is marad egy keskeny sav (ott van
    // az ora), magas kijelzon pedig nem nyeli el a kepet.
    readonly property int matte: Math.round(Math.min(height * 0.16, Math.max(72, (height - width / 2.39) / 2)))
    readonly property int sideMargin: Math.round(Math.max(48, Math.min(96, width * 0.05)))
    // A csik a kep also otodeben: a tema hatterkepein jellemzoen ott fut az ut,
    // a horizont alatt.
    readonly property int lineY: Math.round(matte + (height - 2 * matte) * 0.82)
    readonly property int lineWidth: Math.round(Math.max(0, Math.min(1040, width - 2 * sideMargin)))
    readonly property int flareWidth: Math.round(Math.max(0, width - 2 * sideMargin))
}
