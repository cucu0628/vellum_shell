import QtQuick
import QtQuick.Shapes

// Kezzel huzott ecsetvonas: egy oda-vissza hullamzo, ket menetes vonal a
// kijelolt nezet neve alatt.
Shape {
    id: stroke

    property color color: "#b7372f"

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeColor: stroke.color
        strokeWidth: 3
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        startX: 2
        startY: stroke.height * 0.55
        PathCubic {
            x: stroke.width - 2
            y: stroke.height * 0.35
            control1X: stroke.width * 0.3
            control1Y: stroke.height * 0.1
            control2X: stroke.width * 0.65
            control2Y: stroke.height * 0.85
        }
    }

    ShapePath {
        strokeColor: stroke.color
        strokeWidth: 2
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        startX: stroke.width - 6
        startY: stroke.height * 0.45
        PathCubic {
            x: 10
            y: stroke.height * 0.8
            control1X: stroke.width * 0.62
            control1Y: stroke.height * 1.05
            control2X: stroke.width * 0.32
            control2Y: stroke.height * 0.4
        }
    }
}
