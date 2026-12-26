import QtQuick
import qs
import qs.services
import "sidebar" as Extra

// Password for a Wi-Fi network NetworkManager has no secret for.
BarPopup {
    id: pop
    visible: Network.askFor !== ""
    wantsKeyboard: true
    panelWidth: 340
    anchorX: width / 2
    onDismissed: Network.askFor = ""
    Component.onCompleted: field.forceActiveFocus()
    function join() { if (field.text.length >= 8 && !Network.joining) Network.connect(Network.askFor, field.text) }

    PopupTitle { glyph: "󰤨"; text: Network.askFor; sub: Network.joining ? "Joining…" : Network.joinError || "Enter the password" }
    Extra.SField {
        id: field
        echoMode: show.on ? TextInput.Normal : TextInput.Password
        placeholderText: "Password"; enabled: !Network.joining
        onAccepted: pop.join()
        Keys.onEscapePressed: Network.askFor = ""
    }
    PopupToggle { id: show; label: "Show password"; onToggled: v => on = v }
    Row {
        spacing: 6
        PopupButton { label: "Join"; on: field.text.length >= 8; onClicked: pop.join() }
        PopupButton { label: "Cancel"; onClicked: Network.askFor = "" }
    }
}
