import QtQuick
import qs

// Floating background for one section of the bar.
Rectangle {
    visible: Theme.islands
    y: 4; height: Theme.barHeight - 8; z: -1
    radius: height / 2
    color: Theme.panelBg
    border.width: 1; border.color: Theme.cardBorder
}
