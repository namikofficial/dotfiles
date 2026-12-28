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
    readonly property bool batteryReady: !!root.battery && root.battery.present
        && root.battery.percentage !== null && root.battery.percentage !== undefined
        && Number.isFinite(Number(root.battery.percentage))
    readonly property int batteryPercent: root.batteryReady
        ? Math.round(Number(root.battery.percentage)) : 0
    readonly property bool batteryCharging: root.batteryReady
        && root.battery.chargingState === "charging"
    readonly property string batteryGlyph: root.batteryPercent >= 85 ? "\uF240"
        : root.batteryPercent >= 60 ? "\uF241"
        : root.batteryPercent >= 35 ? "\uF242"
        : root.batteryPercent >= 15 ? "\uF243" : "\uF244"

    // ── AI browser bridge state (compact icon + count for the 52 px rail) ──
    readonly property bool aiOnline: !!root.aiBridge
        && root.aiBridge.statusAvailable === true
    readonly property bool aiOffline: !root.aiOnline
    readonly property bool aiChromeConnected: !!root.aiBridge
        && root.aiBridge.chromeConnected === true
    readonly property bool aiLocked: root.aiOnline && root.aiBridge.desktopLocked === true
    readonly property int aiAwaiting: root.aiOnline
        ? Number(root.aiBridge.awaitingHuman || 0) : 0
    readonly property int aiActiveCount: root.aiOnline
        ? Number(root.aiBridge.activeAgents || 0) : 0
    readonly property bool aiChromeDisconnected: root.aiOnline && !root.aiLocked
        && !root.aiChromeConnected
    readonly property color aiGlyphColor: root.aiOffline ? Theme.Tokens.textMuted
        : root.aiLocked ? Theme.Tokens.stateDanger
        : (root.aiAwaiting > 0 || root.aiChromeDisconnected)
            ? Theme.Tokens.stateWarning
        : Theme.Tokens.tonalPrimary
    readonly property string aiBadge: {
        if (root.aiOffline) return "";
        if (root.aiLocked) return "!";
        if (root.aiAwaiting > 0) return "!" + root.aiAwaiting;
        if (root.aiChromeDisconnected) return "!";
        return root.aiActiveCount > 0 ? String(root.aiActiveCount) : "";
    }
    readonly property string aiLabel: {
        if (root.aiOffline) return "AI bridge offline — open AI control center";
        if (root.aiLocked) return "Computer-use lock active — AI is driving OS input";
        if (root.aiAwaiting > 0)
            return root.aiAwaiting + " AI agent" + (root.aiAwaiting === 1 ? "" : "s")
                + " awaiting human input";
        if (root.aiChromeDisconnected)
            return "AI bridge online, Chrome disconnected — open AI control center";
        return "AI Ready (" + root.aiActiveCount + ") — open AI control center";
    }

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
        var rect = Qt.rect(p.x, p.y, item.width, item.height);
        if (section) shellRoot.coordinator.open(panel, root.monitorName, rect, section);
        else shellRoot.coordinator.toggle(panel, root.monitorName, rect, "");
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
                visible: root.batteryReady
                glyph: root.batteryCharging ? root.batteryGlyph + " \uF0E7" : root.batteryGlyph
                glyphColor: root.batteryCharging ? Theme.Tokens.stateSuccess
                    : root.battery && root.battery.critical
                    ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary
                label: "Battery " + (root.batteryReady
                    ? root.batteryPercent + "%" : "unavailable")
                badge: root.batteryReady ? root.batteryPercent + "%" : ""
                onClicked: root.openPanel("quick-settings", this, "battery")
            }


            // ── AI browser bridge ──
            Local.RailButton {
                id: railAiBridgePill
                Layout.fillWidth: true
                glyph: "\uF085"
                glyphColor: root.aiGlyphColor
                label: root.aiLabel
                badge: root.aiBadge
                active: root.aiLocked || root.aiAwaiting > 0
                    || (root.aiChromeConnected && root.aiActiveCount > 0)
                onClicked: root.toggleAiBridgePanel(railAiBridgePill)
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
