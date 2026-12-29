import QtQuick
import QtQuick.Layouts
import "../theme" as Theme
FocusScope {
    id: root
    required property var network
    required property var bluetooth
    property bool railMode: false
    property bool ho: false
    property bool hovered: ho
    signal openNetwork()
    signal openBluetooth()
    property alias networkActionItem: networkAction
    property alias bluetoothActionItem: bluetoothAction
    readonly property var connectedDevices: bluetooth && bluetooth.connectedDevices ? bluetooth.connectedDevices : []
    readonly property bool vpnActive: network && network.vpn && network.vpn.length > 0
    readonly property string shortSsid: network ? String(network.connectedSsid || "") : ""
    readonly property bool online: network && (network.connectivity === "full" || network.connectivity === "limited")
    readonly property string networkLabel: {
        if (!root.network) return "Network unavailable";
        var state = String(root.network.displayState || "");
        if (state === "") state = root.online ? "Connected to " + (root.shortSsid || "network") : "Network offline";
        return state + (root.vpnActive ? " · VPN active" : "");
    }
    readonly property string networkTooltip: root.networkLabel + " · click for network settings"
    readonly property string bluetoothLabel: {
        if (!root.bluetooth) return "Bluetooth unavailable";
        var state = String(root.bluetooth.displayState || "");
        if (state !== "") return state;
        if (root.connectedDevices.length > 0)
            return "Bluetooth connected to " + String(root.connectedDevices[0].name || root.connectedDevices.length + " devices");
        return "Bluetooth";
    }
    readonly property string bluetoothTooltip: root.bluetoothLabel + " · click for Bluetooth settings"
    implicitWidth: Math.max(Theme.Tokens.scaled(Theme.Tokens.heightChip), values.implicitWidth + Theme.Tokens.scaled(root.railMode ? 8 : 24))
    implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
    Rectangle {
        anchors.fill: parent
        radius: Theme.Tokens.radiusPill
        color: root.railMode ? "transparent"
            : root.hovered ? Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceHighest, 0.78)
            : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.62)
    }
    RowLayout {
        id: values; anchors.centerIn: parent; spacing: Theme.Tokens.scaled(6)
        FocusScope {
            id: networkAction
            activeFocusOnTab: true
            readonly property bool hovered: networkHover.hovered
            implicitWidth: networkValues.implicitWidth + Theme.Tokens.scaled(8)
            implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
            Accessible.role: Accessible.Button
            Accessible.name: root.networkLabel
            Rectangle {
                anchors.fill: parent
                radius: Theme.Tokens.radiusSm
                color: networkAction.activeFocus ? Theme.Tokens.glass(Theme.Tokens.outlineFocus, 0.20)
                    : networkTap.pressed ? Theme.Tokens.surfaceSurfaceHighest
                    : networkHover.hovered ? Theme.Tokens.surfaceSurface2 : "transparent"
                border.color: networkAction.activeFocus ? Theme.Tokens.outlineFocus : "transparent"
                border.width: networkAction.activeFocus ? 2 : 0
            }
            RowLayout {
                id: networkValues
                anchors.centerIn: parent
                spacing: Theme.Tokens.scaled(6)
                Text { text: root.vpnActive ? "\uF023" : root.online ? "\uF1EB" : "\uF071"; color: root.online ? Theme.Tokens.textSecondary : Theme.Tokens.stateWarning; font.family: Theme.Tokens.iconFont; font.pixelSize: Theme.Tokens.iconXs }
                Text { visible: !root.railMode && root.shortSsid !== ""; text: root.shortSsid; color: Theme.Tokens.textSecondary; font.family: Theme.Tokens.typographyFontFamily; font.pixelSize: Theme.Tokens.typographyLabelMedium; elide: Text.ElideRight; Layout.maximumWidth: Theme.Tokens.scaled(132) }
            }
            HoverHandler { id: networkHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: networkTap; onTapped: root.openNetwork() }
            Keys.onReturnPressed: root.openNetwork()
            Keys.onSpacePressed: root.openNetwork()
            Tooltip { target: networkAction; text: root.networkTooltip }
        }
        Rectangle { width: 1; height: Theme.Tokens.scaled(14); color: Theme.Tokens.outlineSubtle }
        FocusScope {
            id: bluetoothAction
            activeFocusOnTab: true
            readonly property bool hovered: bluetoothHover.hovered
            implicitWidth: bluetoothValues.implicitWidth + Theme.Tokens.scaled(8)
            implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
            Accessible.role: Accessible.Button
            Accessible.name: root.bluetoothLabel
            Rectangle {
                anchors.fill: parent
                radius: Theme.Tokens.radiusSm
                color: bluetoothAction.activeFocus ? Theme.Tokens.glass(Theme.Tokens.outlineFocus, 0.20)
                    : bluetoothTap.pressed ? Theme.Tokens.surfaceSurfaceHighest
                    : bluetoothHover.hovered ? Theme.Tokens.surfaceSurface2 : "transparent"
                border.color: bluetoothAction.activeFocus ? Theme.Tokens.outlineFocus : "transparent"
                border.width: bluetoothAction.activeFocus ? 2 : 0
            }
            RowLayout {
                id: bluetoothValues
                anchors.centerIn: parent
                spacing: Theme.Tokens.scaled(6)
                Text { text: "\uF294"; color: root.connectedDevices.length > 0 ? Theme.Tokens.tonalSecondary : Theme.Tokens.textMuted; font.family: Theme.Tokens.iconFont; font.pixelSize: Theme.Tokens.iconXs }
                Text { visible: !root.railMode && root.connectedDevices.length > 0; text: root.connectedDevices.length === 1 ? String(root.connectedDevices[0].name || "Device") : String(root.connectedDevices.length); color: Theme.Tokens.textSecondary; font.family: Theme.Tokens.typographyFontFamily; font.pixelSize: Theme.Tokens.typographyLabelSmall; elide: Text.ElideRight; Layout.maximumWidth: Theme.Tokens.scaled(72) }
            }
            HoverHandler { id: bluetoothHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: bluetoothTap; onTapped: root.openBluetooth() }
            Keys.onReturnPressed: root.openBluetooth()
            Keys.onSpacePressed: root.openBluetooth()
            Tooltip { target: bluetoothAction; text: root.bluetoothTooltip }
        }
    }
    HoverHandler { onHoveredChanged: root.ho = hovered }
}
