import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../../theme" as Theme
import "../../components" as Components
import "." as Local
import "AtlasHistory.js" as AtlasHistory
import "AtlasLayout.js" as AtlasLayout
import "KeybindParser.js" as KeybindParser

PanelWindow {
    id: root

    required property var coordinator
    required property var hyprlandModel

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    property bool previewsActive: false
    property var focusHistory: []

    // ── Keybind HUD (Super+? / "?" inside Atlas) ──
    // Parsed from hypr/conf/*.lua, tmux.conf and nvim keymaps.lua on open, so
    // the HUD always reflects the live configuration rather than a stale list.
    property string mode: "workspace"       // workspace | keybinds
    property string pendingOpenMode: ""     // consumed by open()
    property var keybinds: []
    property bool keybindBusy: false
    property bool keybindScanStarted: false
    property string keybindError: ""
    property string keybindFilter: ""
    property int keybindSelected: 0
    readonly property var filteredKeybinds: {
        var out = [];
        for (var i = 0; i < root.keybinds.length; i++) {
            if (KeybindParser.matches(root.keybinds[i], root.keybindFilter))
                out.push(root.keybinds[i]);
        }
        return out;
    }
    readonly property string repoRootPath: {
        var url = String(Qt.resolvedUrl("../../../../"));
        if (url.indexOf("file://") === 0) url = url.slice(7);
        return decodeURIComponent(url).replace(/\/$/, "");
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
    WlrLayershell.namespace: "noxflow-atlas"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: lifecycle.active
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Behavior on openProgress {
        NumberAnimation {
            duration: lifecycle.animDuration
            easing.type: lifecycle.easingType
        }
    }

    function open() {
        if (root.pendingOpenMode === "keybinds") {
            root.pendingOpenMode = "";
            root.openKeybinds();
            return;
        }
        root.pendingOpenMode = "";
        lifecycle.open();
        Qt.callLater(selectFocusedWorkspace);
    }
    function openKeybinds() {
        root.pendingOpenMode = "";
        mode = "keybinds";
        lifecycle.open();
        scanKeybinds();
        Qt.callLater(function() { if (keybindSearch) keybindSearch.forceActiveFocus(); });
    }
    function close() { lifecycle.requestClose("close"); }
    function toggle() {
        if (lifecycle.active) close();
        else open();
    }
    function toggleAtlasHud() {
        if (root.mode === "keybinds" && lifecycle.interactive) {
            root.close();
            return;
        }
        root.openKeybinds();
    }
    function toggleMode() {
        if (root.mode === "keybinds") {
            root.mode = "workspace";
            Qt.callLater(selectFocusedWorkspace);
        } else {
            root.mode = "keybinds";
            if (!root.keybindScanStarted) root.scanKeybinds();
            Qt.callLater(function() { if (keybindSearch) keybindSearch.forceActiveFocus(); });
        }
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    property Components.Command keybindScanner: Components.Command {
        label: "Parse live keybinds"
        onStarted: { root.keybindBusy = true; root.keybindError = ""; }
        onExited: function(code) {
            root.keybindBusy = false;
            if (code !== 0) {
                root.keybindError = root.keybindScanner.failureText();
                return;
            }
            root.keybinds = KeybindParser.parseBundle(root.keybindScanner.output);
            root.keybindSelected = 0;
        }
    }

    function scanKeybinds() {
        if (keybindScanner.running) return;
        keybindScanStarted = true;
        keybindError = "";
        var home = Quickshell.env("HOME") || "";
        var repo = root.repoRootPath;
        var script = [
            'emit() { [ -f "$1" ] || return 0; printf "@@FILE:%s\\n" "$2"; cat "$1"; printf "\\n"; }',
            'for f in ' + shellQuote(repo + "/hypr/conf") + '/*.lua; do '
                + 'emit "$f" "hypr/$(basename "$f")"; done',
            'if [ ! -e ' + shellQuote(repo + "/hypr/conf") + ' ]; then '
                + 'for f in "$HOME/.config/hypr/conf"/*.lua; do '
                + 'emit "$f" "hypr/$(basename "$f")"; done; fi',
            'emit "$HOME/.tmux.conf" "tmux.conf"',
            'emit "$HOME/.config/tmux/tmux.conf" "tmux.conf"',
            'emit ' + shellQuote(repo + "/tmux/tmux.conf") + ' "tmux.conf"',
            'emit "$HOME/.config/nvim/lua/noxflow/core/keymaps.lua" "nvim/keymaps.lua"',
            'emit ' + shellQuote(repo + "/nvim/lua/noxflow/core/keymaps.lua") + ' "nvim/keymaps.lua"'
        ].join("; ");
        keybindScanner.run(["sh", "-c", script]);
    }

    function selectFocusedWorkspace() {
        var focusedWorkspace = Hyprland.focusedWorkspace;
        var focusedId = focusedWorkspace && focusedWorkspace.id !== undefined
            ? Number(focusedWorkspace.id) : NaN;
        for (var i = 0; i < workspaceGrid.count; i++) {
            var card = workspaceGrid.itemAtIndex(i);
            if (!card || !card.workspace) continue;
            var workspaceId = card.workspace.id !== undefined ? Number(card.workspace.id) : NaN;
            var isFocused = card.workspace === focusedWorkspace
                || (!isNaN(focusedId) && !isNaN(workspaceId) && workspaceId === focusedId)
                || card.workspace.focused === true;
            if (isFocused) {
                workspaceGrid.currentIndex = i;
                workspaceGrid.positionViewAtIndex(i, GridView.Contain);
                card.forceActiveFocus();
                return;
            }
        }
        // During the opening transition GridView may not have instantiated
        // its delegates yet. Keep the selection pending until onOpened retries.
        if (focusedWorkspace) return;
        if (workspaceGrid.count > 0) {
            workspaceGrid.currentIndex = 0;
            if (workspaceGrid.currentItem) workspaceGrid.currentItem.forceActiveFocus();
        }
    }

    function stepWorkspace(delta) {
        if (delta === 0) { close(); return; }
        if (workspaceGrid.count === 0) return;
        var next = workspaceGrid.currentIndex + delta;
        if (next < 0) next = workspaceGrid.count - 1;
        if (next >= workspaceGrid.count) next = 0;
        workspaceGrid.currentIndex = next;
        workspaceGrid.positionViewAtIndex(next, GridView.Contain);
        Qt.callLater(function() {
            if (workspaceGrid.currentItem) workspaceGrid.currentItem.forceActiveFocus();
        });
    }

    function normalizeAddress(address) {
        var value = String(address || "").trim().toLowerCase();
        if (value === "") return "";
        if (value.indexOf("0x") !== 0) value = "0x" + value;
        if (!/^0x[0-9a-f]+$/.test(value)) return "";
        var hex = value.slice(2).replace(/^0+/, "");
        return "0x" + (hex === "" ? "0" : hex);
    }

    function focusWindow(client) {
        if (!client || !client.address) return;
        var address = normalizeAddress(client.address);
        if (address === "") return;
        if (client.workspace && client.workspace.id !== undefined)
            Hyprland.dispatch("workspace " + Number(client.workspace.id));
        Hyprland.dispatch("focuswindow address:" + address);
        close();
    }

    function findWindow(address) {
        var wanted = normalizeAddress(address);
        if (wanted === "") return null;
        var clients = Hyprland.toplevels && Hyprland.toplevels.values
            ? Hyprland.toplevels.values : [];
        for (var i = 0; i < clients.length; i++) {
            var client = clients[i];
            if (client && normalizeAddress(client.address) === wanted)
                return client;
        }
        return null;
    }

    function focusRecent(entry) {
        var client = entry ? findWindow(entry.address) : null;
        if (client) focusWindow(client);
    }

    function rememberFocusedWindow(window) {
        focusHistory = AtlasHistory.record(focusHistory, window);
    }

    function moveWindow(address, workspace) {
        if (!workspace || workspace.id === undefined || !/^0x[0-9a-f]+$/i.test(address)) return;
        Hyprland.dispatch("movetoworkspacesilent " + Number(workspace.id)
            + ",address:" + address);
    }

    function openKeybindEntry(entry) {
        if (!entry) return;
        // Copy the key sequence so it can be pasted into a cheatsheet or prompt.
        if (entry.keys) {
            copyKeybindProcess.stdinEnabled = true;
            copyKeybindProcess.run(["wl-copy"]);
            Qt.callLater(function() {
                if (copyKeybindProcess.running) {
                    copyKeybindProcess.process.write(String(entry.keys));
                    copyKeybindProcess.stdinEnabled = false;
                }
            });
        }
    }
    property Components.Command copyKeybindProcess: Components.Command {
        label: "Copy keybinding"
    }
    function moveKeybind(delta) {
        if (root.filteredKeybinds.length === 0) return;
        root.keybindSelected = Math.max(0, Math.min(root.filteredKeybinds.length - 1,
            root.keybindSelected + delta));
        keybindList.positionViewAtIndex(root.keybindSelected, ListView.Contain);
    }

    FocusScope {
        id: focusRoot
        anchors.fill: parent
        focus: lifecycle.interactive
        Keys.onEscapePressed: root.close()
        Keys.onTabPressed: {
            if (root.mode === "keybinds") return;
            root.stepWorkspace(1);
        }
        Keys.onBacktabPressed: {
            if (root.mode === "keybinds") return;
            root.stepWorkspace(-1);
        }
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Question || event.key === Qt.Key_F1) {
                root.toggleMode();
                event.accepted = true;
            } else if (root.mode === "keybinds") {
                if (event.key === Qt.Key_Down) { root.moveKeybind(1); event.accepted = true; }
                else if (event.key === Qt.Key_Up) { root.moveKeybind(-1); event.accepted = true; }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.openKeybindEntry(root.filteredKeybinds[root.keybindSelected]);
                    event.accepted = true;
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.Tokens.surfaceSurfaceCanvas
            opacity: root.openProgress
        }

        ColumnLayout {
            id: atlasLayout
            anchors.fill: parent
            anchors.leftMargin: Math.max(Theme.Tokens.scaled(28), parent.width * 0.06)
            anchors.rightMargin: Math.max(Theme.Tokens.scaled(28), parent.width * 0.06)
            anchors.topMargin: Math.max(Theme.Tokens.scaled(24), parent.height * 0.055)
            anchors.bottomMargin: Math.max(Theme.Tokens.scaled(24), parent.height * 0.055)
            spacing: Theme.Tokens.scaled(22)
            opacity: root.openProgress
            scale: 0.985 + root.openProgress * 0.015
            transformOrigin: Item.Center

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.scaled(18)

                ColumnLayout {
                    spacing: 0
                    Text {
                        text: "NOX / ATLAS"
                        color: Theme.Tokens.tonalSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                        font.letterSpacing: Theme.Tokens.scaled(1.4)
                    }
                    Text {
                        text: "Your work, in view."
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.scaled(32)
                        font.bold: true
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    Layout.preferredHeight: Theme.Tokens.scaled(30)
                    Layout.alignment: Qt.AlignVCenter
                    radius: Theme.Tokens.radiusPill
                    color: root.mode === "keybinds"
                        ? Theme.Tokens.tonalPrimaryContainer
                        : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.7)
                    border.color: root.mode === "keybinds"
                        ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
                    border.width: 1
                    implicitWidth: keybindToggleLabel.implicitWidth + Theme.Tokens.spacingLg
                    Text {
                        id: keybindToggleLabel
                        anchors.centerIn: parent
                        text: "\uF11C  Keybinds  ?"
                        color: root.mode === "keybinds"
                            ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                    TapHandler { onTapped: root.toggleMode() }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }

                Text {
                    text: root.mode === "keybinds"
                        ? "↑ ↓ browse     ↵ copy keys     ? back     Esc close"
                        : "↑ ↓ ← → choose a window     Tab next space     ↵ focus     ? keybinds     Esc close"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                    horizontalAlignment: Text.AlignRight
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.Tokens.scaled(8)
                visible: root.focusHistory.length > 0

                Text {
                    text: "RECENT FOCUS"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.bold: true
                }

                Repeater {
                    model: root.focusHistory
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool available: root.findWindow(modelData.address) !== null
                        implicitWidth: Math.min(Theme.Tokens.scaled(250), recentLabel.implicitWidth + Theme.Tokens.scaled(22))
                        height: Theme.Tokens.scaled(30)
                        radius: Theme.Tokens.radiusSm
                        color: Theme.Tokens.surfaceSurface2
                        border.color: Theme.Tokens.outlineSubtle
                        opacity: available ? 1 : 0.45

                        Text {
                            id: recentLabel
                            anchors.fill: parent
                            anchors.leftMargin: Theme.Tokens.scaled(10)
                            anchors.rightMargin: Theme.Tokens.scaled(10)
                            text: modelData.app + " · " + (modelData.title || "Untitled")
                            color: Theme.Tokens.textSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                        }

                        TapHandler {
                            enabled: parent.available
                            onTapped: root.focusRecent(modelData)
                        }
                        HoverHandler {
                            enabled: parent.available
                            cursorShape: Qt.PointingHandCursor
                        }
                    }
                }

                Item { Layout.fillWidth: true }
            }

            Rectangle {
                Layout.fillWidth: true
                    Layout.preferredHeight: 1
                color: Theme.Tokens.outlineSubtle
            }

            // ── Keybind HUD ──
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.Tokens.spacingSm
                visible: root.mode === "keybinds"

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.Tokens.spacingSm

                    Components.TextField {
                        id: keybindSearch
                        Layout.fillWidth: true
                        label: ""
                        placeholderText: "Filter keybinds (source, key, description)\u2026"
                        text: root.keybindFilter
                        onTextChanged: { root.keybindFilter = text; root.keybindSelected = 0; }
                        Keys.onEscapePressed: root.toggleMode()
                    }

                    Text {
                        visible: root.keybindBusy
                        text: "Parsing\u2026"
                        color: Theme.Tokens.textMuted
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                    Text {
                        visible: !root.keybindBusy && root.keybinds.length > 0
                        text: root.filteredKeybinds.length + " / " + root.keybinds.length
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.keybindError !== ""
                    text: root.keybindError
                    color: Theme.Tokens.stateDanger
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    wrapMode: Text.Wrap
                }

                ListView {
                    id: keybindList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: Theme.Tokens.scaled(4)
                    model: root.filteredKeybinds
                    currentIndex: root.keybindSelected
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: keybindList.width
                        height: Theme.Tokens.scaled(40)
                        radius: Theme.Tokens.radiusSm
                        color: index === root.keybindSelected
                            ? Theme.Tokens.tonalPrimaryContainer
                            : index % 2 === 0
                                ? Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, 0.55)
                                : "transparent"
                        border.color: index === root.keybindSelected
                            ? Theme.Tokens.tonalPrimary : "transparent"
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.Tokens.spacingMd
                            anchors.rightMargin: Theme.Tokens.spacingMd
                            spacing: Theme.Tokens.spacingMd

                            Rectangle {
                                Layout.preferredWidth: Math.min(Theme.Tokens.scaled(280),
                                    Math.max(Theme.Tokens.scaled(110), keyLabel.implicitWidth + Theme.Tokens.spacingMd))
                                height: Theme.Tokens.scaled(26)
                                radius: Theme.Tokens.radiusXs
                                color: Theme.Tokens.surfaceSurfaceContainerHighest
                                Text {
                                    id: keyLabel
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, parent.width - Theme.Tokens.scaled(8))
                                    text: modelData.keys
                                    color: index === root.keybindSelected
                                        ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.tonalPrimary
                                    font.family: Theme.Tokens.iconFont
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    elide: Text.ElideRight
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: modelData.description
                                color: index === root.keybindSelected
                                    ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textPrimary
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelMedium
                                elide: Text.ElideRight
                            }
                            Text {
                                text: modelData.source
                                color: index === root.keybindSelected
                                    ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textMuted
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                            }
                        }
                        TapHandler {
                            onTapped: {
                                root.keybindSelected = index;
                                root.openKeybindEntry(modelData);
                            }
                        }
                        HoverHandler {
                            cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: if (hovered) root.keybindSelected = index
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: !root.keybindBusy && root.filteredKeybinds.length === 0
                        text: root.keybinds.length === 0 ? "No keybinds parsed" : "No matching keybinds"
                        color: Theme.Tokens.textMuted
                        font.family: Theme.Tokens.typographyDisplayFamily
                        font.pixelSize: Theme.Tokens.typographyTitleMedium
                    }
                }
            }

            GridView {
                id: workspaceGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.mode === "workspace"
                clip: true
                model: Hyprland.workspaces
                readonly property var gridMetrics: AtlasLayout.computeGrid(
                    workspaceGrid.count, width, height,
                    Theme.Tokens.scaled(360), Theme.Tokens.scaled(260), 4)
                readonly property int adaptiveColumns: workspaceGrid.count <= 1
                    ? 1 : gridMetrics.columns
                cellWidth: gridMetrics.cellWidth
                cellHeight: gridMetrics.cellHeight
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                keyNavigationEnabled: false
                currentIndex: -1
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                onCurrentIndexChanged: {
                    if (currentIndex >= 0) positionViewAtIndex(currentIndex, GridView.Contain);
                    if (currentItem && lifecycle.active)
                        Qt.callLater(function() { if (workspaceGrid.currentItem) workspaceGrid.currentItem.forceActiveFocus(); });
                }

                delegate: Local.AtlasWorkspace {
                    required property var modelData
                    required property int index
                    workspace: modelData
                    workspaceIndex: index
                    overviewOpen: root.previewsActive
                    width: workspaceGrid.cellWidth - Theme.Tokens.scaled(8)
                    height: workspaceGrid.cellHeight - Theme.Tokens.scaled(8)
                    selected: index === workspaceGrid.currentIndex
                    onActivateWindow: function(client) { root.focusWindow(client); }
                    onMoveWindow: function(address, targetWorkspace) { root.moveWindow(address, targetWorkspace); }
                    onRequestWorkspaceStep: function(delta) { root.stepWorkspace(delta); }
                    Component.onCompleted: {
                        if (workspace.focused && lifecycle.active) {
                            workspaceGrid.currentIndex = index;
                            forceActiveFocus();
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: workspaceGrid.count === 0
                    text: "No workspaces available"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyDisplayFamily
                    font.pixelSize: Theme.Tokens.typographyTitleLarge
                }
            }
        }
    }

    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() {
            if (lifecycle.active) Qt.callLater(root.selectFocusedWorkspace);
        }
    }

    Connections {
        target: root.hyprlandModel ? root.hyprlandModel : null
        ignoreUnknownSignals: true
        function onActiveWindowChanged() {
            if (root.hyprlandModel) root.rememberFocusedWindow(root.hyprlandModel.activeWindow);
        }
    }

    Connections {
        target: lifecycle
        function onOpened() {
            root.previewsActive = root.mode === "workspace";
            if (root.hyprlandModel) root.rememberFocusedWindow(root.hyprlandModel.activeWindow);
            if (root.mode === "keybinds") root.scanKeybinds();
            else Qt.callLater(root.selectFocusedWorkspace);
        }
        function onClosing() { root.previewsActive = false; }
        function onClosed() {
            root.previewsActive = false;
            root.mode = "workspace";
            root.keybindFilter = "";
        }
    }

    Component.onCompleted: root.coordinator.registerModal(root)
    Component.onDestruction: root.coordinator.unregisterModal(root)
}
