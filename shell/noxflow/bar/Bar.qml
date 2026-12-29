import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../components" as Components
import "../theme" as Theme
import "WorkspaceModel.js" as WorkspaceModel
import "." as Local
import "state" as State

// bar/Bar.qml — NoxFlow top bar. Layout only.
//
// Decision 6 sets the final arrangement:
//   Left:   workspaces, health capsule
//   Centre: the island (owned by TopChrome), which keeps the clock
//   Right:  tray, connectivity, audio/power, mic, notifications, updates
//
// The sync pill and the duplicate left-hand update slot were removed in phase 2.
// Workspace derivation lives in WorkspaceState.qml / WorkspaceModel.js, panel
// registration scheduling lives in MorphTriggers.qml, and every pill's
// appearance lives in a pill component. What remains here is where things sit
// and what they do.



Item {
    id: root

    // ── Inputs ──
    property var screen
    required property var noxd
    required property var hyprland
    required property var audio
    required property var battery
    required property var network
    required property var bluetooth
    required property var media
    required property var notificationModel
    required property var systemModel
    required property var syncthing
    required property var updates
    required property var aiBridge
    property var islandHost: null

    // ── Derived ──
    readonly property string monitorName: screen && screen.name ? screen.name : ""
    property string updateLaunchState: "idle"
    property string updateLaunchMessage: ""
    readonly property bool providerDegraded: hasDegradedProvider()
    readonly property bool urgent: workspaces.urgentCount > 0
    readonly property bool primaryScreen: !root.screen || !Quickshell.screens
        || Quickshell.screens.length === 0
        || root.screen.name === Quickshell.screens[0].name
    readonly property bool fullscreenActive: !!(root.hyprland && root.hyprland.data
        && root.hyprland.data.fullscreen === true)
    // Maximized windows (Hyprland fullscreen mode 1) still display the bar,
    // so never hide the right-side pills just because a window is maximized.
    // Only explicit Flow State enables minimalMode.
    readonly property bool minimalMode: State.ShellMode.flowActive
    readonly property string barLayout: State.ShellMode.barLayout
    readonly property string activeSpecialName: {
        var ws = root.hyprland ? root.hyprland.activeWorkspace : null;
        if (!ws) return "";
        if (typeof ws === "object") return String(ws.name !== undefined && ws.name !== null ? ws.name : ws.id || "");
        return String(ws);
    }

    Local.WorkspaceState {
        id: workspaces
        hyprland: root.hyprland
        monitorName: root.monitorName
    }

    // ── Layout ──
    readonly property int outerMargin: Theme.Tokens.scaled(
        root.barLayout === "rail" ? 0 : root.barLayout === "edge" ? Theme.Tokens.spacingXs : Theme.Tokens.spacingMd)
    readonly property int groupGap: Theme.Tokens.scaled(
        root.barLayout === "edge" ? Theme.Tokens.spacingSm : Theme.Tokens.spacingMd)

    // ── Geometry ──
    function chipRect(item) {
        if (!item || !item.visible) return Qt.rect(0, 0, 0, 0);
        var p = item.mapToItem(null, 0, 0);
        return Qt.rect(p.x, p.y, item.width, item.height);
    }
    function islandGeometry() {
        if (!islandHost || typeof islandHost.islandGeometry !== "function") return Qt.rect(0, 0, 0, 0);
        return islandHost.islandGeometry();
    }

    Local.MorphTriggers {
        id: morph
        registry: shellRoot.triggerRegistry
        bindings: root.triggerBindings
    }

    function triggerBindings() {
        var radius = Theme.Tokens.radiusPill;
        return [
            { panel: "calendar",       monitor: root.monitorName, geometry: root.islandGeometry(), cornerRadius: radius },
            { panel: "media",          monitor: root.monitorName, geometry: root.islandGeometry(), cornerRadius: radius },
            { panel: "notifications", monitor: root.monitorName, geometry: root.chipRect(notificationPill), cornerRadius: radius },
            { panel: "ai-bridge",     monitor: root.monitorName, geometry: root.chipRect(aiBridgePill), cornerRadius: radius },
            // One quick-settings trigger entry per panel target: the default
            // one (the audio/power capsule is the canonical anchor) plus the
            // explicit deep-link trigger ids used by panel morphs. The
            // duplicate audio-entry that used to register the same rect twice
            // under "quick-settings" and "volume" was removed.
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(audioPowerCapsule.audioActionItem), cornerRadius: radius },
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(connectivityCapsule.networkActionItem), cornerRadius: radius, triggerId: "network" },
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(connectivityCapsule.bluetoothActionItem), cornerRadius: radius, triggerId: "bluetooth" },
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(audioPowerCapsule.powerActionItem), cornerRadius: radius, triggerId: "battery" },
            // Island source-kind triggers (used for click-away and morph
            // origins). Without these a pinned dashboard's click-away test
            // had no rect to compare against its own chip.
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(cluster), cornerRadius: radius, triggerId: "workspace" },
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(healthCapsule), cornerRadius: radius, triggerId: "health" },
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(connectivityCapsule), cornerRadius: radius, triggerId: "connectivity" },
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(audioPowerCapsule), cornerRadius: radius, triggerId: "audio-power" },
            { panel: "notifications", monitor: root.monitorName, geometry: root.chipRect(notificationPill), cornerRadius: radius, triggerId: "notification-preview" },
            { panel: "updates", monitor: root.monitorName, geometry: root.chipRect(updatePill), cornerRadius: radius, triggerId: "updates" },
            { panel: "quick-settings", monitor: root.monitorName, geometry: root.chipRect(providerHealthDot), cornerRadius: radius, triggerId: "provider-health" }
        ];
    }

    // ── Flow State (Super+Shift+F) ──
    // Focus profile + DND + ultra-minimal dimmed bar + optional Grayscale
    // Focus shader + Island Pomodoro timer, restoring the previous state on
    // exit. Only the primary monitor's bar performs the side effects.
    function applyFlowEnter(recordPrevious) {
        if (!root.primaryScreen) return;
        if (recordPrevious) {
            State.ShellMode.flowPrevDnd = root.notificationModel ? !!root.notificationModel.dnd : false;
            State.ShellMode.flowPrevProfile = String(Theme.Tokens.currentProfile);
            State.ShellMode.flowPrevShader = String(State.ShellMode.activeShader);
            State.ShellMode.save();
        }
        if (root.notificationModel) root.notificationModel.setDnd(true);
        if (!(Theme.Tokens.runtimeThemeActive && Theme.Tokens.lockedPalette))
            Theme.Tokens.applyProfile("material-focus");
        if (State.ShellMode.flowShaderEnabled && State.ShellMode.activeShader === "")
            State.ShellMode.restoreShader("grayscale-focus");
        if (root.islandHost && typeof root.islandHost.startTimer === "function"
                && State.ShellMode.pomodoroMinutes > 0)
            root.islandHost.startTimer(State.ShellMode.pomodoroMinutes * 60);
    }
    function applyFlowExit() {
        if (!root.primaryScreen) return;
        if (root.notificationModel) root.notificationModel.setDnd(!!State.ShellMode.flowPrevDnd);
        if (State.ShellMode.flowPrevProfile !== ""
                && !(Theme.Tokens.runtimeThemeActive && Theme.Tokens.lockedPalette))
            Theme.Tokens.applyProfile(State.ShellMode.flowPrevProfile);
        if (State.ShellMode.flowShaderEnabled) {
            if (State.ShellMode.activeShader === "grayscale-focus"
                    || State.ShellMode.flowPrevShader !== State.ShellMode.activeShader)
                State.ShellMode.restoreShader(State.ShellMode.flowPrevShader || "");
        }
        if (root.islandHost && typeof root.islandHost.stopIslandTimer === "function")
            root.islandHost.stopIslandTimer();
    }
    Connections {
        target: State.ShellMode
        function onFlowActiveChanged() {
            if (State.ShellMode.flowActive) root.applyFlowEnter(true);
            else root.applyFlowExit();
        }
    }

    // Re-measure when anything that changes a capsule's width changes.
    onWidthChanged: morph.requestRegistration()
    onMonitorNameChanged: if (morph) morph.requestRegistration()
    onVisibleChanged: if (visible) morph.registerAll()
    onBarLayoutChanged: if (morph) morph.requestRegistration()
    Component.onCompleted: {
        workspaces.refresh();
        morph.requestRegistration();
        Qt.callLater(function() {
            if (State.ShellMode.flowActive) root.applyFlowEnter(false);
        });
    }

    // Auto-DND while fullscreen or screen-sharing (primary monitor only).
    Local.AutoDnd {
        hyprland: root.hyprland
        notificationModel: root.notificationModel
        screen: root.screen
        primary: root.primaryScreen
    }

    Connections {
        target: root.hyprland
        function onWorkspacesChanged() { workspaces.refresh(); morph.requestRegistration(); }
        function onWindowsChanged() { workspaces.refresh(); morph.requestRegistration(); }
        function onActiveWorkspaceChanged() { workspaces.confirmPending(); morph.requestRegistration(); }
        function onFocusedMonitorChanged() { workspaces.refresh(); morph.requestRegistration(); }
        function onMonitorsChanged() { workspaces.refresh(); morph.requestRegistration(); }
    }
    Connections {
        target: root.audio
        function onOutputVolumeChanged() { morph.requestRegistration() }
        function onHasSyncedChanged() { morph.requestRegistration() }
    }
    Connections {
        target: root.updates
        function onCountChanged() { morph.requestRegistration() }
        function onCheckedChanged() { morph.requestRegistration() }
    }
    Connections {
        target: root.media
        function onStatusChanged() { morph.requestRegistration() }
    }

    function hasDegradedProvider() {
        var health = noxd.providerHealth || {};
        for (var provider in health) if (health[provider] === "degraded") return true;
        return false;
    }

    // ── Update launcher ──
    property Components.Command updateProcess: Components.Command {
        label: "Update terminal"
        onExited: function(code) {
            // stdout and stderr are the same "did it open" channel here, so the
            // message is whichever one actually produced output.
            root.updateLaunchMessage = root.updateProcess.output.trim()
                || root.updateProcess.errorOutput.trim();
            root.updateLaunchState = code === 0 ? "opened" : "failed";
            if (code !== 0 && root.updateLaunchMessage === "")
                root.updateLaunchMessage = "Update terminal failed to open";
            updateStateTimer.restart();
        }
    }
    Timer {
        id: updateStateTimer
        interval: 3500
        onTriggered: { root.updateLaunchState = "idle"; root.updateLaunchMessage = ""; }
    }

    function runSystemUpdate() {
        if (updateProcess.running) return;
        updateLaunchState = "opening";
        updateLaunchMessage = "Opening update terminal…";
        updateProcess.command = ["sh", "-lc", "exec \"$HOME/.config/hypr/scripts/system-update.sh\""];
        updateProcess.running = true;
    }

    // ── Panel toggles ──
    function toggleCalendar() { shellRoot.coordinator.toggle("calendar", monitorName, islandGeometry()); }
    function toggleNotifications() { shellRoot.coordinator.toggle("notifications", monitorName, chipRect(notificationPill)); }
    function toggleAiBridgePanel() {
        var opened = false;
        if (shellRoot && shellRoot.coordinator) {
            opened = shellRoot.coordinator.toggle("ai-bridge", monitorName, chipRect(aiBridgePill));
        }
        if (!opened && shellRoot && typeof shellRoot.toggleAiBridgePanel === "function")
            shellRoot.toggleAiBridgePanel();
    }
    function openAiBridgePanel() {
        if (shellRoot && shellRoot.coordinator)
            return shellRoot.coordinator.open("ai-bridge", monitorName, chipRect(aiBridgePill));
        return false;
    }
    function toggleMedia() { shellRoot.coordinator.toggle("media", monitorName, islandGeometry()); }
    function toggleQuickSettings(sourceItem, section) {
        shellRoot.coordinator.open("quick-settings", monitorName,
                                   chipRect(sourceItem || rightZone), section || "");
    }

    // ── Daemon actions ──
    function toggleMute() { noxd.runAction({ audio_toggle_mute: { target: "output" } }); }
    function adjustVolume(delta) { noxd.runAction({ audio_adjust_volume: { target: "output", delta: delta } }); }

    // ── Island hover bridge ──
    function islandHover(kind, hovered, source) {
        if (islandHost && typeof islandHost.sourceHoverChanged === "function")
            islandHost.sourceHoverChanged(kind, hovered, source);
    }

    // Edge-to-edge sleek mode: one full-width glass slab behind the top bar.
    Components.NoxLiquidGlass {
        id: edgeGlass
        anchors.fill: parent
        visible: root.barLayout === "edge"
        captureSource: root.screen
        cornerRadius: 0
        tint: Theme.Tokens.surfaceSurfaceContainerLow
        glassAlpha: Theme.Tokens.glassPanelAlpha
        elevationLevel: Theme.Tokens.elevationLow
        screenWidth: root.screen && root.screen.width ? Number(root.screen.width) : 0
        screenHeight: root.screen && root.screen.height ? Number(root.screen.height) : 0
        backdropX: {
            try { return edgeGlass.mapToItem(null, 0, 0).x; } catch (error) { return 0; }
        }
        backdropY: {
            try { return edgeGlass.mapToItem(null, 0, 0).y; } catch (error) { return 0; }
        }
    }

    // Vertical left rail layout is a separate left-anchored layer surface.
    Local.RailWindow {
        targetScreen: root.screen
        active: root.barLayout === "rail"
        noxd: root.noxd
        hyprland: root.hyprland
        audio: root.audio
        battery: root.battery
        network: root.network
        bluetooth: root.bluetooth
        notificationModel: root.notificationModel
        aiBridge: root.aiBridge
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.outerMargin
        anchors.rightMargin: root.outerMargin
        spacing: root.groupGap
        visible: root.barLayout !== "rail"
        opacity: root.minimalMode ? 0.55 : 1.0
        Behavior on opacity { NumberAnimation { duration: Theme.Tokens.durationShort; easing.type: Easing.OutCubic } }

        // ── LEFT ──
        RowLayout {
            id: leftZone
            Layout.alignment: Qt.AlignVCenter | Qt.AlignLeft
            spacing: root.groupGap

            Local.WorkspaceCluster {
                id: cluster
                entries: workspaces.entries
                presentation: function (name) { return workspaces.presentation(name); }
                monitorName: root.monitorName
                hyprland: root.hyprland
                screen: root.screen
                activeWorkspace: workspaces.activeWorkspace
                onActivated: function (name) { workspaces.focus(name); }
                onCycled: function (direction) { workspaces.cycle(direction); }
                onHovered: function (name, hovered, pill) { root.islandHover("workspace", hovered, pill); }
            }

            Local.SpecialWorkspacePills {
                id: specials
                hyprland: root.hyprland
                activeSpecial: root.activeSpecialName
                Layout.alignment: Qt.AlignVCenter
                visible: !root.minimalMode && specials.entries.length > 0
            }

            Components.HealthCapsule {
                id: healthCapsule
                systemModel: root.systemModel
                Layout.alignment: Qt.AlignVCenter
                visible: !root.minimalMode
                onOpenSystem: root.toggleQuickSettings(healthCapsule, "system")
                onHoveredChanged: function (hovered) {
                    root.islandHover("health", hovered, healthCapsule);
                }
            }
        }

        // Centre spacer — the island owns the middle of the screen.
        Item { Layout.fillWidth: true; Layout.minimumWidth: Theme.Tokens.scaled(20) }

        // ── RIGHT ──
        Item {
            id: rightZone
            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
            readonly property int railInset: Theme.Tokens.scaled(6)
            implicitWidth: statusItems.implicitWidth + railInset * 2
            implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
            // Layout assigns this position after construction and whenever the
            // status group changes width. Register only after that placement.
            onXChanged: morph.requestRegistration()
            onWidthChanged: morph.requestRegistration()

            // Right rail surface uses the shared Liquid Glass primitive so the
            // bar follows the same Liquid/Frosted/Solid mode as the island.
            Components.NoxLiquidGlass {
                id: railGlass
                anchors.fill: parent
                visible: !root.minimalMode && root.barLayout !== "edge"
                captureSource: root.screen
                cornerRadius: Theme.Tokens.radiusMd
                tint: Theme.Tokens.surfaceSurfaceContainerLow
                glassAlpha: Theme.Tokens.glassPanelAlpha
                elevationLevel: Theme.Tokens.elevationLow
                screenWidth: root.screen && root.screen.width ? Number(root.screen.width) : 0
                screenHeight: root.screen && root.screen.height ? Number(root.screen.height) : 0
                backdropX: {
                    try { return railGlass.mapToItem(null, 0, 0).x; } catch (error) { return 0; }
                }
                backdropY: {
                    try { return railGlass.mapToItem(null, 0, 0).y; } catch (error) { return 0; }
                }
            }

            RowLayout {
                id: statusItems
                anchors.fill: parent
                anchors.leftMargin: rightZone.railInset
                anchors.rightMargin: rightZone.railInset
                spacing: Theme.Tokens.scaled(4)

                Local.TrayCapsule {
                    id: tray
                    Layout.alignment: Qt.AlignVCenter
                    visible: !root.minimalMode
                }

                Rectangle {
                    visible: tray.implicitWidth > 0 && !root.minimalMode
                    Layout.alignment: Qt.AlignVCenter
                    width: 1
                    height: Theme.Tokens.scaled(16)
                    color: Theme.Tokens.outlineSubtle
                }

                Components.ConnectivityCapsule {
                    id: connectivityCapsule
                    network: root.network
                    bluetooth: root.bluetooth
                    railMode: true
                    visible: !root.minimalMode
                    Layout.alignment: Qt.AlignVCenter
                    onOpenNetwork: root.toggleQuickSettings(connectivityCapsule.networkActionItem, "network")
                    onOpenBluetooth: root.toggleQuickSettings(connectivityCapsule.bluetoothActionItem, "bluetooth")
                    onHoveredChanged: function (hovered) {
                        root.islandHover("connectivity", hovered, connectivityCapsule);
                    }
                }

                Rectangle {
                    visible: !root.minimalMode
                    Layout.alignment: Qt.AlignVCenter
                    width: 1
                    height: Theme.Tokens.scaled(16)
                    color: Theme.Tokens.outlineSubtle
                }

                Local.ContextPill {
                    id: contextPill
                    battery: root.battery
                    systemModel: root.systemModel
                    railMode: true
                    suppressed: root.minimalMode
                    Layout.alignment: Qt.AlignVCenter
                    onOpenBattery: root.toggleQuickSettings(contextPill, "battery")
                }

                Components.AudioPowerCapsule {
                    id: audioPowerCapsule
                    audio: root.audio
                    battery: root.battery
                    railMode: true
                    visible: !root.minimalMode
                    Layout.alignment: Qt.AlignVCenter
                    onToggleMute: root.toggleMute()
                    onAdjustVolume: function (delta) { root.adjustVolume(delta); }
                    onOpenPower: root.toggleQuickSettings(audioPowerCapsule.powerActionItem, "battery")
                    onHoveredChanged: function (hovered) {
                        root.islandHover("audio-power", hovered, audioPowerCapsule);
                    }
                }

                Rectangle {
                    visible: !root.minimalMode
                    Layout.alignment: Qt.AlignVCenter
                    width: 1
                    height: Theme.Tokens.scaled(16)
                    color: Theme.Tokens.outlineSubtle
                }

                Local.MicIndicator {
                    id: micIndicator
                    noxd: root.noxd
                    Layout.alignment: Qt.AlignVCenter
                }

                Local.CameraIndicator {
                    id: cameraIndicator
                    noxd: root.noxd
                    Layout.alignment: Qt.AlignVCenter
                }

                Local.ScreenCaptureIndicator {
                    id: screenCaptureIndicator
                    notificationModel: root.notificationModel
                    noxd: root.noxd
                    Layout.alignment: Qt.AlignVCenter
                }

                Local.AiBridgePill {
                    id: aiBridgePill
                    aiBridge: root.aiBridge
                    visible: !root.minimalMode
                    Layout.alignment: Qt.AlignVCenter
                    onXChanged: morph.requestRegistration()
                    onWidthChanged: morph.requestRegistration()
                    onActivated: root.toggleAiBridgePanel()
                    onPanelRequested: root.openAiBridgePanel()
                }

                Local.NotificationPill {
                    id: notificationPill
                    visible: !root.minimalMode
                    onXChanged: morph.requestRegistration()
                    onWidthChanged: morph.requestRegistration()
                    count: !root.notificationModel || root.notificationModel.privacyRedacted ? 0
                        : root.notificationModel.notifications
                        ? root.notificationModel.notifications.length : 0
                    dnd: !!(root.notificationModel && root.notificationModel.dnd)
                    privacyRedacted: !!(root.notificationModel && root.notificationModel.privacyRedacted)
                    railItem: true
                    Layout.alignment: Qt.AlignVCenter
                    onActivated: root.toggleNotifications()
                    onHoverChangedToIsland: function (hovered) {
                        root.islandHover("notification-preview", hovered, notificationPill);
                    }
                }

                Local.UpdatePill {
                    id: updatePill
                    visible: !root.minimalMode
                    launchState: root.updateLaunchState
                    launchMessage: root.updateLaunchMessage
                    checked: root.updates.checked
                    count: root.updates.count
                    detailTooltip: root.updates.tooltip
                    railItem: true
                    Layout.alignment: Qt.AlignVCenter
                    onXChanged: morph.requestRegistration()
                    onWidthChanged: morph.requestRegistration()
                    onRunUpdate: root.runSystemUpdate()
                    onRefreshRequested: root.updates.refresh()
                    onHoverChangedToIsland: function (hovered) {
                        root.islandHover("updates", hovered, updatePill);
                    }
                }

                // Provider health dot — only visible when something is degraded.
                Rectangle {
                    id: providerHealthDot
                    visible: root.providerDegraded && !root.minimalMode
                    width: Theme.Tokens.scaled(8)
                    height: Theme.Tokens.scaled(8)
                    radius: Theme.Tokens.scaled(4)
                    color: Theme.Tokens.stateWarning
                    Layout.alignment: Qt.AlignVCenter
                    readonly property bool hovered: providerHealthHover.hovered
                    Accessible.role: Accessible.StaticText
                    Accessible.name: "AI provider degraded"
                    onXChanged: morph.requestRegistration()
                    onWidthChanged: morph.requestRegistration()
                    onVisibleChanged: morph.requestRegistration()
                    HoverHandler {
                        id: providerHealthHover
                        // Always forward both edges: forwarding only `true`
                        // left the island's source-hover map stuck set after
                        // the pointer left the dot.
                        onHoveredChanged: root.islandHover("provider-health", hovered, providerHealthDot)
                    }
                    Components.Tooltip {
                        target: providerHealthDot
                        text: "One or more AI providers are degraded"
                    }
                }
            }
        }
    }
}
