import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components

// BluetoothPairingPrompt — shared in-shell confirmation/passkey prompt for
// BlueZ pairing requests. Used by both the Quick tab and the Bluetooth tab.
Rectangle {
    id: root
    required property var host
    readonly property var bluetooth: root.host && root.host.bluetooth ? root.host.bluetooth : null
    readonly property var request: bluetooth ? bluetooth.pairingRequest : null
    readonly property var state: root.host && root.host.state ? root.host.state : null
    visible: request !== null
    Layout.fillWidth: true
    implicitHeight: pairingPrompt.implicitHeight + Theme.Tokens.spacingLg * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.tonalPrimaryContainer
    border.color: Theme.Tokens.tonalPrimary
    border.width: 1
    ColumnLayout {
        id: pairingPrompt
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.Tokens.spacingMd
        spacing: Theme.Tokens.spacingSm
        Text {
            text: "Pair " + (root.request ? root.request.deviceName : "device")
            color: Theme.Tokens.tonalOnPrimaryContainer
            font.pixelSize: Theme.Tokens.typographyBodyMedium
            font.bold: true
            Layout.fillWidth: true
        }
        Text {
            visible: !!root.request && root.request.passkey !== null
            text: root.request && root.request.method === "confirmation"
                ? "Confirm code " + String(root.request.passkey)
                : "Enter the passkey shown by the device"
            color: Theme.Tokens.tonalOnPrimaryContainer
            font.pixelSize: Theme.Tokens.typographyBodySmall
            Layout.fillWidth: true
        }
        Components.TextField {
            visible: !!root.request && (root.request.method === "pin" || root.request.method === "passkey")
            label: "Passkey"
            placeholderText: "Enter passkey"
            text: root.state ? root.state.bluetoothPasskey : ""
            onTextChanged: if (root.state) root.state.bluetoothPasskey = text
            Layout.fillWidth: true
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Components.TextButton {
                text: "Cancel"
                enabled: !!root.state
                onClicked: if (root.state) root.state.cancelBluetoothPairing()
            }
            Components.TextButton {
                text: "Pair"
                enabled: !!root.state
                onClicked: if (root.state) root.state.respondBluetoothPairing(true)
            }
        }
    }
}
