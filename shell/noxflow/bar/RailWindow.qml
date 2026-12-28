import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../theme" as Theme
import "../components" as Components
import "." as Local
import "state" as State

// RailWindow — the Caelestia-style vertical left rail bar layout.
//
// The top bar window is owned by TopChrome, so switching to the rail layout
// creates a dedicated left-anchored layer surface instead of trying to rotate
// the existing horizontal strip. Only the primary search path (workspaces,
// privacy, audio, connectivity, notifications, battery) lives here; the
// island clock remains in TopChrome.
PanelWindow {
    id: root

    property var targetScreen: null
    property bool active: false
    property var noxd: null
    property var hyprland: null
    property var audio: null
    property var battery: null
    property var network: null
    property var bluetooth: null
    property var notificationModel: null
    property var aiBridge: null

    readonly property string monitorName: targetScreen && targetScreen.name ? targetScreen.name : ""

    screen: root.targetScreen
    visible: root.active && root.targetScreen !== null
    anchors.left: true
    anchors.top: true
    anchors.bottom: true
    implicitWidth: Theme.Tokens.scaled(64)
    exclusiveZone: root.visible ? implicitWidth : 0
    color: "transparent"
    aboveWindows: true
    mask: Region { item: rail }

    Local.WorkspaceState {
        id: workspaces
        hyprland: root.hyprland
        monitorName: root.monitorName
    }

    Connections {
        target: root.hyprland
        function onWorkspacesChanged() { workspaces.refresh(); }
        function onWindowsChanged() { workspaces.refresh(); }
        function onActiveWorkspaceChanged() { workspaces.confirmPending(); }
        function onFocusedMonitorChanged() { workspaces.refresh(); }
    }
    onMonitorNameChanged: workspaces.refresh()
    Component.onCompleted: workspaces.refresh()

    function openPanel(panel, item, section) {
        if (!shellRoot || !shellRoot.coordinator || !item) return;
        var p = item.mapToItem(null, 0, 0);
        shellRoot.coordinator.toggle(panel, root.monitorName,
            Qt.rect(p.x, p.y, item.width, item.height), section || "");
    }

    function toggleAiBridgePanel(item) {
        var opened = false;
        if (shellRoot && shellRoot.coordinator && item) {
            var p = item.mapToItem(null, 0, 0);
            opened = shellRoot.coordinator.toggle("ai-bridge", root.monitorName,
                Qt.rect(p.x, p.y, item.width, item.height), "");
        }
        if (!opened && shellRoot && typeof shellRoot.toggleAiBridgePanel === "function")
            shellRoot.toggleAiBridgePanel();
    }

    Item {
        id: rail
        anchors.fill: parent
        anchors.topMargin: Theme.Tokens.scaled(4)
        anchors.bottomMargin: Theme.Tokens.scaled(4)

        Components.NoxLiquidGlass {
            id: glass
            anchors.fill: parent
            captureSource: root.targetScreen
            cornerRadius: Theme.Tokens.radiusMd
            tint: Theme.Tokens.surfaceSurfaceContainerLow
            glassAlpha: Theme.Tokens.glassPanelAlpha
            elevationLevel: Theme.Tokens.elevationLow
            screenWidth: root.targetScreen && root.targetScreen.width ? Number(root.targetScreen.width) : 0
            screenHeight: root.targetScreen && root.targetScreen.height ? Number(root.targetScreen.height) : 0
            backdropX: {
                try { return glass.mapToItem(null, 0, 0).x; } catch (error) { return 0; }
            }
            backdropY: {
                try { return glass.mapToItem(null, 0, 0).y; } catch (error) { return 0; }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.Tokens.scaled(6)
            spacing: Theme.Tokens.scaled(4)

            // ── Workspaces ──
            Repeater {
                model: workspaces.entries
                delegate: Local.WorkspacePill {
                    required property string modelData
                    readonly property var info: workspaces.presentation(modelData)
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
                    workspaceName: String(modelData)
                    isActive: info.active
                    isOccupied: info.occupied
                    isUrgent: info.urgent
                    hasActiveWindow: false
                    onActivated: function (name) { workspaces.focus(name); }
                    onCycled: function (direction) { workspaces.cycle(direction); }
                }
            }

            Rectangle {
                visible: specials.entries.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.Tokens.outlineSubtle
            }
            Local.SpecialWorkspacePills {
                id: specials
                Layout.fillWidth: true
                hyprland: root.hyprland
                visible: false
            }

            Item { Layout.fillHeight: true }

            // ── Privacy dot ──
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                visible: root.notificationModel && root.notificationModel.screenCaptureStatusKnown
                    && root.notificationModel.screenCaptureActive
                width: Theme.Tokens.scaled(10)
                height: Theme.Tokens.scaled(10)
                radius: 5
                color: Theme.Tokens.stateWarning
                SequentialAnimation on opacity {
                    loops: Animation.Infinite
                    running: parent.visible
                    NumberAnimation { from: 1.0; to: 0.35; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.35; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
                }
            }

            // ── Connectivity ──
            Local.RailButton {
                Layout.fillWidth: true
                glyph: root.network && root.network.connectivity === "full" ? "\uF1EB" : "\uF071"
                glyphColor: root.network && root.network.connectivity === "full"
                    ? Theme.Tokens.textSecondary : Theme.Tokens.stateWarning
                label: root.network ? root.network.displayState : "Network"
                onClicked: root.openPanel("quick-settings", this, "network")
            }

            // ── Audio / power ──
            Local.RailButton {
                Layout.fillWidth: true
                glyph: root.audio && root.audio.outputMuted ? "\uF026" : "\uF028"
                glyphColor: root.audio && root.audio.outputMuted
                    ? Theme.Tokens.stateWarning : Theme.Tokens.textSecondary
                label: root.audio && root.audio.outputMuted ? "Muted"
                    : "Volume " + (root.audio ? root.audio.outputVolumePercent : 0) + "%"
                onClicked: root.openPanel("quick-settings", this, "audio")
            }
            Local.RailButton {
                Layout.fillWidth: true
                visible: !!(root.battery && root.battery.present)
                glyph: root.battery && root.battery.chargingState === "charging" ? "\uF1E6" : "\uF240"
                glyphColor: root.battery && root.battery.critical
                    ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary
                label: "Battery " + (root.battery && root.battery.percentage !== null
                    ? Math.round(root.battery.percentage) + "%" : "unavailable")
                badge: root.battery && root.battery.percentage !== null
                    ? Math.round(root.battery.percentage) + "%" : ""
                onClicked: root.openPanel("quick-settings", this, "battery")
            }


            // ── AI browser bridge ──
            Local.AiBridgePill {
                id: railAiBridgePill
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
                aiBridge: root.aiBridge
                onActivated: root.toggleAiBridgePanel(railAiBridgePill)
            }
            // ── Notifications ──
            Local.RailButton {
                Layout.fillWidth: true
                glyph: root.notificationModel && root.notificationModel.dnd ? "\uF1F6" : "\uF0F3"
                glyphColor: root.notificationModel && root.notificationModel.dnd
                    ? Theme.Tokens.stateWarning : Theme.Tokens.textSecondary
                label: "Notifications"
                badge: root.notificationModel && root.notificationModel.notifications
                    && !root.notificationModel.privacyRedacted
                    ? String(root.notificationModel.notifications.length) : ""
                onClicked: root.openPanel("notifications", this, "")
            }

            // ── Quick settings ──
            Local.RailButton {
                Layout.fillWidth: true
                glyph: "\uF013"
                label: "Quick settings"
                onClicked: root.openPanel("quick-settings", this, "system")
            }
        }
    }
}
