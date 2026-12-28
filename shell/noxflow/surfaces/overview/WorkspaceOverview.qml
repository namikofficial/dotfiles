// WorkspaceOverview — live 60fps ScreencopyView workspace overview and the
// Alt+Tab window switcher in one overlay.
//
// Super+Tab opens the workspace overview; Alt+Tab opens the recency-ordered
// switcher (mode: "alttab"). Every thumbnail is a live ScreencopyView bound to
// the Hyprland toplevel's wayland surface, so the cards show real-time video
// instead of stale still frames. No compositor plugin is involved.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "../../theme" as Theme
import "../../components" as Components
import "." as Local

PanelWindow {
    id: root

    property var coordinator: null
    property var hyprland: null
    property var hyprlandModel: null
    property string mode: "overview"         // overview | alttab
    property bool overviewActive: false
    property var recentAddresses: []
    property string selectedAddress: ""

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress {
        NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType }
    }

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusiveZone: 0
    aboveWindows: true
    color: "transparent"
    visible: lifecycle.active
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "noxflow-overview"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: lifecycle.active
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    readonly property var allToplevels: Hyprland.toplevels && Hyprland.toplevels.values
        ? Hyprland.toplevels.values : []
    readonly property var allWorkspaces: Hyprland.workspaces && Hyprland.workspaces.values
        ? Hyprland.workspaces.values : []

    readonly property var overviewWindows: {
        var wins = [];
        var list = root.allWorkspaces.slice(0);
        list.sort(function(a, b) { return Number(a.id) - Number(b.id); });
        for (var i = 0; i < list.length; i++) {
            var ws = list[i];
            if (ws.id < 0 || String(ws.name || "").indexOf("special") === 0) continue;
            var toplevels = ws.toplevels && ws.toplevels.values ? ws.toplevels.values : [];
            for (var j = 0; j < toplevels.length; j++) {
                if (toplevels[j]) wins.push(toplevels[j]);
            }
        }
        return wins;
    }

    readonly property var altTabWindows: {
        var wins = [];
        var byAddress = {};
        var all = root.allToplevels;
        for (var i = 0; i < all.length; i++) {
            if (all[i] && all[i].address) byAddress[String(all[i].address)] = all[i];
        }
        for (var r = 0; r < root.recentAddresses.length; r++) {
            var entry = byAddress[String(root.recentAddresses[r])];
            if (entry) wins.push(entry);
        }
        for (var a = 0; a < all.length; a++) {
            var w = all[a];
            if (!w || !w.address) continue;
            if (root.recentAddresses.indexOf(String(w.address)) >= 0) continue;
            wins.push(w);
        }
        return wins;
    }

    readonly property var navigationList: root.mode === "alttab"
        ? root.altTabWindows : root.overviewWindows

    function isSelected(client) {
        return client && client.address && String(client.address) === root.selectedAddress;
    }

    function rememberToplevel(client) {
        if (!client || !client.address) return;
        var address = String(client.address);
        var next = [address];
        for (var i = 0; i < root.recentAddresses.length && next.length < 12; i++) {
            if (String(root.recentAddresses[i]) !== address)
                next.push(String(root.recentAddresses[i]));
        }
        root.recentAddresses = next;
    }

    function pickInitialSelection() {
        var list = root.navigationList;
        if (list.length === 0) {
            root.selectedAddress = "";
            return;
        }
        if (root.mode === "alttab") {
            // Prefer the previously focused window when there is one.
            var active = Hyprland.activeToplevel && Hyprland.activeToplevel.address
                ? String(Hyprland.activeToplevel.address) : "";
            for (var i = 0; i < list.length; i++) {
                if (list[i].address && String(list[i].address) !== active) {
                    root.selectedAddress = String(list[i].address);
                    return;
                }
            }
        }
        root.selectedAddress = String(list[0].address || "");
    }

    function selectWindow(client) {
        if (!client || !client.address) return;
        root.selectedAddress = String(client.address);
    }

    function moveSelection(delta) {
        var list = root.navigationList;
        if (list.length === 0) return;
        var index = 0;
        for (var i = 0; i < list.length; i++) {
            if (String(list[i].address) === root.selectedAddress) { index = i; break; }
        }
        index = ((index + delta) % list.length + list.length) % list.length;
        root.selectedAddress = String(list[index].address || "");
        if (root.mode === "alttab") {
            altTabList.positionViewAtIndex(index, ListView.Contain);
        }
    }

    function findSelected() {
        var list = root.navigationList;
        for (var i = 0; i < list.length; i++) {
            if (String(list[i].address) === root.selectedAddress) return list[i];
        }
        return null;
    }

    function focusWindow(client) {
        if (!client || !client.address) return;
        var address = String(client.address);
        if (!/^0x[0-9a-f]+$/i.test(address)) return;
        if (client.workspace && client.workspace.id !== undefined)
            Hyprland.dispatch("workspace " + Number(client.workspace.id));
        Hyprland.dispatch("focuswindow address:" + address);
        root.close();
    }

    function focusWorkspace(workspace) {
        if (!workspace || workspace.id === undefined) return;
        Hyprland.dispatch("workspace " + String(workspace.id));
        root.close();
    }

    function activateSelected() {
        var client = root.findSelected();
        if (client) root.focusWindow(client);
        else root.close();
    }

    function openOverview() {
        root.mode = "overview";
        root.open();
    }
    function openAltTab() {
        root.mode = "alttab";
        root.open();
    }
    function open() {
        lifecycle.open();
        Qt.callLater(function() {
            root.pickInitialSelection();
            focusRoot.forceActiveFocus();
        });
    }
    function close() { lifecycle.requestClose("close"); }
    function toggle() {
        if (lifecycle.active) root.close();
        else root.open();
    }

    FocusScope {
        id: focusRoot
        anchors.fill: parent
        focus: lifecycle.interactive
        Keys.onEscapePressed: root.close()
        Keys.onTabPressed: root.moveSelection(1)
        Keys.onBacktabPressed: root.moveSelection(-1)
        Keys.onReturnPressed: root.activateSelected()
        Keys.onEnterPressed: root.activateSelected()
        Keys.onUpPressed: root.moveSelection(-1)
        Keys.onDownPressed: root.moveSelection(1)
        Keys.onLeftPressed: root.moveSelection(-1)
        Keys.onRightPressed: root.moveSelection(1)
        Keys.onPressed: function(event) {
            if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                var n = event.key - Qt.Key_0;
                var ws = Hyprland.workspaces && Hyprland.workspaces.values
                    ? Hyprland.workspaces.values : [];
                for (var i = 0; i < ws.length; i++) {
                    if (Number(ws[i].id) === n) {
                        root.focusWorkspace(ws[i]);
                        event.accepted = true;
                        return;
                    }
                }
            }
        }

        // Backdrop
        Rectangle {
            anchors.fill: parent
            color: Theme.Tokens.surfaceSurfaceCanvas
            opacity: 0.9 * root.openProgress
        }
        Rectangle {
            anchors.fill: parent
            color: Theme.Tokens.withAlpha(Theme.Tokens.tonalBackground, Theme.Tokens.glassScrimAlpha)
            opacity: root.openProgress
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: Math.max(Theme.Tokens.scaled(28), parent.width * 0.05)
            anchors.rightMargin: Math.max(Theme.Tokens.scaled(28), parent.width * 0.05)
            anchors.topMargin: Math.max(Theme.Tokens.scaled(24), parent.height * 0.05)
            anchors.bottomMargin: Math.max(Theme.Tokens.scaled(24), parent.height * 0.05)
            spacing: Theme.Tokens.scaled(18)
            opacity: root.openProgress
            scale: 0.985 + root.openProgress * 0.015
            transformOrigin: Item.Center

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.spacingLg

                ColumnLayout {
                    spacing: 0
                    Text {
                        text: root.mode === "alttab" ? "NOX / SWITCH" : "NOX / OVERVIEW"
                        color: Theme.Tokens.tonalSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                        font.letterSpacing: Theme.Tokens.scaled(1.4)
                    }
                    Text {
                        text: root.mode === "alttab" ? "Switch window" : "Every workspace, live."
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.scaled(32)
                        font.bold: true
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: root.mode === "alttab"
                        ? "\uF063 \uF062  choose a window     Enter focus     Esc close"
                        : "\uF062 \uF063 \uF060 \uF061  choose a window     1-9 workspace     Enter focus     Esc close"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                    horizontalAlignment: Text.AlignRight
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.Tokens.outlineSubtle
            }

            // ── Overview: workspace cards ──
            Flickable {
                id: overviewScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.mode === "overview"
                clip: true
                contentWidth: width
                contentHeight: overviewFlow.height + Theme.Tokens.spacingLg
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                ScrollBar.vertical: Components.NoxScrollBar { policy: ScrollBar.AsNeeded }

                Flow {
                    id: overviewFlow
                    width: overviewScroll.width - Theme.Tokens.scaled(8)
                    spacing: Theme.Tokens.spacingLg

                    Repeater {
                        model: root.allWorkspaces
                        delegate: Rectangle {
                            id: workspaceCard
                            required property var modelData
                            required property int index

                            readonly property var ws: modelData
                            readonly property var workspaceWindows: ws && ws.toplevels
                                && ws.toplevels.values ? ws.toplevels.values : []
                            readonly property int winCount: workspaceWindows.length
                            readonly property int cols: winCount <= 1 ? 1 : 2
                            readonly property int rows: Math.max(1, Math.ceil(winCount / cols))
                            readonly property bool isSpecial: String(ws.name || "").indexOf("special") === 0
                            readonly property string wsLabel: {
                                if (!ws) return "Workspace";
                                if (ws.name && String(ws.name) !== "") return String(ws.name);
                                return "Workspace " + String(ws.id);
                            }

                            width: Math.min(overviewScroll.width - Theme.Tokens.scaled(8), Theme.Tokens.scaled(860))
                            height: Theme.Tokens.scaled(58) + (winCount > 0
                                ? rows * Theme.Tokens.scaled(184) + Theme.Tokens.scaled(16)
                                : Theme.Tokens.scaled(120))
                            radius: Theme.Tokens.radiusLg
                            color: Theme.Tokens.glass(Theme.Tokens.surfaceCard, 0.82)
                            border.color: ws && ws.focused
                                ? Theme.Tokens.tonalPrimary
                                : Theme.Tokens.glass(Theme.Tokens.outlineSubtle, Theme.Tokens.glassBorderAlpha)
                            border.width: ws && ws.focused ? 2 : 1
                            clip: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: Theme.Tokens.spacingMd
                                spacing: Theme.Tokens.spacingSm

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.Tokens.spacingSm

                                    Rectangle {
                                        width: Theme.Tokens.scaled(8)
                                        height: width
                                        radius: width / 2
                                        color: workspaceCard.ws && workspaceCard.ws.focused
                                            ? Theme.Tokens.tonalSecondary
                                            : Theme.Tokens.outlineStrong
                                    }
                                    Text {
                                        text: workspaceCard.wsLabel
                                        color: Theme.Tokens.textPrimary
                                        font.family: Theme.Tokens.typographyDisplayFamily
                                        font.pixelSize: Theme.Tokens.typographyTitleMedium
                                        font.bold: true
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        visible: workspaceCard.ws && workspaceCard.ws.focused
                                        text: "CURRENT"
                                        color: Theme.Tokens.tonalSecondary
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        font.bold: true
                                    }
                                    Text {
                                        text: String(workspaceCard.winCount).padStart(2, "0")
                                        color: Theme.Tokens.textMuted
                                        font.family: Theme.Tokens.iconFont
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    }
                                }

                                // Empty workspace
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    visible: workspaceCard.winCount === 0
                                    radius: Theme.Tokens.radiusMd
                                    color: Theme.Tokens.withAlpha(Theme.Tokens.surfaceSurface2, 0.55)
                                    border.color: Theme.Tokens.outlineSubtle
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: "\uF04B  An open space"
                                        color: Theme.Tokens.textMuted
                                        font.family: Theme.Tokens.iconFont
                                        font.pixelSize: Theme.Tokens.typographyLabelMedium
                                    }
                                    TapHandler {
                                        onTapped: root.focusWorkspace(workspaceCard.ws)
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }

                                // Live window thumbnails
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: Theme.Tokens.scaled(10)
                                    visible: workspaceCard.winCount > 0

                                    Repeater {
                                        model: workspaceCard.workspaceWindows
                                        delegate: Local.WindowThumb {
                                            required property var modelData
                                            required property int index
                                            client: modelData
                                            live: root.overviewActive && root.mode === "overview"
                                                && workspaceCard.visible
                                            selected: root.isSelected(modelData)
                                            width: (workspaceCard.width - Theme.Tokens.scaled(24)
                                                - Theme.Tokens.scaled(10) * (workspaceCard.cols - 1))
                                                / workspaceCard.cols
                                            height: Theme.Tokens.scaled(174)
                                            onActivated: function(client) { root.focusWindow(client); }
                                            onHoveredChanged: {
                                                if (hovered) root.selectWindow(modelData);
                                            }
                                        }
                                    }
                                }
                            }

                        }
                    }
                }
            }

            // ── Alt+Tab: recency-ordered live strip ──
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.mode === "alttab"

                ListView {
                    id: altTabList
                    anchors.centerIn: parent
                    width: Math.min(parent.width, Theme.Tokens.scaled(1160))
                    height: Math.min(parent.height, Theme.Tokens.scaled(240))
                    orientation: ListView.Horizontal
                    spacing: Theme.Tokens.scaled(14)
                    clip: true
                    model: root.altTabWindows
                    boundsBehavior: Flickable.StopAtBounds
                    currentIndex: {
                        for (var i = 0; i < root.altTabWindows.length; i++)
                            if (String(root.altTabWindows[i].address) === root.selectedAddress) return i;
                        return 0;
                    }
                    delegate: Local.WindowThumb {
                        required property var modelData
                        required property int index
                        width: Theme.Tokens.scaled(300)
                        height: Theme.Tokens.scaled(200)
                        client: modelData
                        live: root.overviewActive && root.mode === "alttab"
                        selected: root.isSelected(modelData)
                        onActivated: function(client) { root.focusWindow(client); }
                        onHoveredChanged: if (hovered) root.selectWindow(modelData)
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.altTabWindows.length === 0
                        text: "No open windows"
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.typographyTitleLarge
                    }
                }
            }
        }
    }

    Connections {
        target: Hyprland
        function onActiveToplevelChanged() {
            root.rememberToplevel(Hyprland.activeToplevel);
        }
    }

    Connections {
        target: lifecycle
        function onOpened() {
            root.overviewActive = true;
            root.rememberToplevel(Hyprland.activeToplevel);
            Qt.callLater(function() {
                root.pickInitialSelection();
                focusRoot.forceActiveFocus();
            });
        }
        function onClosing() { root.overviewActive = false; }
        function onClosed() {
            root.overviewActive = false;
            root.mode = "overview";
        }
    }

    Component.onCompleted: {
        if (root.coordinator) root.coordinator.registerModal(root);
    }
    Component.onDestruction: {
        if (root.coordinator) root.coordinator.unregisterModal(root);
    }
}
