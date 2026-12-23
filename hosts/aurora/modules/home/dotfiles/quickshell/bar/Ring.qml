import QtQuick
import QtQuick.Shapes
import qs

// Activity-style ring with an icon inside and a reading below.
Column {
    id: ring
    property real value: 0          // 0..100
    property string glyph
    property string label
    property string text: Math.round(value) + "%"
    property color tint: Theme.accent
    property real size: 58
    spacing: 5
    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        width: ring.size; height: ring.size
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Qt.rgba(ring.tint.r, ring.tint.g, ring.tint.b, 0.22); strokeWidth: 7; fillColor: "transparent"
                PathAngleArc { centerX: ring.size / 2; centerY: ring.size / 2; radiusX: ring.size / 2 - 4; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: ring.tint; strokeWidth: 7; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: ring.size / 2; centerY: ring.size / 2; radiusX: ring.size / 2 - 4; radiusY: radiusX
                    startAngle: -90; sweepAngle: Math.max(0.5, Math.min(100, ring.value) * 3.6)
                    Behavior on sweepAngle { enabled: !Theme.reducedMotion; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                }
            }
        }
        Text { anchors.centerIn: parent; text: ring.glyph; color: ring.tint; font.family: Theme.iconFont; font.pointSize: 14 }
    }
    Text { anchors.horizontalCenter: parent.horizontalCenter; text: ring.text; color: Theme.fg; font.family: Theme.font; font.bold: true; font.pointSize: Theme.smallSize }
    Text { anchors.horizontalCenter: parent.horizontalCenter; text: ring.label; color: Theme.fgDim; font.family: Theme.font; font.pointSize: Theme.smallSize - 2 }
}
