import QtQuick
import qs
import ".."
Column {
    id: root
    property string label
    property string glyph
    property alias target: slider.target
    property alias to: slider.to
    signal moved(real value)
    width: parent.width; spacing: 6
    SLabel { visible: text !== ""; text: root.label }
    PopupSlider { id: slider; glyph: root.glyph; onMoved: root.moved(value) }
}
