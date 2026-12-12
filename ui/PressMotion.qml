import QtQuick

// Gyors lenyomas, elengedeskor egyetlen kis visszarugas.
NumberAnimation {
    required property bool pressed

    duration: pressed ? 68 : 150
    easing.type: pressed ? Easing.OutCubic : Easing.OutBack
    easing.overshoot: 1.1
}
