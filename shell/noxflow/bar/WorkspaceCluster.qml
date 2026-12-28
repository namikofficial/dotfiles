import QtQuick
import QtQuick.Layouts
import "../theme" as Theme
import "../components" as Components
import "." as Local

// WorkspaceCluster.qml — the horizontally scrollable workspace strip.
//
// Owns the scroller, the pill list, and the hover/activation wiring. The bar
// only supplies the derived state and the callbacks.



Item {
    id: root

    required property var entries
    // Per-workspace derived state, keyed by workspace name. Supplied by the
    // bar so the cluster stays free of hyprland knowledge.
    required property var presentation
    required property var monitorName
    // Optional context for the live hover preview and active-pill morph.
    property var hyprland: null
    property var screen: null
    property string activeWorkspace: ""
    property Item hoveredPill: null
    property string hoveredWorkspace: ""
    property var hoveredWindows: []

    signal activated(string name)
    signal cycled(int direction)
    signal hovered(string name, bool isHovered, var pill)

    implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
    // The strip grows with its content up to a cap, then scrolls. Without the
    // cap a heavily-used monitor pushes the right zone off screen.
    readonly property int railInset: Theme.Tokens.scaled(4)
    implicitWidth: Math.min(contents.implicitWidth + railInset * 2, Theme.Tokens.scaled(360))
    readonly property int activeIndex: root.entries ? root.entries.indexOf(root.activeWorkspace) : -1
    readonly property var previewWindows: root.hoveredWindows || []

    function revealActive() {
        for (var i = 0; i < workspaceRepeater.count; i++) {
            var pill = workspaceRepeater.itemAt(i);
            if (!pill || !pill.isActive) continue;
            var left = contents.x + pill.x;
            var right = left + pill.width;
            var target = scroller.contentX;
            if (left < target) target = left;
            else if (right > target + scroller.width) target = right - scroller.width;
            scroller.contentX = Math.max(0, Math.min(target, scroller.contentWidth - scroller.width));
            return;
        }
    }

    // One quiet Liquid Glass track gives workspace identity a home in the bar.
    // Individual inactive workspaces remain unboxed; the animated morph pill
    // carries the selected workspace.
    Components.NoxLiquidGlass {
        id: clusterGlass
        anchors.fill: parent
        captureSource: root.screen
        cornerRadius: Theme.Tokens.radiusMd
        tint: Theme.Tokens.surfaceSurfaceContainerLow
        glassAlpha: Theme.Tokens.glassPanelAlpha
        elevationLevel: Theme.Tokens.elevationLow
        screenWidth: root.screen && root.screen.width ? Number(root.screen.width) : 0
        screenHeight: root.screen && root.screen.height ? Number(root.screen.height) : 0
        backdropX: {
            try { return clusterGlass.mapToItem(null, 0, 0).x; } catch (error) { return 0; }
        }
        backdropY: {
            try { return clusterGlass.mapToItem(null, 0, 0).y; } catch (error) { return 0; }
        }
    }

    // Wheel over the strip cycles workspaces. It lives on the cluster because
    // the pill itself is a FocusScope (a BarStatusPill) and cannot take a
    // WheelHandler.
    WheelHandler {
        id: cycleWheel
        onWheel: function (event) {
            root.cycled(event.angleDelta.y > 0 ? -1 : 1);
            event.accepted = true;
        }
    }

    // Animated active-workspace morphing pill. It slides underneath the active
    // workspace and follows width changes so switching workspaces reads as one
    // continuous motion instead of a hard repaint.
    Item {
        id: morphSlot
        visible: root.activeIndex >= 0 && workspaceRepeater.itemAt(root.activeIndex) !== null
        z: 1
        property var targetPill: root.activeIndex >= 0 ? workspaceRepeater.itemAt(root.activeIndex) : null
        x: targetPill ? contents.x + targetPill.x : 0
        y: targetPill ? targetPill.y + Theme.Tokens.scaled(2) : 0
        width: targetPill ? targetPill.width : 0
        height: targetPill ? Math.max(0, targetPill.height - Theme.Tokens.scaled(4)) : 0
        Rectangle {
            anchors.fill: parent
            radius: Theme.Tokens.radiusMd
            color: Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary, 0.24)
            border.color: Theme.Tokens.tonalPrimary
            border.width: 1
        }
        Behavior on x { enabled: !Theme.Tokens.reducedMotion; NumberAnimation { duration: Theme.Tokens.motionSurface; easing.type: Easing.OutCubic } }
        Behavior on width { enabled: !Theme.Tokens.reducedMotion; NumberAnimation { duration: Theme.Tokens.motionSurface; easing.type: Easing.OutCubic } }
    }

    Flickable {
        id: scroller
        anchors.fill: parent
        clip: true
        contentWidth: contents.implicitWidth + root.railInset * 2
        contentHeight: height
        // The scroller decides whether it is *interactive*, not whether it is
        // *visible*. `visible: contentWidth > width` hid the whole workspace
        // strip whenever the content happened to fit — which is the normal
        // case on a laptop — so the bar showed no workspaces at all.
        interactive: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        pressDelay: 80
        onWidthChanged: Qt.callLater(root.revealActive)

        RowLayout {
            id: contents
            x: root.railInset
            width: implicitWidth
            spacing: Theme.Tokens.scaled(2)
            height: scroller.height

            Repeater {
                id: workspaceRepeater
                model: root.entries

                delegate: Local.WorkspacePill {
                    required property var modelData
                    required property int index

                    workspaceName: String(modelData)
                    isActive: root.presentation(modelData).active
                    isOccupied: root.presentation(modelData).occupied
                    isUrgent: root.presentation(modelData).urgent
                    hasActiveWindow: root.presentation(modelData).hasActiveWindow
                    activeApp: root.presentation(modelData).activeApp
                    activeTitle: root.presentation(modelData).activeTitle

                    Component.onCompleted: if (isActive) Qt.callLater(root.revealActive)
                    onIsActiveChanged: if (isActive) Qt.callLater(root.revealActive)
                    onWidthChanged: if (isActive) Qt.callLater(root.revealActive)

                    hoverSource: function (name, isHovered, pill) {
                        if (isHovered) {
                            root.hoveredPill = pill;
                            root.hoveredWorkspace = name;
                            var out = [];
                            var windows = root.hyprland && root.hyprland.windows ? root.hyprland.windows : [];
                            for (var i = 0; i < windows.length; i++) {
                                var client = windows[i];
                                if (!client) continue;
                                var ws = client.workspace;
                                var wsName = ws && typeof ws === "object"
                                    ? String(ws.name !== undefined && ws.name !== null ? ws.name : ws.id)
                                    : String(ws === undefined || ws === null ? "" : ws);
                                if (wsName === String(name)) out.push(client);
                            }
                            root.hoveredWindows = out;
                        } else if (root.hoveredPill === pill) {
                            root.hoveredPill = null;
                            root.hoveredWorkspace = "";
                            root.hoveredWindows = [];
                        }
                        root.hovered(name, isHovered, pill);
                    }
                    onActivated: function (name) { root.activated(name); }
                    onCycled: function (direction) { root.cycled(direction); }
                }
            }
        }
    }

    Local.WorkspaceHoverPreview {
        target: root.hoveredPill
        screen: root.screen
        workspaceName: root.hoveredWorkspace
        windows: root.previewWindows
        active: root.hoveredPill !== null && root.hoveredWorkspace !== ""
    }
}
