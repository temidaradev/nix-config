import QtQuick
import QtQuick.Shapes
import qs

Item {
    id: ring
    property int pct: 0
    property bool charging: false
    property color ringColor: pct <= 20 ? "#ff453a" : "#30d158"
    property real strokeW: 2.6
    readonly property real clamped: Math.max(0, Math.min(100, pct))
    width: 22; height: 22

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "#2c2c2e"
            strokeWidth: ring.strokeW
            fillColor: "transparent"
            PathAngleArc {
                centerX: ring.width / 2; centerY: ring.height / 2
                radiusX: Math.min(ring.width, ring.height) / 2 - ring.strokeW
                radiusY: radiusX
                startAngle: 0; sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: ring.ringColor
            strokeWidth: ring.strokeW
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: ring.width / 2; centerY: ring.height / 2
                radiusX: Math.min(ring.width, ring.height) / 2 - ring.strokeW
                radiusY: radiusX
                startAngle: -90
                sweepAngle: ring.clamped * 3.6
                Behavior on sweepAngle { enabled: !Theme.reducedMotion; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            }
        }
    }
    Text {
        visible: ring.charging
        anchors.centerIn: parent
        text: "󰂄"
        color: ring.ringColor
        font.family: Theme.font
        font.pixelSize: Math.round(ring.width * 0.48)
    }
}
