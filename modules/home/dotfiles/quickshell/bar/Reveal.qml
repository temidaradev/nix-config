import QtQuick
import qs

// One-shot 0 -> 1 progress for opening a panel. Jumps straight to 1 when
// motion is reduced (power saver), so nothing animates there.
QtObject {
    id: root
    property real value: 0
    property int duration: 200
    property NumberAnimation anim: NumberAnimation { target: root; property: "value"; to: 1; duration: root.duration; easing.type: Easing.OutCubic }
    Component.onCompleted: if (Theme.reducedMotion) value = 1; else anim.start()
}
