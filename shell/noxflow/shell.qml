import QtQuick
import Quickshell
import Quickshell.Io
import "surfaces/controlcenter" as ControlCenter
import "surfaces/notifications" as NotificationSurfaces
import "surfaces/launcher" as LauncherSurface
import "surfaces/capture" as CaptureSurface
import "surfaces/clipboard" as ClipboardSurface
import "surfaces/radialmenu" as RadialSurface
import "surfaces/calendar" as CalendarSurface
import "surfaces/media" as MediaSurface
import "surfaces/atlas" as AtlasSurface
import "surfaces/dashboard" as DashboardSurface
import "surfaces/settings" as SettingsSurface
import "surfaces/share" as ShareSurface
import "surfaces/wallpaper" as WallpaperSurface
import "surfaces/aibridge" as AiBridgeSurface
import "services" as Services
import "config" as Config
import "components" as Components
import "core" as Core
import "models" as Models
import "bar/state" as ShellState

ShellRoot {
    id: shellRoot

    // ── Providers & Models ──
    NoxdClient { id: daemonClient; Component.onCompleted: start() }
    HyprlandModel { id: hyprlandModel }
    AudioModel { id: audioModel }
    BrightnessModel { id: brightnessModel }
    PowerModel { id: powerModel }
    SessionSecurityModel { id: sessionSecurity; noxd: daemonClient }
    // noxd: the Wi-Fi connect flow lives in the model and issues the actions.
    NetworkModel { id: networkModel; noxd: daemonClient }
    BluetoothModel { id: bluetoothModel }
    MediaModel { id: mediaModel }
    Models.AiBridgeModel {
        id: aiBridgeModel
        active: shellRoot.aiBridgeActive
    }
    Models.CavaModel {
        id: cavaModel
        mediaModel: mediaModel
        audioModel: audioModel
        active: shellRoot.cavaActive
    }
    property alias aiBridge: aiBridgeModel
    property alias cava: cavaModel
    property bool aiBridgeActive: true
    property bool cavaActive: true
    // Named notifStore, not notificationModel: the id used to be
    // `notificationModel`, which silently shadowed the identically named
    // TopChrome/Bar property. `notificationModel: notificationModel` then
    // resolved the right-hand side to the property itself, so the bar
    // received `undefined` and the notification badge was structurally
    // incapable of ever showing a count.
    NotificationModel {
        id: notifStore
        noxd: daemonClient
        lockedRedacted: sessionSecurity.privacyRedacted
    }

    // Decision 5: Quickshell owns org.freedesktop.Notifications. Instantiating
    // the server is what claims the bus name — referencing it as a singleton
    // leaves trackedNotifications undefined and no owner at all.
    Services.NotificationBridge {
        id: notificationBridge
        model: notifStore
    }
    property alias notificationBridge: notificationBridge

    // ── Notification toasts (lazy surface, gracefully guarded) ──
    // The overlay file may land independently; a missing surface disables the
    // loader after one warning instead of re-attempting on every notification.
    property bool notificationToastAvailable: true
    Loader {
        id: notificationToastLoader
        active: shellRoot.notificationToastAvailable
            && notifStore.notifications.length > 0
        source: Qt.resolvedUrl("surfaces/notifications/NotificationToastOverlay.qml")
        onLoaded: {
            var surface = item;
            if (!surface) return;
            shellRoot.assignSurfaceProperty(surface, "notificationModel", notifStore);
            shellRoot.assignSurfaceProperty(surface, "notifModel", notifStore);
            shellRoot.assignSurfaceProperty(surface, "bridge", notificationBridge);
            shellRoot.assignSurfaceProperty(surface, "noxd", daemonClient);
        }
        onStatusChanged: {
            if (status !== Loader.Error) return;
            console.warn("shell: NotificationToastOverlay surface unavailable");
            // Deferred: assigning notificationToastAvailable synchronously
            // re-evaluates this Loader's `active` binding from inside its own
            // status change, which can produce a binding loop.
            Qt.callLater(function() {
                if (shellRoot.notificationToastAvailable)
                    shellRoot.notificationToastAvailable = false;
            });
        }
    }
    Binding {
        target: notificationToastLoader.item
        property: "screen"
        value: shellRoot.focusedScreen()
        when: notificationToastLoader.item !== null
    }
    // Subtle micro-sounds (shutter, notifications, timers/build finish). The
    // Settings panel toggles Tokens.soundEnabled, which this follows.
    Components.NoxSound { id: soundEngine }
    property alias sound: soundEngine
    Connections {
        target: notifStore
        function onSigNotificationAdded(notification) {
            if (notifStore.dnd || notifStore.privacyRedacted) return;
            soundEngine.play("notification");
        }
    }
    CalendarModel { id: calendarModel; Component.onCompleted: start() }
    ClipboardModel { id: clipboardModel }
    SyncthingModel { id: syncthingModel; Component.onCompleted: start() }
    WallpaperModel { id: wallpaperModel }
    MorphRegistry { id: morphRegistry }
    // Touch the external-program registry at startup so its probe runs even
    // when no view has been created yet; otherwise the first radial or
    // launcher use races the probe and disables entries that do exist.
    Component.onCompleted: {
        if (!Config.Apps.probed) Config.Apps.probe();
    }
    WeatherModel { id: weatherModelInstance; Component.onCompleted: start() }
    // Demand-gated telemetry: no shell snapshot pipeline runs while no
    // telemetry-displaying panel is open.
    SystemModel {
        id: systemModelInstance
        active: shellRoot.dashboardOpen || shellRoot.controlCentreOpen || shellRoot.settingsOpen
    }
    UpdateModel { id: updateModel; Component.onCompleted: start() }
    CaptureSurface.QuickSnipSettings { id: quickSnipSettings; Component.onCompleted: load() }

    // One AI client for every surface. Configured from noxd settings rather
    // than a hardcoded constant or per-surface env lookup.
    // Named aiClientInstance, not aiClient: with the id named `aiClient`, the
    // binding `aiClient: aiClient` on Launcher and Capture resolved the
    // right-hand side to those components' own `aiClient` property, so both
    // received null and every AI action in the launcher and in Capture's panel
    // was silently dead. An id is not reachable as `shellRoot.aiClient`, so
    // renaming the id is the fix; qualifying the reference is not.
    Services.AiClient {
        id: aiClientInstance
        noxd: daemonClient
        Component.onCompleted: {
            // The daemon may not have finished its handshake yet; retry once
            // the subscription completes so the endpoint is authoritative.
            refreshSettings()
        }
    }
    property alias ai: aiClientInstance

    // ── Per-screen instance trackers ──
    // Only the radial wheel is per-screen and still needs a tracker; the
    // Control Centre, notifications, calendar and media panels are registered
    // with PanelController by their MorphSurface, so their trackers were dead.
    InstanceTracker { id: rwTracker }
    ActivityController { id: activityControllerInstance }
    Core.PanelController { id: panelController; triggerRegistry: morphRegistry }
    property alias coordinator: panelController
    property alias triggerRegistry: morphRegistry
    readonly property bool controlCentreOpen: panelController.activePanel === "quick-settings"
    readonly property bool settingsOpen: shellRoot.settingsPanelOpen || shellRoot.settingsPanelClosing
    // TopChrome is instantiated once per monitor. Keep a small registry so
    // global IPC/keybind requests expand the island on the active monitor
    // without creating a second launcher surface.
    property var islandHosts: ({})

    function registerIslandHost(screen, host) {
        if (!screen || !host) return;
        var next = {};
        for (var key in islandHosts) next[key] = islandHosts[key];
        next[screen.name] = host;
        islandHosts = next;
    }
    function unregisterIslandHost(screen) {
        if (!screen) return;
        var next = {};
        for (var key in islandHosts) if (key !== screen.name) next[key] = islandHosts[key];
        islandHosts = next;
    }
    // Quickshell 0.3.2 has no Quickshell.activeScreen property. Resolve the
    // focused monitor from Hyprland's snapshot and fall back to the first
    // screen when it is unknown or disconnected.
    function focusedScreen() {
        var name = hyprlandModel && hyprlandModel.focusedMonitor
            ? String(hyprlandModel.focusedMonitor) : "";
        var screens = Quickshell.screens || [];
        if (name !== "") {
            for (var i = 0; i < screens.length; i++) {
                if (screens[i] && String(screens[i].name) === name) return screens[i];
            }
        }
        return screens.length > 0 ? screens[0] : null;
    }
    function activeIslandHost() {
        var active = shellRoot.focusedScreen();
        if (active && islandHosts[active.name]) return islandHosts[active.name];
        for (var key in islandHosts) return islandHosts[key];
        return null;
    }

    // The launcher is hosted by NoxIsland rather than MorphSurface. Keeping
    // this component at shell scope lets every monitor's island load the same
    // implementation without creating a second PanelWindow.
    Component {
        id: launcherDefinition
        LauncherSurface.Launcher {
            noxd: daemonClient; hyprland: hyprlandModel; clipboardModel: clipboardModel
            aiClient: aiClientInstance
            onRequestCaptureAfterClose: shellRoot.openCapture()
        }
    }

    // ── Daemon snapshot dispatch ──
    Connections {
        target: daemonClient
        function onConnectionStateUpdated(state) {
            // Privacy/lock models consume noxd state only. Reset them to
            // fail-closed defaults while the socket is negotiating/reconnecting;
            // no QML process polling is involved.
            sessionSecurity.setConnectionState(state);
            notifStore.setConnectionState(state);
            // Appearance and AI configuration both come from the daemon, so
            // refresh them once it is actually subscribed (phase 1.12, dec. 4).
            if (state === "subscribed") {
                applyPersistedAppearance();
                aiClientInstance.refreshSettings();
            }
        }
        function onSnapshotReceived(snapshots) {
            // Only providers noxd actually registers reach this handler: the
            // subscription allowlist in Protocol.js mirrors
            // core/noxd/src/providers/. "notifications", "calendar" and
            // "clipboard" were removed because EventBus::subscribe accepts
            // unknown provider names silently — they looked subscribed while
            // delivering nothing, so the bar pill and the notification centre
            // rendered permanently empty state.
            for (var provider in snapshots) {
                var snapshot = snapshots[provider];
                if (provider === "hyprland") hyprlandModel.applySnapshot(snapshot);
                else if (provider === "audio") {
                    audioModel.applySnapshot(snapshot);
                    notifStore.applyNoxdSnapshot(provider, snapshot);
                }
                else if (provider === "brightness") brightnessModel.applySnapshot(snapshot);
                else if (provider === "power") powerModel.applySnapshot(snapshot)
                else if (provider === "network") networkModel.applySnapshot(snapshot);
                else if (provider === "bluetooth") bluetoothModel.applySnapshot(snapshot);
                else if (provider === "media") mediaModel.applySnapshot(snapshot);
                else if (provider === "privacy" || provider === "pipewire" || provider === "session" || provider === "session_lock" || provider === "lock") {
                    sessionSecurity.applyNoxdSnapshot(provider, snapshot);
                    notifStore.applyNoxdSnapshot(provider, snapshot);
                }
            }
        }
        function onEventReceived(event) {
            if (!event) return;
            if (event.provider === "bluetooth") bluetoothModel.applyEvent(event);
        }
    }

    // ── Unified major-panel host (one PanelWindow per monitor) ──
    Variants {
        model: Quickshell.screens
        Core.MorphSurface {
            id: morphSurface
            required property var modelData
            targetScreen: modelData
            notificationModel: notifStore
            panelComponents: ({
                "quick-settings": quickSettingsComponent,
                "calendar": calendarComponent,
                "notifications": notificationComponent,
                "media": mediaComponent,
                "clipboard": clipboardComponent,
                "wallpaper": wallpaperComponent,
                "sync": syncComponent,
                "ai-bridge": aiBridgeComponent
            })
            Component {
                id: quickSettingsComponent
                ControlCenter.ControlCentre {
                    screen: morphSurface.screen
                    noxd: daemonClient; audio: audioModel; brightness: brightnessModel
                    network: networkModel; bluetooth: bluetoothModel; battery: powerModel
                    power: powerModel; hyprland: hyprlandModel; systemModel: systemModelInstance
                    notificationModel: notifStore
                }
            }
            Component {
                id: calendarComponent
                CalendarSurface.CalendarWidget { screen: morphSurface.screen; noxd: daemonClient; calModel: calendarModel }
            }
            Component {
                id: notificationComponent
                NotificationSurfaces.NotificationCentre { screen: morphSurface.screen; noxd: daemonClient; notifModel: notifStore; morphRegistry: morphRegistry; bridge: notificationBridge }
            }
            Component {
                id: mediaComponent
                MediaSurface.MediaPanel { screen: morphSurface.screen; noxd: daemonClient; media: mediaModel }
            }
            Component {
                id: clipboardComponent
                ClipboardSurface.ClipboardPanel { screen: morphSurface.screen; noxd: daemonClient; clipModel: clipboardModel }
            }
            Component {
                id: wallpaperComponent
                WallpaperSurface.WallpaperPanel { screen: morphSurface.screen; noxd: daemonClient; wallModel: wallpaperModel }
            }
            Component {
                id: syncComponent
                ShareSurface.SyncPanel {
                    screen: morphSurface.screen; syncthing: syncthingModel
                }
            }
            Component {
                id: aiBridgeComponent
                AiBridgeSurface.AiBridgePanel { screen: morphSurface.screen; aiBridge: aiBridgeModel }
            }
            Component.onCompleted: {
                panelController.registerPanel("quick-settings", this);
                panelController.registerPanel("calendar", this);
                panelController.registerPanel("notifications", this);
                panelController.registerPanel("media", this);
                panelController.registerPanel("clipboard", this);
                panelController.registerPanel("wallpaper", this);
                panelController.registerPanel("sync", this);
                panelController.registerPanel("ai-bridge", this);
            }
            Connections {
                target: morphSurface
                function onPanelClosed(panelName) { panelController.surfaceClosed(panelName, morphSurface); }
            }
            Component.onDestruction: {
                // Unregister from every panel name so the controller doesn't
                // retain a destroyed reference after a monitor disconnect or
                // full shell teardown. surface() guards against destroyed
                // entries, but pruning eagerly keeps the registry honest.
                panelController.unregisterPanel("quick-settings", this);
                panelController.unregisterPanel("calendar", this);
                panelController.unregisterPanel("notifications", this);
                panelController.unregisterPanel("media", this);
                panelController.unregisterPanel("clipboard", this);
                panelController.unregisterPanel("wallpaper", this);
                panelController.unregisterPanel("sync", this);
                panelController.unregisterPanel("ai-bridge", this);
            }
        }
    }

    function closeInlineCalendars() {
        for (var key in islandHosts) {
            var host = islandHosts[key];
            if (host && typeof host.closeInlineCalendar === "function") host.closeInlineCalendar();
        }
    }

    // Pull appearance from the daemon and apply it at boot. Before this, a
    // theme survived only as long as the Settings panel stayed open.
    property bool appearanceApplied: false
    function applyPersistedAppearance() {
        if (!daemonClient || !daemonClient.connected) return false;
        daemonClient.getSettings(function(result) {
            var data = result && result.data && result.data.settings;
            if (!data) {
                console.warn("shell: daemon returned no settings for appearance hydration");
                return;
            }
            var applied = Config.Appearance.applyFromMap(data);
            appearanceApplied = true;
            if (applied.length > 0)
                console.info("shell: applied persisted appearance:", applied.join(", "));
            else
                console.info("shell: persisted appearance already active");
        }, function(code, message) {
            console.warn("shell: could not read persisted appearance from daemon:", code, message);
        });
        return true;
    }

    function toggleControlCentre() { closeInlineCalendars(); panelController.toggle("quick-settings"); }
    function openControl()   { closeInlineCalendars(); panelController.open("quick-settings"); }
    function openControlSection(section) { closeInlineCalendars(); panelController.open("quick-settings", "", null, section); }
    function toggleBluetoothPanel() { closeInlineCalendars(); panelController.toggle("quick-settings", "", null, "bluetooth"); }
    function openBluetoothPanel() { closeInlineCalendars(); panelController.open("quick-settings", "", null, "bluetooth"); }
    function closeControl()  { panelController.close("quick-settings"); }

    function toggleNotificationCentre() { panelController.toggle("notifications"); }
    function openNotifications()   { panelController.open("notifications"); }
    function closeNotifications()  { panelController.close("notifications"); }

    function toggleCalendar() { closeInlineCalendars(); panelController.toggle("calendar"); }
    function openCalendar()   { closeInlineCalendars(); panelController.open("calendar"); }
    function closeCalendar()  { panelController.close("calendar"); }

    function toggleMediaPanel() { panelController.toggle("media"); }
    function openMediaPanel() { panelController.open("media"); }
    function closeMediaPanel() { panelController.close("media"); }

    function toggleClipboardPanel() { panelController.toggle("clipboard"); }
    function openClipboardPanel() { panelController.open("clipboard"); }
    function closeClipboardPanel() { panelController.close("clipboard"); }

    function toggleWallpaperPanel() { panelController.toggle("wallpaper"); }
    function openWallpaperPanel() { panelController.open("wallpaper"); }
    function closeWallpaperPanel() { panelController.close("wallpaper"); }

    function toggleSyncPanel() { panelController.toggle("sync"); }
    function openSyncPanel() { panelController.open("sync"); }
    function closeSyncPanel() { panelController.close("sync"); }

    function toggleAiBridgePanel() { return panelController.toggle("ai-bridge"); }
    function openAiBridgePanel() { panelController.open("ai-bridge"); }
    function closeAiBridgePanel() { panelController.close("ai-bridge"); }

    // ── Radial Wheel (per-screen panel via InstanceTracker) ──
    Variants {
        model: Quickshell.screens
        RadialSurface.RadialWheel {
            required property var modelData
            screen: modelData
            noxd: daemonClient
            Component.onCompleted: {
                rwTracker.add(modelData, this);
            }
            Component.onDestruction: {
                rwTracker.remove(modelData);
            }
        }
    }
    function toggleRadialWheel() { rwTracker.toggle(); }
    function openRadialWheel()   { var r = rwTracker.forScreen(null); if (r) r.open(); }
    function closeRadialWheel()  { var r = rwTracker.forScreen(null); if (r) r.close(); }

    // ── Lazy modal loaders ──
    // A modal is created only while requested or while its own lifecycle is
    // still running its close animation, then destroyed. The Loader keeps the
    // public shell API and the PanelController modal registry unchanged.
    function assignSurfaceProperty(surface, name, value) {
        if (!surface) return;
        try { surface[name] = value; } catch (error) {}
    }
    function configureExternalSurface(surface, kind) {
        if (!surface) return;
        assignSurfaceProperty(surface, "noxd", daemonClient);
        assignSurfaceProperty(surface, "coordinator", panelController);
        assignSurfaceProperty(surface, "screen", shellRoot.focusedScreen());
        if (kind === "power") {
            assignSurfaceProperty(surface, "hyprland", hyprlandModel);
            assignSurfaceProperty(surface, "battery", powerModel);
            assignSurfaceProperty(surface, "power", powerModel);
        } else if (kind === "wallpaper") {
            assignSurfaceProperty(surface, "wallModel", wallpaperModel);
            assignSurfaceProperty(surface, "hyprland", hyprlandModel);
            assignSurfaceProperty(surface, "audio", audioModel);
            assignSurfaceProperty(surface, "weatherModel", weatherModelInstance);
        } else if (kind === "scratchpad") {
            assignSurfaceProperty(surface, "clipboardModel", clipboardModel);
            assignSurfaceProperty(surface, "hyprland", hyprlandModel);
        } else if (kind === "overview") {
            assignSurfaceProperty(surface, "hyprland", hyprlandModel);
            assignSurfaceProperty(surface, "hyprlandModel", hyprlandModel);
        } else if (kind === "lock") {
            assignSurfaceProperty(surface, "audio", audioModel);
            assignSurfaceProperty(surface, "media", mediaModel);
            assignSurfaceProperty(surface, "cava", cavaModel);
            assignSurfaceProperty(surface, "weatherModel", weatherModelInstance);
            assignSurfaceProperty(surface, "calendarModel", calendarModel);
            assignSurfaceProperty(surface, "sessionSecurity", sessionSecurity);
        }
    }

    // ── Dashboard (full-screen modal, lazy-loaded singleton) ──
    property bool dashboardOpen: false
    property bool dashboardClosing: false
    property string dashboardAction: ""
    Loader {
        id: dashboardLoader
        active: shellRoot.dashboardOpen || shellRoot.dashboardClosing
        sourceComponent: Component {
            DashboardSurface.Dashboard {
                noxd: daemonClient; hyprland: hyprlandModel
                audio: audioModel; battery: powerModel; network: networkModel
                calModel: calendarModel
                weatherModel: weatherModelInstance
                systemModel: systemModelInstance
                screen: shellRoot.focusedScreen()
                onRequestCaptureAfterClose: shellRoot.openCapture()
            }
        }
        onLoaded: {
            var surface = item;
            if (!surface) return;
            var action = shellRoot.dashboardAction;
            shellRoot.dashboardAction = "";
            if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
    }
    Connections {
        target: dashboardLoader.item
        function onVisibleChanged() {
            if (!dashboardLoader.item) return;
            shellRoot.dashboardOpen = dashboardLoader.item.visible;
            shellRoot.dashboardClosing = false;
        }
    }
    function toggleDashboard() {
        var surface = dashboardLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        dashboardAction = "open";
        dashboardOpen = true;
    }
    function openDashboard() {
        var surface = dashboardLoader.item;
        if (surface) {
            dashboardOpen = true;
            dashboardClosing = false;
            panelController.openModal(surface);
            return;
        }
        dashboardAction = "open";
        dashboardOpen = true;
    }
    function closeDashboard() {
        var surface = dashboardLoader.item;
        dashboardAction = "";
        if (!surface) { dashboardOpen = false; dashboardClosing = false; return; }
        dashboardOpen = false;
        dashboardClosing = true;
        if (typeof surface.close === "function") surface.close();
        else dashboardClosing = false;
    }

    // Nox Atlas is the single visual window/workspace overview. It replaces
    // the external overview plugin and its Rofi fallback while using the
    // compositor's live toplevel model and screencopy path.
    property bool atlasOpen: false
    property bool atlasClosing: false
    property string atlasAction: ""
    function toggleAtlas() {
        var surface = atlasLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        atlasAction = "open";
        atlasOpen = true;
    }
    function openAtlas() {
        var surface = atlasLoader.item;
        if (surface) {
            atlasOpen = true;
            atlasClosing = false;
            panelController.openModal(surface);
            return;
        }
        atlasAction = "open";
        atlasOpen = true;
    }
    function closeAtlas() {
        var surface = atlasLoader.item;
        atlasAction = "";
        if (!surface) { atlasOpen = false; atlasClosing = false; return; }
        atlasOpen = false;
        atlasClosing = true;
        if (typeof surface.close === "function") surface.close();
        else atlasClosing = false;
    }
    function toggleAtlasHud() {
        var surface = atlasLoader.item;
        if (surface) {
            if (surface.visible) {
                if (typeof surface.toggleAtlasHud === "function") surface.toggleAtlasHud();
                else panelController.toggleModal(surface);
                return;
            }
            surface.pendingOpenMode = "keybinds";
            panelController.openModal(surface);
            return;
        }
        atlasAction = "keybinds";
        atlasOpen = true;
    }
    function openAtlasHud() {
        var surface = atlasLoader.item;
        if (surface) {
            if (surface.visible) {
                if (surface.mode !== "keybinds" && typeof surface.openKeybinds === "function")
                    surface.openKeybinds();
                return;
            }
            surface.pendingOpenMode = "keybinds";
            panelController.openModal(surface);
            return;
        }
        atlasAction = "keybinds";
        atlasOpen = true;
    }

    // ── Settings Panel (modal, lazy-loaded singleton) ──
    property bool settingsPanelOpen: false
    property bool settingsPanelClosing: false
    property string settingsPanelAction: ""
    Loader {
        id: settingsPanelLoader
        active: shellRoot.settingsPanelOpen || shellRoot.settingsPanelClosing
        sourceComponent: Component {
            SettingsSurface.SettingsPanel {
                noxd: daemonClient
                screen: shellRoot.focusedScreen()
            }
        }
        onLoaded: {
            var surface = item;
            if (!surface) return;
            var action = shellRoot.settingsPanelAction;
            shellRoot.settingsPanelAction = "";
            if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
    }
    Connections {
        target: settingsPanelLoader.item
        function onVisibleChanged() {
            if (!settingsPanelLoader.item) return;
            shellRoot.settingsPanelOpen = settingsPanelLoader.item.visible;
            shellRoot.settingsPanelClosing = false;
        }
    }
    function toggleSettings() {
        var surface = settingsPanelLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        settingsPanelAction = "open";
        settingsPanelOpen = true;
    }
    function openSettings() {
        var surface = settingsPanelLoader.item;
        if (surface) {
            settingsPanelOpen = true;
            settingsPanelClosing = false;
            panelController.openModal(surface);
            return;
        }
        settingsPanelAction = "open";
        settingsPanelOpen = true;
    }
    function closeSettings() {
        var surface = settingsPanelLoader.item;
        settingsPanelAction = "";
        if (!surface) { settingsPanelOpen = false; settingsPanelClosing = false; return; }
        settingsPanelOpen = false;
        settingsPanelClosing = true;
        if (typeof surface.close === "function") surface.close();
        else settingsPanelClosing = false;
    }

    // ── DND / Night Light (IPC convenience) ──
    // DND is a property on notifStore, not a command. It used to shell out to
    // `dunstctl toggle`; with dunst retired that would have been a silently
    // failing no-op, and the bar pill, the control centre and the notification
    // centre would each have disagreed about whether DND was on.
    property Components.Command nightLightToggle: Components.Command {
        label: "Night light"
        // No `2>/dev/null || …` chain here any more: Command records the exit
        // code, so a missing hyprsunset is observable instead of silent.
        command: ["sh", "-c", "if command -v hyprsunset >/dev/null 2>&1; then hyprctl hyprsunset identity || hyprsunset -t 4500; fi"]
    }
    function toggleDnd() { notifStore.toggleDnd(); }
    function toggleNightLight() { nightLightToggle.running = true; }
    function toggleFlow() { ShellState.ShellMode.toggleFlow(); }

    // ── Capture overlay (modal, lazy-loaded singleton) ──
    property bool captureOpen: false
    property bool captureClosing: false
    property string captureAction: ""
    Loader {
        id: captureLoader
        active: shellRoot.captureOpen || shellRoot.captureClosing
        sourceComponent: Component {
            CaptureSurface.Capture {
                noxd: daemonClient
                aiClient: aiClientInstance
                screen: shellRoot.focusedScreen()
                onFullScreenCaptureRequested: dest => {
                    shellRoot.runFullScreenCapture(dest);
                }
            }
        }
        onLoaded: {
            var surface = item;
            if (!surface) return;
            var action = shellRoot.captureAction;
            shellRoot.captureAction = "";
            if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
    }
    Connections {
        target: captureLoader.item
        function onVisibleChanged() {
            if (!captureLoader.item) return;
            shellRoot.captureOpen = captureLoader.item.visible;
            shellRoot.captureClosing = false;
        }
    }
    function runFullScreenCapture(dest) {
        // JSON.stringify does the shell quoting here. The previous version
        // interpolated the path into a nested "$(dirname '...')" inside a
        // QML string, which is where the quoting bugs came from.
        var dir = dest.substring(0, dest.lastIndexOf("/"));
        captureFullScreen.runShell(
            "mkdir -p " + JSON.stringify(dir)
            + " && grim " + JSON.stringify(dest)
            + " && notify-send 'Screenshot saved' " + JSON.stringify(dest) + " -t 3000");
    }
    function completeCapture(success) {
        var surface = captureLoader.item;
        if (surface && typeof surface.completeCapture === "function")
            surface.completeCapture(success);
    }
    property Components.Command captureFullScreen: Components.Command {
        label: "Screenshot"
        onExited: function(code) {
            shellRoot.completeCapture(code === 0);
            if (code === 0) soundEngine.play("shutter");
            else console.warn("screenshot failed:", captureFullScreen.failureText());
        }
        // The grim failure notification moved into onExited above: one place
        // reports the real exit code instead of the shell string building a
        // second, always-identical "grim returned an error" message.
    }
    function toggleCapture() {
        var surface = captureLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        captureAction = "open";
        captureOpen = true;
    }
    function openCapture() {
        var surface = captureLoader.item;
        if (surface) {
            captureOpen = true;
            captureClosing = false;
            panelController.openModal(surface);
            return;
        }
        captureAction = "open";
        captureOpen = true;
    }
    function closeCapture() {
        var surface = captureLoader.item;
        captureAction = "";
        if (!surface) { captureOpen = false; captureClosing = false; return; }
        captureOpen = false;
        captureClosing = true;
        if (typeof surface.close === "function") surface.close();
        else captureClosing = false;
    }

    // Launcher is mounted in the same per-monitor morph host as every other
    // shell surface. The public functions remain unchanged for IPC/keybinds.
    function toggleLauncher() {
        var host = activeIslandHost();
        if (!host) return;
        if (host.launcherVisible) host.closeLauncher();
        else { panelController.closeAll(); host.openLauncher(); }
    }
    function openLauncher() {
        var host = activeIslandHost();
        if (!host) return;
        panelController.closeAll();
        host.openLauncher();
    }
    function closeLauncher() { var host = activeIslandHost(); if (host) host.closeLauncher(); }

    // ── Global IPC handler for external keybind control ──
    IpcHandler {
        target: "noxctl"
        function toggleControl() { shellRoot.toggleControlCentre(); }
        function openControl()    { shellRoot.openControl(); }
        function closeControl()   { shellRoot.closeControl(); }
        function toggleNotifications() { shellRoot.toggleNotificationCentre(); }
        function openNotifications()   { shellRoot.openNotifications(); }
        function closeNotifications()  { shellRoot.closeNotifications(); }
        function toggleRadialWheel() { shellRoot.toggleRadialWheel(); }
        function openRadialWheel()   { var rw = shellRoot.rwTracker.forScreen(null); if (rw) rw.open(); }
        function closeRadialWheel()  { shellRoot.closeRadialWheel(); }
        function toggleLauncher() { shellRoot.toggleLauncher(); }
        function openLauncher()   { shellRoot.openLauncher(); }
        function closeLauncher()  { shellRoot.closeLauncher(); }
        function toggleCapture() { shellRoot.toggleCapture(); }
        function openCapture()   { shellRoot.openCapture(); }
        function closeCapture()  { shellRoot.closeCapture(); }
        function toggleCalendar() { shellRoot.toggleCalendar(); }
        function openCalendar()   { shellRoot.openCalendar(); }
        function closeCalendar()  { shellRoot.closeCalendar(); }
        function toggleMediaPanel() { shellRoot.toggleMediaPanel(); }
        function openMediaPanel() { shellRoot.openMediaPanel(); }
        function closeMediaPanel() { shellRoot.closeMediaPanel(); }
        function toggleDashboard() { shellRoot.toggleDashboard(); }
        function openDashboard()   { shellRoot.openDashboard(); }
        function closeDashboard()  { shellRoot.closeDashboard(); }
        function toggleAtlas() { shellRoot.toggleAtlas(); }
        function openAtlas() { shellRoot.openAtlas(); }
        function closeAtlas() { shellRoot.closeAtlas(); }
        function toggleAtlasHud() { shellRoot.toggleAtlasHud(); }
        function openAtlasHud() { shellRoot.openAtlasHud(); }
        function toggleSettings() { shellRoot.toggleSettings(); }
        function openSettings()   { shellRoot.openSettings(); }
        function closeSettings()  { shellRoot.closeSettings(); }
        function togglePowerOverlay() { shellRoot.togglePowerOverlay(); }
        function openPowerOverlay()   { shellRoot.openPowerOverlay(); }
        function closePowerOverlay()  { shellRoot.closePowerOverlay(); }
        function toggleWallpaperCarousel() { shellRoot.toggleWallpaperCarousel(); }
        function openWallpaperCarousel()   { shellRoot.openWallpaperCarousel(); }
        function closeWallpaperCarousel()  { shellRoot.closeWallpaperCarousel(); }
        function toggleScratchpadNote() { shellRoot.toggleScratchpadNote(); }
        function openScratchpadNote()   { shellRoot.openScratchpadNote(); }
        function closeScratchpadNote()  { shellRoot.closeScratchpadNote(); }
        function toggleWorkspaceOverview() { shellRoot.toggleWorkspaceOverview(); }
        function openWorkspaceOverview()   { shellRoot.openWorkspaceOverview(); }
        function closeWorkspaceOverview()  { shellRoot.closeWorkspaceOverview(); }
        function toggleLockScreen() { shellRoot.toggleLockScreen(); }
        function openLockScreen()   { shellRoot.openLockScreen(); }
        function closeLockScreen()  { shellRoot.closeLockScreen(); }
        function toggleDnd()      { shellRoot.toggleDnd(); }
        function toggleNightLight() { shellRoot.toggleNightLight(); }
        function toggleFlow()      { shellRoot.toggleFlow(); }
        function handleEscape()     { return shellRoot.coordinator ? shellRoot.coordinator.handleEscape() : false; }
        function toggleQuickSettingsPanel() { return shellRoot.toggleControlCentre(); }
        function openQuickSettingsPanel()   { return shellRoot.openControl(); }
        function toggleBluetoothPanel() { return shellRoot.toggleBluetoothPanel(); }
        function openBluetoothPanel() { return shellRoot.openBluetoothPanel(); }
        function openNetworkPanel()         { return shellRoot.openControlSection("network"); }
        function toggleMediaPanelFromIpc()  { return shellRoot.toggleMediaPanel(); }
        function openMediaPanelFromIpc()    { return shellRoot.openMediaPanel(); }
        function toggleClipboardPanel() { return shellRoot.toggleClipboardPanel(); }
        function openClipboardPanel()   { return shellRoot.openClipboardPanel(); }
         function toggleSyncPanel() { return shellRoot.toggleSyncPanel(); }
         function openSyncPanel() { return shellRoot.openSyncPanel(); }
         function closeSyncPanel() { return shellRoot.closeSyncPanel(); }
         function toggleWallpaperPanel() { return shellRoot.toggleWallpaperPanel(); }
         function openWallpaperPanel()   { return shellRoot.openWallpaperPanel(); }
        function toggleAiBridgePanel() { return shellRoot.toggleAiBridgePanel(); }
        function openAiBridgePanel()   { return shellRoot.openAiBridgePanel(); }
        function closeAiBridgePanel()  { return shellRoot.closeAiBridgePanel(); }
        function closePanel()       { shellRoot.closeLauncher(); shellRoot.coordinator.closeAll(); return true; }
        function panelState()       { return { activePanel: shellRoot.coordinator.activePanel, state: shellRoot.coordinator.state }; }
    }

    // ── Unified top chrome (per-screen) ──
    Variants {
        model: Quickshell.screens
        TopChrome {
            required property var modelData
            targetScreen: modelData
            noxd: daemonClient; hyprland: hyprlandModel; audio: audioModel
            battery: powerModel; network: networkModel; bluetooth: bluetoothModel
            media: mediaModel; notificationModel: notifStore
            systemModel: systemModelInstance; syncthing: syncthingModel
            brightness: brightnessModel; updates: updateModel
            aiBridge: aiBridgeModel
            calModel: calendarModel; launcherComponent: launcherDefinition
            activityController: activityControllerInstance
        }
    }

    // Declared after the per-screen chrome so full-screen overlays stack above
    // the rail on compositors that order equal-layer surfaces by age.
    Loader {
        id: atlasLoader
        active: shellRoot.atlasOpen || shellRoot.atlasClosing
        sourceComponent: Component {
            AtlasSurface.Atlas {
                screen: shellRoot.focusedScreen()
                coordinator: panelController
                hyprlandModel: hyprlandModel
            }
        }
        onLoaded: {
            var surface = item;
            if (!surface) return;
            var action = shellRoot.atlasAction;
            shellRoot.atlasAction = "";
            if (action === "keybinds") {
                surface.pendingOpenMode = "keybinds";
                panelController.openModal(surface);
            } else if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
    }
    Connections {
        target: atlasLoader.item
        function onVisibleChanged() {
            if (!atlasLoader.item) return;
            shellRoot.atlasOpen = atlasLoader.item.visible;
            shellRoot.atlasClosing = false;
        }
    }

    // ── Lazy full-screen overlays owned by Wave 2.5 surfaces ──
    // These files may be added by a sibling task. A source Loader keeps this
    // shell compiling while unmounted and loads each surface only on demand.
    property bool powerOverlayOpen: false
    property bool powerOverlayClosing: false
    property string powerOverlayAction: ""
    Loader {
        id: powerOverlayLoader
        active: shellRoot.powerOverlayOpen || shellRoot.powerOverlayClosing
        source: Qt.resolvedUrl("surfaces/power/PowerOverlay.qml")
        onLoaded: {
            var surface = item;
            if (!surface) return;
            shellRoot.configureExternalSurface(surface, "power");
            var action = shellRoot.powerOverlayAction;
            shellRoot.powerOverlayAction = "";
            if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
        onStatusChanged: {
            if (status !== Loader.Error) return;
            console.warn("shell: PowerOverlay surface unavailable");
            shellRoot.powerOverlayOpen = false;
            shellRoot.powerOverlayClosing = false;
            shellRoot.powerOverlayAction = "";
        }
    }
    Connections {
        target: powerOverlayLoader.item
        function onVisibleChanged() {
            if (!powerOverlayLoader.item) return;
            shellRoot.powerOverlayOpen = powerOverlayLoader.item.visible;
            shellRoot.powerOverlayClosing = false;
        }
    }
    function togglePowerOverlay() {
        var surface = powerOverlayLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        powerOverlayAction = "open";
        powerOverlayOpen = true;
    }
    function openPowerOverlay() {
        var surface = powerOverlayLoader.item;
        if (surface) {
            powerOverlayOpen = true;
            powerOverlayClosing = false;
            panelController.openModal(surface);
            return;
        }
        powerOverlayAction = "open";
        powerOverlayOpen = true;
    }
    function closePowerOverlay() {
        var surface = powerOverlayLoader.item;
        powerOverlayAction = "";
        if (!surface) { powerOverlayOpen = false; powerOverlayClosing = false; return; }
        powerOverlayOpen = false;
        powerOverlayClosing = true;
        if (typeof surface.close === "function") surface.close();
        else powerOverlayClosing = false;
    }

    property bool wallpaperCarouselOpen: false
    property bool wallpaperCarouselClosing: false
    property string wallpaperCarouselAction: ""
    Loader {
        id: wallpaperCarouselLoader
        active: shellRoot.wallpaperCarouselOpen || shellRoot.wallpaperCarouselClosing
        source: Qt.resolvedUrl("surfaces/wallpaper/WallpaperCarousel.qml")
        onLoaded: {
            var surface = item;
            if (!surface) return;
            shellRoot.configureExternalSurface(surface, "wallpaper");
            var action = shellRoot.wallpaperCarouselAction;
            shellRoot.wallpaperCarouselAction = "";
            if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
        onStatusChanged: {
            if (status !== Loader.Error) return;
            console.warn("shell: WallpaperCarousel surface unavailable");
            shellRoot.wallpaperCarouselOpen = false;
            shellRoot.wallpaperCarouselClosing = false;
            shellRoot.wallpaperCarouselAction = "";
        }
    }
    Connections {
        target: wallpaperCarouselLoader.item
        function onVisibleChanged() {
            if (!wallpaperCarouselLoader.item) return;
            shellRoot.wallpaperCarouselOpen = wallpaperCarouselLoader.item.visible;
            shellRoot.wallpaperCarouselClosing = false;
        }
    }
    function toggleWallpaperCarousel() {
        var surface = wallpaperCarouselLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        wallpaperCarouselAction = "open";
        wallpaperCarouselOpen = true;
    }
    function openWallpaperCarousel() {
        var surface = wallpaperCarouselLoader.item;
        if (surface) {
            wallpaperCarouselOpen = true;
            wallpaperCarouselClosing = false;
            panelController.openModal(surface);
            return;
        }
        wallpaperCarouselAction = "open";
        wallpaperCarouselOpen = true;
    }
    function closeWallpaperCarousel() {
        var surface = wallpaperCarouselLoader.item;
        wallpaperCarouselAction = "";
        if (!surface) { wallpaperCarouselOpen = false; wallpaperCarouselClosing = false; return; }
        wallpaperCarouselOpen = false;
        wallpaperCarouselClosing = true;
        if (typeof surface.close === "function") surface.close();
        else wallpaperCarouselClosing = false;
    }

    property bool scratchpadNoteOpen: false
    property bool scratchpadNoteClosing: false
    property bool scratchpadNoteBusy: false
    property string scratchpadNoteAction: ""
    Loader {
        id: scratchpadNoteLoader
        // Keep the surface mounted while a debounced save is in flight (or
        // unsaved edits remain) so closing the panel never cancels the write.
        active: shellRoot.scratchpadNoteOpen || shellRoot.scratchpadNoteClosing || shellRoot.scratchpadNoteBusy
        source: Qt.resolvedUrl("surfaces/scratchpad/ScratchpadNote.qml")
        onLoaded: {
            var surface = item;
            if (!surface) return;
            shellRoot.configureExternalSurface(surface, "scratchpad");
            var action = shellRoot.scratchpadNoteAction;
            shellRoot.scratchpadNoteAction = "";
            if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
        onStatusChanged: {
            if (status !== Loader.Error) return;
            console.warn("shell: ScratchpadNote surface unavailable");
            Qt.callLater(function() {
                shellRoot.scratchpadNoteOpen = false;
                shellRoot.scratchpadNoteClosing = false;
                shellRoot.scratchpadNoteBusy = false;
                shellRoot.scratchpadNoteAction = "";
            });
        }
    }
    function refreshScratchpadBusy() {
        Qt.callLater(function() {
            var surface = scratchpadNoteLoader.item;
            shellRoot.scratchpadNoteBusy = !!surface
                && (surface.saving === true || surface.dirty === true);
        });
    }
    Connections {
        target: scratchpadNoteLoader.item
        function onVisibleChanged() {
            var surface = scratchpadNoteLoader.item;
            if (!surface) return;
            if (surface.visible) {
                shellRoot.scratchpadNoteOpen = true;
                shellRoot.scratchpadNoteClosing = false;
                return;
            }
            // Never flip Loader.active synchronously from inside the surface's
            // own visibleChanged emission: defer the state clear to the next
            // event-loop turn so the item is torn down after the signal stack.
            Qt.callLater(function() {
                var current = scratchpadNoteLoader.item;
                if (current && current.visible) return;
                shellRoot.scratchpadNoteOpen = false;
                shellRoot.scratchpadNoteClosing = false;
                if (!current) shellRoot.scratchpadNoteBusy = false;
            });
        }
        function onSavingChanged() { shellRoot.refreshScratchpadBusy(); }
        function onDirtyChanged() { shellRoot.refreshScratchpadBusy(); }
    }
    function toggleScratchpadNote() {
        var surface = scratchpadNoteLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        scratchpadNoteAction = "open";
        scratchpadNoteOpen = true;
    }
    function openScratchpadNote() {
        var surface = scratchpadNoteLoader.item;
        if (surface) {
            scratchpadNoteOpen = true;
            scratchpadNoteClosing = false;
            panelController.openModal(surface);
            return;
        }
        scratchpadNoteAction = "open";
        scratchpadNoteOpen = true;
    }
    function closeScratchpadNote() {
        var surface = scratchpadNoteLoader.item;
        scratchpadNoteAction = "";
        if (!surface) { scratchpadNoteOpen = false; scratchpadNoteClosing = false; return; }
        scratchpadNoteOpen = false;
        scratchpadNoteClosing = true;
        if (typeof surface.close === "function") surface.close();
        else scratchpadNoteClosing = false;
    }

    property bool workspaceOverviewOpen: false
    property bool workspaceOverviewClosing: false
    property string workspaceOverviewAction: ""
    Loader {
        id: workspaceOverviewLoader
        active: shellRoot.workspaceOverviewOpen || shellRoot.workspaceOverviewClosing
        source: Qt.resolvedUrl("surfaces/overview/WorkspaceOverview.qml")
        onLoaded: {
            var surface = item;
            if (!surface) return;
            shellRoot.configureExternalSurface(surface, "overview");
            var action = shellRoot.workspaceOverviewAction;
            shellRoot.workspaceOverviewAction = "";
            if (action === "open" || action === "toggle")
                panelController.openModal(surface);
        }
        onStatusChanged: {
            if (status !== Loader.Error) return;
            console.warn("shell: WorkspaceOverview surface unavailable");
            shellRoot.workspaceOverviewOpen = false;
            shellRoot.workspaceOverviewClosing = false;
            shellRoot.workspaceOverviewAction = "";
        }
    }
    Connections {
        target: workspaceOverviewLoader.item
        function onVisibleChanged() {
            var surface = workspaceOverviewLoader.item;
            if (!surface) return;
            if (surface.visible) {
                shellRoot.workspaceOverviewOpen = true;
                shellRoot.workspaceOverviewClosing = false;
                return;
            }
            // Defer clearing the loader-driving state until the surface's
            // close signal stack has unwound (no synchronous active-cycle).
            Qt.callLater(function() {
                var current = workspaceOverviewLoader.item;
                if (current && current.visible) return;
                shellRoot.workspaceOverviewOpen = false;
                shellRoot.workspaceOverviewClosing = false;
            });
        }
    }
    function toggleWorkspaceOverview() {
        var surface = workspaceOverviewLoader.item;
        if (surface) { panelController.toggleModal(surface); return; }
        workspaceOverviewAction = "open";
        workspaceOverviewOpen = true;
    }
    function openWorkspaceOverview() {
        var surface = workspaceOverviewLoader.item;
        if (surface) {
            workspaceOverviewOpen = true;
            workspaceOverviewClosing = false;
            panelController.openModal(surface);
            return;
        }
        workspaceOverviewAction = "open";
        workspaceOverviewOpen = true;
    }
    function closeWorkspaceOverview() {
        var surface = workspaceOverviewLoader.item;
        workspaceOverviewAction = "";
        if (!surface) { workspaceOverviewOpen = false; workspaceOverviewClosing = false; return; }
        workspaceOverviewOpen = false;
        workspaceOverviewClosing = true;
        if (typeof surface.close === "function") surface.close();
        else workspaceOverviewClosing = false;
    }

    property bool lockScreenOpen: false
    property bool lockScreenClosing: false
    property string lockScreenAction: ""
    Loader {
        id: lockScreenLoader
        active: shellRoot.lockScreenOpen || shellRoot.lockScreenClosing
        source: Qt.resolvedUrl("surfaces/lockscreen/LockScreen.qml")
        onLoaded: {
            var surface = item;
            if (!surface) return;
            shellRoot.configureExternalSurface(surface, "lock");
            var action = shellRoot.lockScreenAction;
            shellRoot.lockScreenAction = "";
            if (action === "open" || action === "toggle") {
                if (typeof surface.open === "function") surface.open();
                else if (typeof surface.toggle === "function") surface.toggle();
            }
        }
        onStatusChanged: {
            if (status !== Loader.Error) return;
            console.warn("shell: LockScreen surface unavailable");
            shellRoot.lockScreenOpen = false;
            shellRoot.lockScreenClosing = false;
            shellRoot.lockScreenAction = "";
        }
    }
    Connections {
        target: lockScreenLoader.item
        function onVisibleChanged() {
            if (!lockScreenLoader.item) return;
            shellRoot.lockScreenOpen = lockScreenLoader.item.visible;
            shellRoot.lockScreenClosing = false;
        }
    }
    function toggleLockScreen() {
        var surface = lockScreenLoader.item;
        if (surface) {
            if (surface.visible) {
                if (typeof surface.close === "function") surface.close();
            } else if (typeof surface.toggle === "function") {
                surface.toggle();
            } else if (typeof surface.open === "function") {
                surface.open();
            }
            return;
        }
        lockScreenAction = "open";
        lockScreenOpen = true;
    }
    function openLockScreen() {
        var surface = lockScreenLoader.item;
        lockScreenOpen = true;
        lockScreenClosing = false;
        if (!surface) {
            lockScreenAction = "open";
            return;
        }
        if (typeof surface.open === "function") surface.open();
        else if (typeof surface.toggle === "function") surface.toggle();
    }
    function closeLockScreen() {
        var surface = lockScreenLoader.item;
        lockScreenAction = "";
        if (!surface) { lockScreenOpen = false; lockScreenClosing = false; return; }
        lockScreenOpen = false;
        lockScreenClosing = true;
        if (typeof surface.close === "function") surface.close();
        else lockScreenClosing = false;
    }
}
