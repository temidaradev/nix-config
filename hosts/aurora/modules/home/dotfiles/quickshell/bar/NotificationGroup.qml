import QtQuick
import qs
import qs.services

// Notifications of one app: the newest on top, the rest behind a count.
Column {
    id: g
    required property var group             // { app, items: newest first }
    property bool open: false
    readonly property int more: group.items.length - 1
    spacing: 6
    Repeater {
        model: g.open ? g.group.items : g.group.items.slice(0, 1)
        Swipeable {
            id: sw
            required property var modelData
            width: g.width
            onSwiped: g.open ? Notifs.dismiss(sw.modelData) : g.group.items.slice().forEach(n => Notifs.dismiss(n))
            NotificationCard {
                width: sw.width; n: sw.modelData; compact: !g.open
                onClicked: Notifs.activate(n)
                onClosed: Notifs.dismiss(n)
            }
        }
    }
    PopupButton {
        visible: g.more > 0
        label: g.open ? "Show less" : g.more + " more from " + (g.group.app || "this app")
        onClicked: g.open = !g.open
    }
}
