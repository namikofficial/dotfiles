import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components

// Bluetooth — adapter power and device management.
//
// Extracted from ControlCentre.qml, which was 1531 lines and mixed this tab
// with the host, the other six tabs, the tab bar and the Wi-Fi connect flow.
// The tab reaches the host through `host` instead of a dozen individually
// forwarded properties, so a new host property is reachable from here
// without touching this component.

Flickable {
    id: tabRoot

    // The owning ControlCentre. Every model and action used below lives
    // there; see the file header.
    required property var host
    anchors.fill: parent
    contentWidth: width
    contentHeight: bluetoothContent.height + Theme.Tokens.spacingLg
    visible: host.state.activeTab === 3
    interactive: contentHeight > height
    ColumnLayout {
        id: bluetoothContent
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Theme.Tokens.spacingMd

        RowLayout {
            Layout.fillWidth: true
            Text { text: "Bluetooth"; color: Theme.Tokens.textSecondary; font.pixelSize: Theme.Tokens.typographyLabelLarge }
            Item { Layout.fillWidth: true }
            Components.Toggle {
                accessibleName: "Bluetooth"
                enabled: host.bluetooth.adapterPresent
                checked: host.bluetooth.powered
                onToggled: function(value) {
                    if (host.noxd.connected) {
                        host.noxd.runAction({ bluetooth_set_powered: { powered: value } });
                        host.state.markAction("bluetooth", value ? "Turning Bluetooth on…" : "Turning Bluetooth off…");
                    }
                }
            }
        }
        Components.IconButton {
            iconText: host.bluetooth.discovering ? "\uF021" : "\uF002"
            accessibleName: "Discover devices"
            enabled: host.bluetooth.powered
            onClicked: { if (host.noxd.connected) host.noxd.runAction({ bluetooth_set_discovering: { discovering: !host.bluetooth.discovering } }) }
        }
        Text {
            visible: host.bluetooth.discovering
            text: "Discovering nearby devices…"
            color: Theme.Tokens.tonalPrimary
            font.pixelSize: Theme.Tokens.typographyBodySmall
        }
        BluetoothPairingPrompt {
            host: tabRoot.host
            Layout.fillWidth: true
        }

        Components.Divider { Layout.fillWidth: true }
        Text { text: "Devices"; color: Theme.Tokens.textSecondary; font.pixelSize: Theme.Tokens.typographyLabelLarge }
        Repeater {
            model: host.bluetooth.devices
            delegate: Rectangle {
                required property var modelData
                width: parent ? parent.width : 100
                height: Theme.Tokens.scaled(Theme.Tokens.heightChip)
                radius: Theme.Tokens.radiusSm
                color: modelData.connected ? Theme.Tokens.tonalPrimaryContainer : Theme.Tokens.surfaceSurfaceContainer
                border.color: modelData.connected ? Theme.Tokens.tonalPrimary : "transparent"
                border.width: modelData.connected ? 1 : 0
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.Tokens.spacingSm
                    Text {
                        text: modelData.device_type === "audio" ? "\uF025" : "\uF294"
                        color: modelData.connected ? Theme.Tokens.tonalPrimary : Theme.Tokens.textMuted
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.iconSm
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 0
                        Text { text: modelData.name || "Unknown"; color: Theme.Tokens.textPrimary; font.pixelSize: Theme.Tokens.typographyBodySmall; elide: Text.ElideRight }
                        Text {
                            text: (modelData.connected ? "Connected"
                                : modelData.paired ? "Paired" : "")
                                + (modelData.battery !== undefined && modelData.battery !== null
                                    ? " · \uF240 " + Math.round(modelData.battery) + "%" : "")
                            color: modelData.connected ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                    }
                    Components.TextButton {
                        text: modelData.connected ? "Disconnect" : modelData.paired ? "Connect" : "Pair"
                        enabled: host.noxd.connected
                        onClicked: {
                            if (modelData.connected) {
                                host.noxd.runAction({ bluetooth_disconnect: { device_id: modelData.id || "" } }, null, function(code, message) {
                                    host.bluetooth.pairingError = "Disconnect failed: " + (message || code || "daemon rejected the request");
                                    host.state.markAction("bluetooth", "Disconnect failed");
                                });
                                host.state.markAction("bluetooth", "Disconnecting…");
                            } else if (modelData.paired) {
                                host.noxd.runAction({ bluetooth_connect: { device_id: modelData.id || "" } }, null, function(code, message) {
                                    host.bluetooth.pairingError = "Connect failed: " + (message || code || "daemon rejected the request");
                                    host.state.markAction("bluetooth", "Connect failed");
                                });
                                host.state.markAction("bluetooth", "Connecting…");
                            } else {
                                host.state.pairBluetooth(modelData.id || "");
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: host.bluetooth.pairingError !== ""
            text: host.bluetooth.pairingError
            color: Theme.Tokens.stateDanger
            font.pixelSize: Theme.Tokens.typographyBodySmall
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
    }
}
