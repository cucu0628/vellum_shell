import QtQuick

// Az ora a filmkocka "feliratakent": kis meretu ido es mellette a datum, az
// also sav kozepvonalan. Nyugalomban a kep aljan all, gepeleskor a becsuszo
// also sav kozepere esik -- a ket helyzet ugyanaz a pont, az ora nem mozdul.
Row {
    id: clock

    required property var lockRoot

    spacing: 24

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: clock.lockRoot.timeText
        color: clock.lockRoot.foreground
        font.family: "OpenMono Kinky"
        font.pixelSize: 26
        font.letterSpacing: 2
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatDate(clock.lockRoot.currentTime, "dddd, d MMMM")
        color: clock.lockRoot.muted
        font.family: "OpenMono Kinky"
        font.pixelSize: 13
    }
}
