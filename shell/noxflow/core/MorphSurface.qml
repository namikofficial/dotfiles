import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../theme" as Theme
import "../config" as Config
import "../surfaces/notifications/NotificationGrouping.js" as NotifGrouping

// The only major-panel PanelWindow. Content views are ordinary Items loaded
// into this window, so geometry and input ownership never change during a
// panel switch.
//
// This is the EXECUTION layer of the shell state machine (design contract §6).
// It owns the morph phases:
//   opening:   preparing → expanding → crossfade → settled
//   closing:   disable-input → content-fade → frame-collapse (retain window
//              height) → surface-shrink → delayed unmount
//   swap:      crossfade one expanded view into another, retargeting geometry
//              in flight (never queues).
//
// The window geometry (topMargin/rightMargin/surfaceWidth/surfaceHeight) is the
// LAYER SURFACE bounds. The visual FRAME is the rounded Rectangle that morphs
// from the source chip to the target panel. On open the window expands
// immediately to avoid clipping; on close the window retains its size until
// the frame has collapsed.
PanelWindow {
    id: root
    signal panelClosed(string panelName)
    // Do not shadow PanelWindow.screen: panels must open on their own monitor.
    required property var targetScreen
    required property var panelComponents
    property var notificationModel: null
    property string activePanel: ""
    property string pendingPanel: ""
    property rect originRect: Qt.rect(0, 0, 0, 0)
    property string initialSection: ""
    property bool active: activePanel !== "" || pendingPanel !== ""

    // ── Layer geometry: animation state, not derived values ──
    //
    // These four used to be *bound* to `targetTopMargin`, `targetRightMargin`,
    // `targetSurfaceWidth` and `targetHeight`. The morph phases assign them
    // imperatively, and the first assignment destroys a QML binding for good —
    // so from the first open onward the layer stopped following the geometry
    // table or a monitor resize. That is the wrong failure mode to have, since
    // the values they were bound to are exactly the ones a resize changes.
    //
    // They are now plain values that each carry a `Behavior on` (see below), so
    // assigning one is an explicit animation target that runs for the morph
    // duration. The morph already assigns all four on every path, so nothing
    // relies on the old binding.
    property real topMargin: targetTopMargin
    property real rightMargin: targetRightMargin
    property real surfaceWidth: targetSurfaceWidth
    property real surfaceHeight: targetHeight
    readonly property real targetTopMargin: Theme.Tokens.scaled(Theme.Tokens.spacingXs)
    // The host spans the monitor so the visual frame can stay centered under
    // the Dynamic Island. Keeping the layer full-width also makes every
    // panel transition use the same coordinate space as the bar triggers.
    readonly property real targetRightMargin: 0
    readonly property real targetBottomMargin: Theme.Tokens.scaled(Theme.Tokens.spacingLg)
    // One geometry table. This used to be three separate definitions —
    // `targetWidth`/`targetHeight` here, and the width and height chains inside
    // `targetGeometryFor()` — and they had drifted: `targetHeight` sized the
    // launcher at 520 while `targetGeometryFor()` let it fall through to the
    // 720 default, and only the latter knew about `sync`. The
    // frame binding therefore animated toward one size while the morph moved
    // the window toward another. Every size now comes from panelSize().
    readonly property var targetSize: panelSize(activePanel)
    readonly property real targetWidth: targetSize.width
    readonly property real targetSurfaceWidth: targetScreen ? targetScreen.width : Theme.Tokens.scaled(1920)
    readonly property real targetHeight: targetSize.height
    readonly property int morphDuration: Config.Motion.panelOpen
    property bool switching: pendingPanel !== ""

    // ── Morph phase (design contract §6) ──
    enum Phase { Settled, Preparing, Expanding, Crossfading, Collapsing }
    property int morphPhase: MorphSurface.Phase.Settled
    readonly property bool transitioning: morphPhase !== MorphSurface.Phase.Settled
    // Visual frame geometry (animates between chip and panel).
    //
    // Animation state for the same reason as the layer geometry above, and
    // especially because these were bound *to each other* (`frameTop: topMargin`,
    // `frameHeight: surfaceHeight`). That made the frame a follower as well as a
    // target, so the morph and the binding raced: setting `activePanel` re-fired
    // `targetWidth` and dragged the frame to the full panel width for an instant
    // before Phase 1 pulled it back to chip size.
    property real frameTop: topMargin
    property real frameRight: rightMargin
    property real frameWidth: targetWidth
    property real frameHeight: surfaceHeight
    property real frameRadius: Theme.Tokens.radiusXl
    // The frame-collapse window and the layer-shrink window must be assigned
    // per close, never mutated once: `Timer.restart()` reuses whatever
    // `interval` the previous close left behind.
    readonly property int collapseInterval: morphDuration
    readonly property int collapseNoOriginInterval: Config.Motion.contentExit
    // Content choreography.
    property real compactOpacity: 1.0
    property real expandedOpacity: 0.0
    property real compactTranslate: 0.0
    property real expandedTranslate: 0.0
    Behavior on compactTranslate { NumberAnimation { duration: Config.Motion.contentExit; easing.type: Easing.OutQuint } }
    Behavior on expandedTranslate { NumberAnimation { duration: Config.Motion.contentEnter; easing.type: Easing.OutQuint } }
    // Origin chip visual (mirrored from the bar chip that opened the panel).
    property string compactIcon: ""
    property string compactLabel: ""
    property color compactAccent: Theme.Tokens.textPrimary
    // True while a close animation is in flight. Guards closePanel() against
    // double-close and rapid re-open races (stuck-panel bug): a new openPanel()
    // always cancels a pending close.
    property bool closing: false
    // Prevent the host from interpreting the initial hidden state of a newly
    // loaded child as a user-requested close.
    property bool contentReady: false

    screen: root.targetScreen
    anchors.top: true; anchors.right: true
    margins.top: topMargin; margins.right: rightMargin
    implicitWidth: surfaceWidth; implicitHeight: surfaceHeight
    exclusiveZone: 0; aboveWindows: true; color: "transparent"
    visible: root.active
    // Keyboard focus follows visibility instead of merely being permitted.
    // `focusable: true` only tells the compositor that this surface *may* take
    // the seat; Hyprland still hands it over on pointer click, which meant a
    // panel's Escape handler stayed dead until the user clicked inside it.
    // Every loaded panel mounts a FocusScope carrying Keys.onEscapePressed, so
    // requesting the seat here makes that handler live from the first frame of
    // the open, and releases it as soon as the surface goes inactive.
    focusable: true
    // Dedicated layer namespace so Hyprland's no_anim rule targets only this
    // morph host instead of every shell layer surface.
    WlrLayershell.namespace: "noxflow-morph"
    WlrLayershell.keyboardFocus: root.active
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None
    // The host layer spans the monitor for stable morph geometry, but only
    // the visible frame should own pointer input. Without this mask the
    // transparent layer can either swallow clicks outside the panel or leave
    // controls visually present but unreachable depending on the compositor.
    mask: Region {
        Region { item: frame }
    }

    // Layer-surface geometry transitions (OutQuint, no overshoot).
    Behavior on topMargin { enabled: Config.Motion.geometry && root.morphPhase !== MorphSurface.Phase.Preparing; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }
    Behavior on rightMargin { enabled: Config.Motion.geometry; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }
    Behavior on surfaceWidth { enabled: Config.Motion.geometry; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }
    Behavior on surfaceHeight { enabled: Config.Motion.geometry && root.morphPhase !== MorphSurface.Phase.Preparing; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }

    // ── Visual frame (the morphing surface) ──
    Rectangle {
        id: frame
        y: root.frameTop - root.topMargin
        x: Math.max(0, parent.width - root.frameRight - root.frameWidth)
        width: root.frameWidth; height: root.frameHeight
        radius: root.frameRadius
        color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh)
        border.color: Theme.Tokens.glass(Theme.Tokens.outlineDefault, Theme.Tokens.glassBorderAlpha); border.width: 1

        Behavior on width { enabled: Config.Motion.geometry && root.morphPhase !== MorphSurface.Phase.Preparing; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }
        Behavior on x { enabled: Config.Motion.geometry && root.morphPhase !== MorphSurface.Phase.Preparing; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }
        Behavior on y { enabled: Config.Motion.geometry && root.morphPhase !== MorphSurface.Phase.Preparing; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }
        Behavior on height { enabled: Config.Motion.geometry && root.morphPhase !== MorphSurface.Phase.Preparing; NumberAnimation { duration: root.morphDuration; easing.type: Easing.OutQuint } }
        Behavior on radius { enabled: Config.Motion.geometry && root.morphPhase !== MorphSurface.Phase.Preparing; NumberAnimation { duration: Config.Motion.panelSwitch; easing.type: Easing.OutQuint } }

        // Compact content (origin chip) — mirrors the bar chip that opened the
        // panel. Fades out on open, back in on close while the frame collapses.
        Item {
            id: compactContent
            anchors.fill: parent
            opacity: root.compactOpacity
            visible: root.compactOpacity > 0.01
            transform: Translate { y: root.compactTranslate }
            Behavior on opacity { NumberAnimation { duration: Config.Motion.contentExit; easing.type: Easing.OutQuint } }

            RowLayout {
                anchors.centerIn: parent
                spacing: Theme.Tokens.spacingXs
                visible: root.compactIcon !== ""
                Text {
                    text: root.compactIcon
                    color: root.compactAccent
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.scaled(Theme.Tokens.iconSm)
                }
                Text {
                    text: root.compactLabel
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodySmall
                    font.bold: true
                    elide: Text.ElideRight
                }
            }
        }

        // Expanded content (the loaded panel) — fades in after geometry start.
        Loader {
            id: content
            anchors.fill: parent
            active: root.activePanel !== "" || root.pendingPanel !== ""
            sourceComponent: root.panelComponents && root.activePanel
                ? (root.panelComponents[root.activePanel] || null) : null
            opacity: root.expandedOpacity
            visible: root.expandedOpacity > 0.01
            transform: Translate { y: root.expandedTranslate }
            Behavior on opacity { NumberAnimation { duration: Config.Motion.contentEnter; easing.type: Easing.OutQuint } }
            onLoaded: {
                root.contentReady = false;
                if (item && root.initialSection !== "" && item.initialSection !== undefined)
                    item.initialSection = root.initialSection;
                if (item && typeof item.open === "function") item.open();
                contentReadyTimer.restart();
                applyContentFocus();
                Qt.callLater(root.syncContentHeight);
            }
        }

        // Child surfaces own their lifecycle because they also expose Escape
        // and close buttons. Once such a child becomes hidden by itself, the
        // morph host must collapse too, otherwise an empty frame remains.
        Connections {
            target: content.item
            function onVisibleChanged() {
                if (root.contentReady && !root.closing && root.activePanel !== "" && content.item && !content.item.visible)
                    root.closePanel();
            }
        }
        Connections {
            target: content.item && content.item.preferredHeight !== undefined ? content.item : null
            ignoreUnknownSignals: true
            function onPreferredHeightChanged() {
                root.syncContentHeight();
            }
        }
    }

    Timer {
        id: contentReadyTimer
        interval: Math.max(1, root.morphDuration + 24)
        repeat: false
        onTriggered: {
            if (root.activePanel !== "" && !root.closing)
                root.contentReady = true;
        }
    }

    // ── Phase timers ──
    // Geometry swap during a panel switch: retarget the frame to the new
    // panel's geometry immediately, swap content at the midpoint.
    Timer {
        id: swapTimer
        interval: Math.max(1, Math.round(Config.Motion.panelSwitch * 0.5))
        repeat: false
        onTriggered: {
            root.closing = false;
            root.activePanel = root.pendingPanel;
            root.pendingPanel = "";
            // The Loader fades in the new content itself (onLoaded → item.open
            // drives the SurfaceLifecycle animation). The crossfade keeps a
            // residual opacity so the new content inherits a smooth entrance.
            root.expandedOpacity = 1.0;
            root.expandedTranslate = 0.0;
            root.morphPhase = MorphSurface.Phase.Settled;
            applyContentFocus();
        }
    }

    // Close sequence: the frame has finished collapsing by now, so shrink the
    // layer surface and unmount content. The interval is set explicitly on
    // every close path (see closePanel) because restart() would otherwise reuse
    // the previous close's value.
    Timer {
        id: collapseTimer
        interval: root.collapseInterval
        repeat: false
        onTriggered: {
            var closedPanel = root.activePanel;
            root.closing = false;
            root.activePanel = "";
            root.pendingPanel = "";
            root.morphPhase = MorphSurface.Phase.Settled;
            root.compactOpacity = 1.0;
            root.compactTranslate = 0.0;
            root.panelClosed(closedPanel);
        }
    }

    function componentFor(name) { return root.panelComponents ? (root.panelComponents[name] || null) : null; }

    /// Move Qt's *active* focus into the freshly mounted panel.
    ///
    /// Measured on Hyprland 0.56 / Quickshell 0.3.2: asking for the keyboard
    /// seat (WlrLayershell.keyboardFocus, below) is not enough on its own. A
    /// panel's `FocusScope` does report `focus: true`, but `activeFocus` stayed
    /// false and `window.activeFocusItem` stayed `QQuickRootItem`, which is the
    /// state in which a `Keys.onEscapePressed` handler never runs. Calling
    /// forceActiveFocus() after the Loader mounts the item moves the active
    /// focus item out of the root and into the panel tree.
    ///
    /// NOT verified here: whether the compositor then delivers keystrokes to
    /// the surface. The only key-injection path available on this setup
    /// (hyprctl eval "hl.dsp.send_shortcut(...)") reports success but delivers
    /// nothing observable — verified by injecting into a focused kitty window
    /// and seeing no character appear — so end-to-end delivery still needs a
    /// human pressing Escape.
    function applyContentFocus() {
        if (content && content.item && typeof content.item.forceActiveFocus === "function")
            content.item.forceActiveFocus();
    }

    // Origin chip visuals for each panel (mirrors the bar chip).
    function panelOriginInfo(name) {
        switch (name) {
            case "calendar":       return { icon: "\uF133", label: "", accent: Theme.Tokens.textPrimary };
            case "media":          return { icon: "\uF001", label: "", accent: Theme.Tokens.tonalSecondary };
            case "notifications":  return { icon: "\uF0F3", label: "", accent: Theme.Tokens.stateInfo };
            case "quick-settings": return { icon: "\uF013", label: "", accent: Theme.Tokens.textPrimary };
            case "system-monitor": return { icon: "\uF080", label: "", accent: Theme.Tokens.textPrimary };
            case "wallpaper":      return { icon: "\uF03E", label: "", accent: Theme.Tokens.textPrimary };
            case "clipboard":      return { icon: "\uF0EA", label: "", accent: Theme.Tokens.textPrimary };
            case "ai-bridge":      return { icon: "\uF085", label: "", accent: Theme.Tokens.stateWarning };
            default:               return { icon: "\uF013", label: "", accent: Theme.Tokens.textPrimary };
        }
    }

    function applyOrigin(name) {
        var info = panelOriginInfo(name);
        compactIcon = info.icon;
        compactLabel = info.label;
        compactAccent = info.accent;
    }

    function geometryFor(name, rect) {
        var hasOrigin = rect && rect.width > 0 && rect.height > 0;
        if (hasOrigin) return { top: Math.max(0, rect.y), right: Math.max(0, targetScreen.width - rect.x - rect.width), width: rect.width, height: rect.height };
        return targetGeometryFor(name);
    }

    /// The one size table for every panel.
    ///
    /// Panels whose height must never exceed the monitor either shrink to fit
    /// the available space (quick-settings, notifications) or are short enough
    /// to always fit (media, calendar, launcher, sync).
    function panelSize(name) {
        var available = targetScreen ? targetScreen.height - targetTopMargin - targetBottomMargin : Theme.Tokens.scaled(700);

        var width = Theme.Tokens.scaled(Config.ShellConfig.panelPreferredWidth);
        if (name === "calendar" || name === "sync" || name === "ai-bridge") width = Theme.Tokens.scaled(520);
        else if (name === "media") width = Theme.Tokens.scaled(452);
        else if (name === "launcher") width = Theme.Tokens.scaled(Theme.Tokens.islandLauncherWidth);

        var height = Math.min(Theme.Tokens.scaled(720), available);
        if (name === "media") height = Math.min(Theme.Tokens.scaled(324), available);
        else if (name === "calendar") height = Math.min(Theme.Tokens.scaled(650), available);
        else if (name === "launcher") height = Math.min(Theme.Tokens.scaled(Theme.Tokens.islandLauncherHeight), available);
        else if (name === "sync") height = Math.min(Theme.Tokens.scaled(680), available);
        else if (name === "ai-bridge") height = Math.min(Theme.Tokens.scaled(700), available);
        else if (name === "quick-settings") height = Math.min(Theme.Tokens.scaled(640), available);
        else if (name === "notifications") {
            var maxNotifHeight = Math.min(Theme.Tokens.scaled(760), available);
            var minNotifHeight = Math.min(Theme.Tokens.scaled(260), available);
            var desired = 0;
            if (activePanel === "notifications" && content && content.item
                    && content.item.preferredHeight !== undefined
                    && content.item.preferredHeight > 0) {
                desired = content.item.preferredHeight;
            } else {
                var redacted = root.notificationModel ? !!root.notificationModel.privacyRedacted : false;
                var activeCount = root.notificationModel && root.notificationModel.notifications
                    ? root.notificationModel.notifications.length : 0;
                desired = NotifGrouping.estimatePanelHeight(activeCount, redacted, Theme.Tokens.scaled);
            }
            height = Math.max(minNotifHeight, Math.min(maxNotifHeight, desired));
        }

        return { width: width, height: height };
    }

    function syncContentHeight() {
        if (root.closing || root.activePanel !== "notifications" || root.pendingPanel !== ""
                || root.morphPhase === MorphSurface.Phase.Preparing) {
            return;
        }
        var target = targetGeometryFor(root.activePanel);
        if (Math.abs(root.frameHeight - target.height) > 1
                || Math.abs(root.surfaceHeight - target.height) > 1) {
            root.surfaceHeight = target.height;
            root.frameHeight = target.height;
        }
    }

    // Destination geometry for the expanded panel. Keep this separate from
    // geometryFor(), whose origin override is intentionally the clicked bar
    // chip. Mixing the two leaves the loaded panel clipped to chip size.
    function targetGeometryFor(name) {
        var size = panelSize(name);
        return { top: targetTopMargin, right: Math.max(0, (targetSurfaceWidth - size.width) / 2), width: size.width, height: size.height };
    }

    // Open a panel with the full phased morph.
    function openPanel(name, rect, section) {
        if (!componentFor(name)) return false;
        // A section deep-link to the visible panel is a retarget, not a toggle.
        // Preserve the morph and let the loaded panel consume the new section.
        if (!root.closing && activePanel === name && pendingPanel === "") {
            initialSection = section || "";
            if (content && content.item && initialSection !== ""
                    && content.item.initialSection !== undefined) {
                content.item.initialSection = initialSection;
                if (typeof content.item.applyInitialSection === "function")
                    content.item.applyInitialSection();
            }
            return true;
        }
        // A new open always cancels a pending close (rapid toggle-close→open).
        var reopening = root.closing && activePanel === name;
        root.closing = false;
        root.contentReady = false;
        collapseTimer.stop();
        swapTimer.stop();
        expandFadeTimer.stop();
        settleTimer.stop();
        originRect = rect && rect.width > 0 && rect.height > 0 ? rect : Qt.rect(0, 0, 0, 0);
        initialSection = section || "";

        // Toggle behavior: opening the already-open panel closes it.
        if (!reopening && activePanel === name && pendingPanel === "") { closePanel(); return true; }

        var hasOrigin = rect && rect.width > 0 && rect.height > 0;
        var target = targetGeometryFor(name);

        if (activePanel !== "" && activePanel !== name) {
            // Swap: retarget geometry + crossfade content.
            pendingPanel = name;
            root.morphPhase = MorphSurface.Phase.Crossfading;
            // Close the outgoing panel's own lifecycle before swapping content
            // (stops its timers, fires its closed() signal).
            if (content && content.item && typeof content.item.close === "function") {
                content.item.close();
            }
            // Immediately size the layer surface to the new target to avoid
            // clipping; the frame retargets to the new geometry.
            topMargin = targetTopMargin; rightMargin = targetRightMargin;
            surfaceWidth = targetSurfaceWidth; surfaceHeight = target.height;
            frameTop = targetTopMargin; frameRight = target.right;
            frameWidth = target.width; frameHeight = target.height; frameRadius = Theme.Tokens.radiusXl;
            // Origin chip visual updates for the incoming panel.
            applyOrigin(name);
            // Crossfade: fade expanded content out quickly, then swap in the
            // new content via the Loader at the midpoint.
            expandedOpacity = 0.35;
            expandedTranslate = Theme.Tokens.scaled(6);
            swapTimer.restart();
            return true;
        }

        // Fresh open.
        root.morphPhase = MorphSurface.Phase.Preparing;
        activePanel = name;
        content.active = true;
        if (reopening && content.item && typeof content.item.open === "function") {
            content.item.open();
            contentReadyTimer.restart();
            applyContentFocus();
        }
        applyOrigin(name);

        if (hasOrigin) {
            // Phase 1: capture source geometry, size the window to the chip.
            var sourceG = geometryFor(name, rect);
            topMargin = targetTopMargin; rightMargin = targetRightMargin;
            // Reserve the destination bounds before the frame expands so the
            // compositor never clips the moving content during the morph.
            surfaceWidth = targetSurfaceWidth; surfaceHeight = target.height;
            frameTop = sourceG.top; frameRight = sourceG.right;
            frameWidth = sourceG.width; frameHeight = sourceG.height;
            frameRadius = Math.min(sourceG.width, sourceG.height) / 2;
            // Content starts hidden; compact content shows the origin.
            compactOpacity = 1.0; compactTranslate = 0.0;
            expandedOpacity = 0.0;
            // Expand immediately. The old 16 ms Preparing timer delayed the
            // expansion by a frame or two and read as a stutter; the Behaviors
            // are disabled while capturing source geometry above, so assigning
            // the target geometry here animates from the chip cleanly.
            beginExpand();
        } else {
            // No origin chip: just appear.
            topMargin = target.top; rightMargin = targetRightMargin; surfaceWidth = targetSurfaceWidth; surfaceHeight = target.height;
            frameTop = target.top; frameRight = target.right; frameWidth = target.width; frameHeight = target.height; frameRadius = Theme.Tokens.radiusXl;
            compactOpacity = 0.0; compactTranslate = -Theme.Tokens.scaled(6);
            expandedOpacity = 1.0; expandedTranslate = 0.0;
            root.morphPhase = MorphSurface.Phase.Settled;
        }
        return true;
    }

    function beginExpand() {
        if (root.closing || root.activePanel === "") return;
        var target = root.targetGeometryFor(root.activePanel);
        root.morphPhase = MorphSurface.Phase.Expanding;
        root.topMargin = root.targetTopMargin; root.rightMargin = root.targetRightMargin;
        root.surfaceWidth = root.targetSurfaceWidth; root.surfaceHeight = target.height;
        root.frameTop = target.top; root.frameRight = target.right;
        root.frameWidth = target.width; root.frameHeight = target.height; root.frameRadius = Theme.Tokens.radiusXl;
        expandFadeTimer.restart();
    }

    Timer {
        id: expandFadeTimer
        interval: Math.max(1, Math.round(root.morphDuration * 0.4))
        repeat: false
        onTriggered: {
            // Crossfade: fade compact content out, expanded content in.
            compactOpacity = 0.0;
            compactTranslate = -Theme.Tokens.scaled(6);
            expandedOpacity = 1.0;
            expandedTranslate = 0.0;
            settleTimer.restart();
        }
    }

    Timer {
        id: settleTimer
        interval: Math.max(1, Math.round(root.morphDuration * 0.6))
        repeat: false
        onTriggered: { root.morphPhase = MorphSurface.Phase.Settled; }
    }

    // Close with retained window height: disable interaction, fade content,
    // collapse the frame to the origin, then shrink the window.
    function closePanel() {
        if (root.closing || (!activePanel && !pendingPanel)) return false;
        root.closing = true;
        root.contentReady = false;
        contentReadyTimer.stop();
        swapTimer.stop();
        expandFadeTimer.stop();
        settleTimer.stop();
        pendingPanel = "";
        root.morphPhase = MorphSurface.Phase.Collapsing;
        // Let the loaded panel run its own close lifecycle first (stops its
        // timers, fires its closed() signal), then fade the expanded content.
        if (content && content.item && typeof content.item.close === "function") {
            content.item.close();
        }
        // Disable interaction (content surfaces use lifecycle.active which is
        // driven by their own open()/close(); here we just fade).
        expandedOpacity = 0.0;
        expandedTranslate = Theme.Tokens.scaled(6);
        // Compact content comes back.
        compactOpacity = 1.0;
        compactTranslate = 0.0;

        // Collapse the visual frame toward the origin chip.
        var g = geometryFor(activePanel || "quick-settings", originRect);
        var hasOrigin = originRect && originRect.width > 0 && originRect.height > 0;
        if (hasOrigin) {
            frameTop = g.top; frameRight = g.right; frameWidth = g.width; frameHeight = g.height;
            frameRadius = Math.min(g.width, g.height) / 2;
            // The layer window keeps its current size because nothing assigns
            // surfaceHeight here — that *is* the retention, so the frame is not
            // clipped mid-collapse. Wait exactly as long as the frame's own
            // width/height Behaviors run, then shrink the window underneath it.
            collapseTimer.interval = root.collapseInterval;
            collapseTimer.restart();
        } else {
            // No origin: fade out and unmount.
            topMargin = g.top; rightMargin = targetRightMargin; surfaceWidth = targetSurfaceWidth; surfaceHeight = g.height;
            collapseTimer.interval = root.collapseNoOriginInterval;
            collapseTimer.restart();
        }
        return true;
    }

    function open() { if (activePanel) openPanel(activePanel, originRect); }
    function close() { closePanel(); }

}
