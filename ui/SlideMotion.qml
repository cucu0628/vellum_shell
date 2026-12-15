import QtQuick

// A panel nem az elso kepkockaban a leggyorsabb. Rovid gyorsitas
// utan egyenletesen fekez, a vegponton mar nincs sebessege.
NumberAnimation {
    property bool exiting: false

    duration: 185
    easing.type: Easing.BezierSpline
    easing.bezierCurve: exiting
        ? [0.34, 0, 0.66, 0.90, 1, 1]
        : [0.26, 0.12, 0.40, 1, 1, 1]
}
