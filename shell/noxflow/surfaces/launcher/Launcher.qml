// Nox Command — one searchable desktop canvas, opened with Super+Space.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Widgets
import "../../theme" as Theme
import "../../config" as Config
import "../../components" as Components
import "../../CommandHistory.js" as CommandHistory
import "../atlas/KeybindParser.js" as KeybindParser

Item {
    id: root

    readonly property string dotfilesRoot: Quickshell.env("NOXFLOW_DOTFILES_ROOT") || ""
    required property var noxd
    required property var hyprland
    property var clipboardModel: null
    // Shared AI client owned by shell.qml. Configured from noxd settings; this
    // surface no longer reads NOXFLOW_AI_* or holds its own XHR.
    property var aiClient: null

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress { NumberAnimation { duration: lifecycle.animDuration; easing.type: lifecycle.easingType } }
    signal requestCaptureAfterClose()

    // Shell-local window focus. The launcher "Windows" mode lists hyprland
    // clients and activating one focuses it. There is no typed daemon action
    // for window focus — the daemon's hyprland provider publishes state but
    // does not own focus dispatch, and the noxd Action enum has no
    // `window_focus` variant. Dispatch directly via hyprctl.
    property Components.Command windowFocusProcess: Components.Command {
        label: "Focus window"
    }
    function focusWindowByAddress(address) {
        var addr = String(address || "").trim();
        if (!addr) return;
        // hyprctl rejects malformed addresses; only accept hex digits.
        if (!/^0x[0-9a-fA-F]+$/.test(addr)) return;
        windowFocusProcess.run(["hyprctl", "dispatch", "focuswindow", "address:" + addr]);
    }

    property int activeMode: 0
    property string searchText: ""
    // Prefix modes: all, commands (>), projects (@), tmux (#), tabs (/),
    // timer (!timer), calc (=), icons (:), keybinds (?) and ai (??).
    property string activePrefix: "all"
    property bool showModes: false
    property string activeQuery: ""
    property string modeNotice: ""
    property var filteredResults: []
    property int selectedIndex: 0
    readonly property var selectedResult: selectedIndex >= 0 && selectedIndex < filteredResults.length
        ? filteredResults[selectedIndex] : null
    property bool launchBusy: false
    property string launchError: ""
    property string launchTarget: ""
    property var recentCommandKeys: []
    property var queuedHistoryKeys: []
    property bool historyReady: false
    property bool historyWriteAgain: false
    property string pendingHistoryKey: ""
    // Context-aware mode caches (recent screenshots, tmux sessions, Chrome
    // tabs reported by nox-browser-bridge, and parsed keybinds).
    property var screenshotCache: []
    property bool screenshotScanStarted: false
    property var tmuxSessions: []
    property bool tmuxScanStarted: false
    property var chromeTabCache: []
    property bool chromeTabsScanStarted: false
    property string chromeTabsError: ""
    property var keybindCache: []
    property bool keybindScanStarted: false
    property string keybindError: ""
    readonly property string launcherHistoryPath: {
        var stateHome = Quickshell.env("XDG_STATE_HOME") || ""
        if (stateHome === "") stateHome = (Quickshell.env("HOME") || "") + "/.local/state"
        return stateHome + "/noxflow/launcher-history.json"
    }
    property Components.Command historyReader: Components.Command {
        label: "Read recent commands"
        onExited: function(exitCode) {
            var loaded = []
            if (exitCode === 0) {
                try {
                    var payload = JSON.parse(root.historyReader.output || "{}")
                    if (payload.schemaVersion === 1 && Array.isArray(payload.commands))
                        loaded = payload.commands
                } catch (e) { loaded = [] }
            }
            root.recentCommandKeys = CommandHistory.normalize(root.queuedHistoryKeys.concat(loaded))
            root.queuedHistoryKeys = []
            root.historyReady = true
            if (root.recentCommandKeys.length > 0) root.writeRecentCommands()
            root.filterResults()
        }
    }
    property Components.Command historyWriter: Components.Command {
        label: "Save recent commands"
        onExited: function(exitCode) {
            if (exitCode !== 0) console.warn(root.historyWriter.failureText())
            if (root.historyWriteAgain) {
                root.historyWriteAgain = false
                root.writeRecentCommands()
            }
        }
    }
    property Components.Command launchProcess: Components.Command {
        label: "Launch"
        onStarted: { root.launchBusy = true; root.launchError = "" }
        onExited: function(exitCode) {
            root.launchBusy = false
            if (exitCode === 0) {
                root.recordRecentKey(root.pendingHistoryKey)
                root.pendingHistoryKey = ""
                lifecycle.requestClose("action")
                return
            }
            root.pendingHistoryKey = ""
            // stderr is kept by Command, so the banner names the real cause.
            root.launchError = root.launchProcess.failureText();
            searchField.forceActiveFocus()
        }
    }
    property Components.Command copyResultProcess: Components.Command {
        label: "Copy calculation result"
        onExited: function(exitCode) {
            root.launchBusy = false
            if (exitCode === 0) lifecycle.requestClose("action")
            else {
                root.launchError = root.copyResultProcess.failureText()
                searchField.forceActiveFocus()
            }
        }
    }
    property string pendingCopyText: ""
    property Components.Command copyTextProcess: Components.Command {
        label: "Copy text"
        stdinEnabled: true
        onExited: function(exitCode) {
            root.launchBusy = false
            if (exitCode === 0) lifecycle.requestClose("action")
            else {
                root.launchError = root.copyTextProcess.failureText()
                searchField.forceActiveFocus()
            }
        }
    }

    // AI state lives in the shared AiClient; see the adapter below.
    readonly property bool reducedMotion: Theme.Tokens.reducedMotion
    Components.NoxMotion { id: motion; visible: false }

    readonly property var nerdMap: ({
        "firefox":"\uF269","chromium":"\uF268","google-chrome":"\uF268","kitty":"\uF120",
        "alacritty":"\uF120","wezterm":"\uF120","foot":"\uF120","dolphin":"\uF07C",
        "thunar":"\uF07C","nautilus":"\uF07C","code":"\uF121","codium":"\uF121",
        "obsidian":"\uF044","discord":"\uF086","telegram":"\uF086","spotify":"\uF001",
        "gimp":"\uF1FC","blender":"\uF1B2","steam":"\uF1B6","godot":"\uF11B",
        "libreoffice":"\uF15C","keepassxc":"\uF084","bitwarden":"\uF084",
        "vlc":"\uF001","mpv":"\uF001","konsole":"\uF120","gnome-terminal":"\uF120",
        "gedit":"\uF15C","evince":"\uF02D","zathura":"\uF02D","okular":"\uF02D",
        "virt-manager":"\uF108","gparted":"\uF0A0","gnome-disks":"\uF0A0",
        "obs-studio":"\uF030"
    })
    readonly property string defaultIcon: "\u25A3"

    anchors.fill: parent
    visible: lifecycle.active

    Connections {
        target: lifecycle
        function onOpened() {
            resetAi(); launchError = ""; searchText = ""; searchField.text = "";
            activeMode = 0; activePrefix = "all"; activeQuery = ""; modeNotice = ""; showModes = false;
            filteredResults = []; selectedIndex = 0; scanStarted = false;
            screenshotScanStarted = false; tmuxScanStarted = false;
            chromeTabsScanStarted = false; keybindScanStarted = false;
            chromeTabsError = ""; keybindError = "";
            filterResults();
            // The layer-shell window becomes keyboard-interactive in the same
            // frame as this lifecycle signal. Defer focus once so the actual
            // TextInput receives the first typed character without a click.
            Qt.callLater(function() { searchField.focusInput(); });
        }
        // Drop text focus as soon as the close starts: the layer surface loses
        // the keyboard seat when it hides, and a still-focused TextInput makes
        // Qt log "QWaylandTextInputv3::disableSurface ... is focused".
        function onClosing(reason) { searchField.releaseInput(); }
        function onClosed() {
            root.resetAi()
            if (lifecycle.closeReason === "screenshot") root.requestCaptureAfterClose()
        }
    }

    // The inline island host creates this component only when Super+Space is
    // requested. Open its lifecycle from inside the component as well as from
    // the Loader callback so construction order cannot leave a blank card.
    Component.onCompleted: {
        root.historyReader.run(["cat", root.launcherHistoryPath])
        root.open()
    }

    // NoxIsland supplies the launcher card and its pill-to-panel transition.
    // Drawing another card here would stack translucent surfaces and compete
    // with the single command canvas.
    Item {
        anchors.fill: parent
        opacity: lifecycle.openProgress
        Keys.onEscapePressed: lifecycle.requestClose("escape")

        ColumnLayout { anchors.fill: parent; anchors.margins: Theme.Tokens.spacingLg; spacing: Theme.Tokens.spacingMd
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "NOX / COMMAND"
                    color: Theme.Tokens.tonalSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.bold: true
                    font.letterSpacing: Theme.Tokens.scaled(1.2)
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "SEARCH YOUR WORKSPACE"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
            // Search
            Components.TextField { id: searchField; Layout.fillWidth: true; label: ""; showClearButton: true
                focus: lifecycle.active
                placeholderText: root.placeholderFor(root.parsePrefix(root.searchText).prefix)
                onTextChanged: {
                    root.searchText = text
                    root.modeNotice = ""
                    var parsed = root.parsePrefix(text)
                    var wasAiMode = root.activeMode === 5
                    if (parsed.mode === 5) {
                        root.activeMode = 5
                        root.aiQuery = parsed.query
                        if (!wasAiMode && root.aiClient
                                && typeof root.aiClient.checkHealth === "function")
                            root.aiClient.checkHealth(true)
                        else root.ensureAiHealth()
                        if (root.aiQuery === "") {
                            root.resetAi()
                        } else if (!root.aiLoading && root.aiClient
                                && root.aiStatus !== 0
                                && root.aiQuery !== String(root.aiClient.lastQuery || "")) {
                            root.aiClient.reset()
                        }
                    } else {
                        if (wasAiMode) root.resetAi()
                        root.activeMode = 0
                    }
                    root.filterResults()
                }
                onAccepted: root.activateSelected()
                onNavigateUp: root.moveList(-1)
                onNavigateDown: root.moveList(1)
                onNavigateHome: root.selectBoundary(false)
                onNavigateEnd: root.selectBoundary(true)
                escapeClosesParent: true
            }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: root.modeHintText()
                    color: Theme.Tokens.textMuted
                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                    elide: Text.ElideRight
                }
                Components.TextButton {
                    visible: root.activeMode !== 5
                    text: root.showModes ? "Hide modes" : "Search modes"
                    onClicked: root.showModes = !root.showModes
                }
            }
            Flow {
                Layout.fillWidth: true
                visible: root.showModes && root.activeMode !== 5
                spacing: Theme.Tokens.spacingXs
                Repeater {
                    model: root.modeEntries
                    delegate: Components.TextButton {
                        id: modeChip
                        required property var modelData
                        text: modeChip.modelData.label
                        onClicked: root.activateMode(modeChip.modelData)
                    }
                }
            }
            Components.Divider { Layout.fillWidth: true }
            RowLayout {
                Layout.fillWidth: true
                visible: root.statusIsLoading() || root.launchError !== "" || root.scanError !== "" || root.projectScanError !== "" || root.modeNotice !== ""
                spacing: Theme.Tokens.spacingSm
                Text {
                    Layout.fillWidth: true
                    text: root.statusText()
                    color: root.statusIsLoading() ? Theme.Tokens.textMuted : Theme.Tokens.stateDanger
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    wrapMode: Text.WordWrap
                }
                Components.TextButton {
                    visible: (root.scanFailed && !root.scanBusy && root.scanError !== "")
                        || (!root.projectScanBusy && root.projectScanError !== "")
                    text: "Retry"
                    Layout.alignment: Qt.AlignVCenter
                    onClicked: {
                        if (root.projectScanError !== "") {
                            root.projectScanStarted = false
                            root.projectScanError = ""
                            root.scanProjects()
                        } else root.retryScan()
                    }
                }
            }
            // Results area
            Item { Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                // AI panel
                Rectangle { anchors.fill: parent; radius: Theme.Tokens.radiusMd; color: Theme.Tokens.surfaceSurfaceContainer
                    visible: root.activeMode === 5 && (root.aiStatus > 0 || root.aiLoading)
                    ColumnLayout { anchors.fill: parent; anchors.margins: Theme.Tokens.spacingMd; spacing: Theme.Tokens.spacingSm
                        RowLayout { Layout.fillWidth: true; visible: root.aiLoading; spacing: Theme.Tokens.spacingSm
                            Components.LoadingIndicator {}
                            Text { text: "Thinking\u2026"; color: Theme.Tokens.textMuted; font.pixelSize: Theme.Tokens.typographyBodySmall }
                        }
                        Text { Layout.fillWidth: true
                            text: (root.aiEndpoint !== "" ? root.aiEndpoint : "AI endpoint not configured")
                                + " · " + root.aiHealthLabel
                                + (root.aiModel !== "" ? " · " + root.aiModel : "")
                            color: root.aiHealthy ? Theme.Tokens.stateSuccess
                                : root.aiHealthKnown ? Theme.Tokens.stateDanger : Theme.Tokens.textMuted
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            elide: Text.ElideMiddle }
                        Text { Layout.fillWidth: true; visible: root.aiStatus === 3 && root.aiErrorDetail !== ""; text: root.aiErrorDetail; color: Theme.Tokens.stateDanger; font.pixelSize: Theme.Tokens.typographyLabelSmall; wrapMode: Text.WordWrap }
                        Flickable { Layout.fillWidth: true; Layout.fillHeight: true; clip: true; contentHeight: aiText.height; visible: !root.aiLoading && root.aiResponse !== ""
                            Text { id: aiText; width: parent.width; text: root.aiResponse
                                color: root.aiStatus === 3 ? Theme.Tokens.stateDanger : Theme.Tokens.textPrimary
                                font.pixelSize: Theme.Tokens.typographyBodyMedium; wrapMode: Text.WordWrap } }
                        Text { Layout.fillWidth: true; visible: !root.aiLoading && (root.aiStatus === 2 || root.aiStatus === 3); text: "via " + root.aiModel; color: Theme.Tokens.textDisabled; font.pixelSize: Theme.Tokens.typographyLabelSmall; horizontalAlignment: Text.AlignRight }
                    }
                }
                // Empty / loading / error state for the active mode
                Text { anchors.centerIn: parent
                    width: Math.min(parent.width - Theme.Tokens.spacingXl * 2, Theme.Tokens.scaled(560))
                    text: root.emptyStateText()
                    color: root.emptyStateIsError() ? Theme.Tokens.stateDanger : Theme.Tokens.textMuted
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: root.filteredResults.length === 0 && !(root.activeMode === 5 && (root.aiResponse !== "" || root.aiLoading)) }
                // List
                ListView { id: resultsList
                    clip: true
                    anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                    anchors.bottomMargin: compactHints.visible ? compactHints.height + Theme.Tokens.spacingSm : 0
                    anchors.right: parent.right
                    anchors.rightMargin: previewPane.visible ? previewPane.width + Theme.Tokens.spacingMd : 0
                    model: root.filteredResults; currentIndex: root.selectedIndex
                    spacing: Theme.Tokens.spacingXs; visible: !(root.activeMode === 5 && (root.aiResponse !== "" || root.aiLoading))
                    delegate: Item {
                        id: resultDelegate
                        required property int index; required property var modelData
                        width: parent ? parent.width : 0; height: Theme.Tokens.scaled(56)
                        property bool ho: false; property bool pr: false
                        readonly property bool cur: index === root.selectedIndex
                        // Contract A: 15ms/item staggered list entrance.
                        opacity: root.reducedMotion ? 1 : 0
                        Component.onCompleted: if (!root.reducedMotion) enterDelay.start()
                        Timer {
                            id: enterDelay
                            interval: motion.delayFor(resultDelegate.index)
                            repeat: false
                            onTriggered: enterFade.start()
                        }
                        NumberAnimation {
                            id: enterFade
                            target: resultDelegate
                            property: "opacity"
                            from: 0
                            to: 1
                            duration: motion.enterDuration
                            easing.type: Easing.OutCubic
                        }
                        Rectangle { anchors.fill: parent; radius: Theme.Tokens.radiusSm; color: cur ? Theme.Tokens.tonalPrimaryContainer : ho ? Theme.Tokens.surfaceSurfaceContainerHigh : "transparent" }
                        Rectangle { visible: cur; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; width: Theme.Tokens.scaled(3); height: Theme.Tokens.scaled(28); radius: width / 2; color: Theme.Tokens.tonalPrimary }
                        RowLayout { anchors.fill: parent; anchors.margins: Theme.Tokens.spacingSm; spacing: Theme.Tokens.spacingMd
                            Item { Layout.preferredWidth: Theme.Tokens.scaled(28); Layout.preferredHeight: Theme.Tokens.scaled(28)
                                // Plain Image with a bounded sourceSize: IconImage rasterised theme SVGs
                                // at their intrinsic size while its width was still 0 (the
                                // qt.svg.draw "buffer too big" spam), and counted a blank
                                // loading icon as visible, hiding the glyph fallback.
                                Image { id: appIcon; anchors.fill: parent; asynchronous: true; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                                    sourceSize: Qt.size(Theme.Tokens.scaled(56), Theme.Tokens.scaled(56))
                                    source: root.openProgress > 0.5 ? root.iconSource(modelData) : ""; visible: status === Image.Ready }
                                Text { anchors.fill: parent; text: modelData.icon || root.defaultIcon; visible: !appIcon.visible; color: cur ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.tonalPrimary; font.pixelSize: Theme.Tokens.iconMd; font.family: Theme.Tokens.iconFont; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                            }
                            ColumnLayout { Layout.fillWidth: true; spacing: 0
                                Text { text: modelData.title || modelData.name || "Unknown"; color: cur ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textPrimary; font.pixelSize: Theme.Tokens.typographyBodyMedium; font.bold: cur; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: modelData.subtitle || ""; color: cur ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary; font.pixelSize: Theme.Tokens.typographyLabelSmall; elide: Text.ElideRight; visible: text !== "" }
                            }
                            Text { text: modelData.shortcut || ""; color: cur ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textMuted; font.pixelSize: Theme.Tokens.typographyLabelSmall; visible: text !== "" }
                        }
                        TapHandler { onPressedChanged: parent.pr = pressed; onTapped: { root.selectedIndex = index; root.activateSelected() } }
                        HoverHandler { onHoveredChanged: { parent.ho = hovered; if (hovered) root.selectedIndex = index } cursorShape: Qt.PointingHandCursor }
                    }
                }
                Rectangle {
                    id: previewPane
                    anchors.top: parent.top; anchors.right: parent.right; anchors.bottom: parent.bottom
                    width: Theme.Tokens.scaled(220)
                    radius: Theme.Tokens.radiusMd
                    color: Theme.Tokens.surfaceSurfaceContainer
                    visible: parent.width >= Theme.Tokens.scaled(600) && root.activeMode !== 5 && root.selectedResult !== null
                    Accessible.name: root.selectedResult
                        ? "Preview: " + String(root.selectedResult.title || root.selectedResult.name || "Selected action")
                        : "Command preview"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.Tokens.spacingMd
                        spacing: Theme.Tokens.spacingSm

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm
                            Item {
                                Layout.preferredWidth: Theme.Tokens.scaled(36)
                                Layout.preferredHeight: Theme.Tokens.scaled(36)
                                Image {
                                    id: previewIcon
                                    anchors.fill: parent
                                    asynchronous: true
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    sourceSize: Qt.size(Theme.Tokens.scaled(72), Theme.Tokens.scaled(72))
                                    source: root.selectedResult ? root.iconSource(root.selectedResult) : ""
                                    visible: status === Image.Ready
                                }
                                Text {
                                    anchors.fill: parent
                                    text: root.selectedResult ? (root.selectedResult.icon || root.defaultIcon) : root.defaultIcon
                                    visible: !previewIcon.visible
                                    color: Theme.Tokens.tonalPrimary
                                    font.pixelSize: Theme.Tokens.iconLg
                                    font.family: Theme.Tokens.iconFont
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: root.previewActionLabel(root.selectedResult)
                                color: Theme.Tokens.textMuted
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.selectedResult
                                ? String(root.selectedResult.title || root.selectedResult.name || "Selected action")
                                : "Select a command"
                            color: Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.typographyDisplayFamily
                            font.pixelSize: Theme.Tokens.typographyTitleMedium
                            font.bold: true
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            text: root.selectedResult ? String(root.selectedResult.subtitle || "") : ""
                            color: Theme.Tokens.textSecondary
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            wrapMode: Text.Wrap
                            maximumLineCount: 6
                            elide: Text.ElideRight
                        }
                        Components.Divider { Layout.fillWidth: true }
                        Text {
                            Layout.fillWidth: true
                            text: "↑ ↓  Select     Enter  Run\nEsc  Close"
                            color: Theme.Tokens.textMuted
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                    }
                }
                Text {
                    id: compactHints
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    visible: !previewPane.visible && root.activeMode !== 5
                    text: root.selectedResult ? "↑ ↓  Select    Enter  Run    Esc  Close" : "Esc  Close"
                    color: Theme.Tokens.textMuted
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ── AI ──
    // Thin adapter over the shared services/AiClient.qml. The client owns the
    // endpoint, model, generation guard, timeout and endpoint health; this
    // surface only mirrors its state into the UI bindings that already exist.
    // Typing after `??` never sends a request: Enter submits explicitly.
    readonly property bool aiAvailable: !!aiClient && String(aiClient.endpoint || "") !== ""
    readonly property string aiEndpoint: aiClient ? aiClient.endpoint : ""
    readonly property string aiModel: aiClient ? aiClient.model : ""
    readonly property string aiHealthLabel: aiClient ? String(aiClient.healthLabel || "health unknown") : "AI client unavailable"
    readonly property bool aiHealthKnown: aiClient ? aiClient.healthKnown === true : false
    readonly property bool aiHealthy: aiClient ? aiClient.endpointHealthy === true : false
    readonly property bool aiHealthChecking: aiClient ? aiClient.healthChecking === true : false

    property string aiQuery: ""
    readonly property string aiResponse: aiClient ? aiClient.response : ""
    readonly property bool aiLoading: aiClient ? aiClient.loading : false
    readonly property int aiStatus: aiClient ? aiClient.status : 0
    readonly property string aiErrorDetail: aiClient ? aiClient.errorDetail : ""

    function ensureAiHealth() {
        if (!aiClient || typeof aiClient.checkHealth !== "function") return;
        if (!aiClient.healthKnown && !aiClient.healthChecking) aiClient.checkHealth();
    }
    function triggerAiQuery() {
        aiQuery = searchText.trim().replace(/^\?\?\s*/, "");
        if (!aiClient) return
        if (aiQuery === "") { aiClient.reset(); return; }
        aiClient.ask(aiQuery);
    }
    function resetAi() {
        aiQuery = "";
        if (aiClient) aiClient.reset();
    }
    function toggleAiBridgePanel() {
        if (typeof shellRoot === "undefined" || !shellRoot) return false;
        if (typeof shellRoot.toggleAiBridge === "function") return shellRoot.toggleAiBridge();
        if (typeof shellRoot.toggleAiBridgePanel === "function") return shellRoot.toggleAiBridgePanel();
        return false;
    }

    // ── App scanning ──
    property var appCache: []; property bool scanStarted: false; property bool scanBusy: false
    property string scanError: ""
    property var projectCache: []
    property bool projectScanStarted: false
    property bool projectScanBusy: false
    property string projectScanError: ""
    // Retry button visible when last scan failed and we have defaults showing
    property bool scanFailed: false
    property Components.Command desktopScanner: Components.Command {
        label: "Application discovery"
        onStarted: { root.scanBusy = true; root.scanError = "" }
        onExited: function(exitCode) {
            root.scanBusy = false
            if (exitCode === 0 && root.desktopScanner.output) { root.parseDesktopFiles(root.desktopScanner.output); root.scanFailed = false; }
            else if (exitCode !== 0) { root.scanError = root.desktopScanner.failureText(); root.scanFailed = true; }
            else { root.scanError = "No applications were discovered"; root.scanFailed = true; }
            root.filterResults()
        }
    }
    property Components.Command projectScanner: Components.Command {
        label: "Project discovery"
        onStarted: { root.projectScanBusy = true; root.projectScanError = "" }
        onExited: function(exitCode) {
            root.projectScanBusy = false
            if (exitCode !== 0) {
                root.projectScanError = root.projectScanner.failureText()
                root.projectCache = []
            } else {
                try {
                    var payload = JSON.parse(root.projectScanner.output || "{}")
                    root.projectCache = payload.schemaVersion === 1 && Array.isArray(payload.projects)
                        ? payload.projects : []
                    root.projectScanError = ""
                } catch (e) {
                    root.projectCache = []
                    root.projectScanError = "Project registry returned invalid data"
                }
            }
            root.filterResults()
        }
    }
    function scanDesktopFiles() {
        if (desktopScanner.running) return;
        scanStarted = true; scanFailed = false;
        if (!desktopScanner.run([Quickshell.env("HOME") + "/.config/hypr/scripts/launcher.sh", "--list-json"]))
            scanStarted = false;
    }
    function retryScan() { if (desktopScanner.running) return; scanStarted = false; scanError = ""; scanDesktopFiles() }
    function scanProjects() {
        if (projectScanner.running || projectScanStarted) return
        if (!root.dotfilesRoot) return;
        projectScanStarted = true
        if (!projectScanner.run([root.dotfilesRoot + "/setup/project-profile.sh", "list-json"]))
            projectScanStarted = false
    }

    // ── Prefix modes (Launcher 2.0) ──
    function parsePrefix(raw) {
        var text = String(raw || "");
        var trim = text.trim();
        if (trim.indexOf("??") === 0) return { prefix: "ai", query: trim.slice(2).trim(), mode: 5 };
        if (text.charAt(0) === ">") return { prefix: "commands", query: text.slice(1).trim(), mode: 0 };
        if (text.charAt(0) === "@") return { prefix: "projects", query: text.slice(1).trim(), mode: 0 };
        if (text.charAt(0) === "#") return { prefix: "tmux", query: text.slice(1).trim(), mode: 0 };
        if (text.charAt(0) === "/") return { prefix: "tabs", query: text.slice(1).trim(), mode: 0 };
        if (text.charAt(0) === "!") return { prefix: "timer", query: text.slice(1).replace(/^timer\s*/i, "").trim(), mode: 0 };
        if (text.charAt(0) === "=") return { prefix: "calc", query: text.slice(1).trim(), mode: 0 };
        if (text.charAt(0) === ":") return { prefix: "icons", query: text.slice(1).trim(), mode: 0 };
        if (text.charAt(0) === "?") return { prefix: "keybinds", query: text.slice(1).trim(), mode: 0 };
        return { prefix: "all", query: trim, mode: 0 };
    }

    // Visible advanced-mode catalogue. Keys match parsePrefix() prefixes so a
    // chip inserts exactly the character trained users already type.
    readonly property var modeEntries: [
        { prefix: ">", key: "commands", label: "> Commands" },
        { prefix: "@", key: "projects", label: "@ Projects" },
        { prefix: "#", key: "tmux", label: "# Tmux" },
        { prefix: "/", key: "tabs", label: "/ Tabs" },
        { prefix: "!", key: "timer", label: "! Timer" },
        { prefix: "=", key: "calc", label: "= Calc" },
        { prefix: ":", key: "icons", label: ": Icons" },
        { prefix: "?", key: "keybinds", label: "? Keybinds" },
        { prefix: "??", key: "ai", label: "?? AI" }
    ]
    function activateMode(entry) {
        if (!entry) return
        var prefix = String(entry.prefix || "")
        searchField.text = prefix === "??" ? "?? " : prefix
        root.showModes = false
        searchField.focusInput()
    }

    function placeholderFor(prefix) {
        switch (prefix) {
        case "all": return "Search apps, windows, and settings";
        case "ai": return "Ask AI";
        case "timer": return "Enter a duration";
        case "calc": return "Enter an expression";
        default: return "Filter results";
        }
    }

    function statusIsLoading() {
        return root.launchBusy || root.scanBusy || root.projectScanBusy
            || (root.activePrefix === "tmux" && root.tmuxScanner.running)
            || (root.activePrefix === "tabs" && root.chromeTabsScanner.running)
            || (root.activePrefix === "keybinds" && root.keybindScanner.running)
    }
    function statusText() {
        if (root.launchBusy) return "Opening " + root.launchTarget + "\u2026"
        if (root.scanBusy) return "Loading applications\u2026"
        if (root.projectScanBusy) return "Loading project contexts\u2026"
        if (root.activePrefix === "tmux" && root.tmuxScanner.running) return "Loading tmux sessions\u2026"
        if (root.activePrefix === "tabs" && root.chromeTabsScanner.running) return "Loading Chrome tabs\u2026"
        if (root.activePrefix === "keybinds" && root.keybindScanner.running) return "Loading keybinds\u2026"
        return root.launchError || root.scanError || root.projectScanError || root.modeNotice
    }
    function emptyStateText() {
        if (root.activeMode === 5) return "Ask AI — press Enter to send"
        switch (root.activePrefix) {
        case "all":
            if (root.scanBusy) return "Loading applications\u2026"
            if (root.projectScanBusy) return "Loading project contexts\u2026"
            if (root.scanFailed && root.scanError !== "")
                return root.activeQuery !== ""
                    ? "No matches — application scan failed, retry above"
                    : "Applications unavailable — retry above"
            if (root.activeQuery !== "")
                return "No apps, windows, or settings match \u201C" + root.activeQuery + "\u201D"
            return root.scanStarted
                ? "No results — start typing to search apps, windows, and settings"
                : "Start typing to search apps, windows, and settings"
        case "commands":
            return root.activeQuery !== "" ? "No matching commands" : "No commands available"
        case "projects":
            if (root.projectScanBusy) return "Loading project contexts\u2026"
            if (root.projectScanError !== "") return "Project contexts unavailable — retry above"
            if (!root.projectScanStarted) return "Project registry is not configured"
            if (root.activeQuery !== "") return "No matching project contexts"
            if (root.projectCache.length === 0) return "No project contexts are registered in Workbench"
            return "No matching project contexts"
        case "tmux":
            if (root.tmuxScanner.running) return "Loading tmux sessions\u2026"
            if (root.modeNotice !== "") return root.modeNotice
            return root.activeQuery !== "" ? "No matching tmux sessions"
                : root.tmuxSessions.length === 0 ? "No tmux sessions" : "No matching tmux sessions"
        case "tabs":
            if (root.chromeTabsScanner.running) return "Loading Chrome tabs\u2026"
            if (root.chromeTabsError !== "") return root.chromeTabsError
            if (root.modeNotice !== "") return root.modeNotice
            return root.activeQuery !== "" ? "No matching Chrome tabs"
                : root.chromeTabCache.length === 0
                    ? "No Chrome tabs reported by nox-browser-bridge" : "No matching Chrome tabs"
        case "timer":
            return "Type a duration — 25m, 90s, or 1h"
        case "calc":
            return "Type an expression after =, e.g. 2 + 2"
        case "icons":
            return root.activeQuery !== "" ? "No matching icons" : "Type an icon name after :"
        case "keybinds":
            if (root.keybindScanner.running) return "Loading keybinds\u2026"
            if (root.keybindError !== "") return "Keybinds unavailable — " + root.keybindError
            if (root.activeQuery !== "") return "No matching keybinds"
            return root.keybindCache.length === 0 ? "No keybinds found" : "No matching keybinds"
        default:
            return "Start typing to search"
        }
    }
    function emptyStateIsError() {
        if (root.activeMode === 5) return root.aiStatus === 3
        switch (root.activePrefix) {
        case "all": return root.scanFailed && root.scanError !== ""
        case "projects": return root.projectScanError !== ""
        case "tmux": return root.modeNotice !== "" && root.tmuxSessions.length === 0
        case "tabs": return root.chromeTabsError !== ""
        case "keybinds": return root.keybindError !== ""
        default: return false
        }
    }

    function modeHintText() {
        if (root.activeMode === 5) {
            if (!root.aiClient) return "AI client unavailable";
            if (!root.aiAvailable)
                return "AI is not configured — set ai.endpoint in noxd settings";
            if (root.aiLoading)
                return "Asking " + root.aiModel + "… · " + root.aiHealthLabel;
            if (root.aiStatus === 3)
                return "AI error · " + root.aiHealthLabel
                    + (root.aiErrorDetail !== "" ? " · " + root.aiErrorDetail : "");
            if (root.aiStatus === 2)
                return "Ask AI — press Enter to send · " + root.aiModel
                    + " · " + root.aiHealthLabel;
            return "Ask AI — press Enter to send · " + root.aiModel
                + " · " + root.aiHealthLabel;
        }
        if (root.modeNotice !== "") return root.modeNotice;
        switch (root.activePrefix) {
        case "commands":
            return "> Commands · power · monitor · theme · flow · shader · demo · noxctl";
        case "projects":
            return "@ Projects · " + (root.projectScanBusy ? "loading\u2026" : "restore context, editor, terminal, tmux");
        case "tmux":
            return "# Tmux sessions · Enter attaches the session in the terminal";
        case "tabs":
            return "/ Chrome tabs · reported by nox-browser-bridge";
        case "timer":
            return "!timer <duration> · examples: 25m, 90s, 1h · Island Pomodoro";
        case "calc":
            return "= Calculator · Enter copies the result";
        case "icons":
            return ": Nerd Font icons · Enter copies the glyph";
        case "keybinds":
            return "? Keybinds · live from hypr/conf/*.lua, tmux.conf and nvim keymaps.lua";
        default:
            return root.activeQuery === "" && root.hasRecentResults()
                ? "Recent commands first   ·   Apps · Windows · Settings · Actions"
                : "Apps · Windows · Settings · Actions · Calculations";
        }
    }

    function matchesAllTerms(haystack, query) {
        var q = String(query || "").trim().toLowerCase();
        if (q === "") return true;
        var hay = String(haystack || "").toLowerCase();
        var terms = q.split(/\s+/);
        for (var i = 0; i < terms.length; i++)
            if (terms[i] !== "" && hay.indexOf(terms[i]) < 0) return false;
        return true;
    }

    function filterModeResults(items, query, limit) {
        var out = [];
        var max = limit || 60;
        for (var i = 0; i < items.length && out.length < max; i++) {
            var item = items[i];
            if (matchesAllTerms(String(item.title || item.name || "") + " " + String(item.subtitle || ""), query))
                out.push(item);
        }
        return out;
    }

    // ── Recent screenshots ──
    readonly property string picturesDir: {
        var pics = Quickshell.env("XDG_PICTURES_DIR") || "";
        if (pics === "") pics = (Quickshell.env("HOME") || "") + "/Pictures";
        return pics + "/Screenshots";
    }
    property Components.Command screenshotScanner: Components.Command {
        label: "Recent screenshots"
        onExited: function(exitCode) {
            root.screenshotCache = [];
            if (exitCode === 0) {
                var lines = root.screenshotScanner.output.trim().split("\n");
                var rows = [];
                for (var i = 0; i < lines.length; i++) {
                    var line = lines[i];
                    if (!line) continue;
                    var tab = line.indexOf("\t");
                    if (tab < 0) continue;
                    var mtime = parseFloat(line.slice(0, tab));
                    var path = line.slice(tab + 1);
                    if (path !== "") rows.push({ mtime: isNaN(mtime) ? 0 : mtime, path: path });
                }
                rows.sort(function(a, b) { return b.mtime - a.mtime; });
                var out = [];
                for (var r = 0; r < rows.length && r < 10; r++) {
                    var parts = rows[r].path.split("/");
                    var name = parts[parts.length - 1] || "Screenshot";
                    var stamp = new Date(rows[r].mtime * 1000);
                    out.push({
                        title: name,
                        icon: "\uF03E",
                        iconName: "",
                        iconPath: "",
                        subtitle: "Screenshot · " + Qt.formatDateTime(stamp, "MMM d, HH:mm"),
                        action: "open_file",
                        actionParams: { path: rows[r].path }
                    });
                }
                root.screenshotCache = out;
            }
            root.filterResults();
        }
    }
    function scanScreenshots() {
        if (root.screenshotScanStarted || root.screenshotScanner.running) return;
        root.screenshotScanStarted = true;
        root.screenshotScanner.run(["find", root.picturesDir, "-maxdepth", "1", "-type", "f",
            "(", "-iname", "*.png", "-o", "-iname", "*.jpg", "-o", "-iname", "*.jpeg",
            "-o", "-iname", "*.webp", ")", "-printf", "%T@\t%p\n"]);
    }

    // ── Tmux sessions (#) ──
    property Components.Command tmuxScanner: Components.Command {
        label: "Tmux sessions"
        onExited: function(exitCode) {
            var next = [];
            var out = root.tmuxScanner.output.trim();
            if (exitCode === 0 && out !== "") {
                var lines = out.split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i]) continue;
                    var parts = lines[i].split("\t");
                    if (!parts[0]) continue;
                    next.push({
                        name: parts[0],
                        windows: parseInt(parts[1], 10) || 0,
                        attached: parseInt(parts[2], 10) || 0
                    });
                }
                root.modeNotice = next.length === 0 ? "No tmux sessions" : "";
            } else {
                root.modeNotice = "No tmux server or sessions running";
            }
            root.tmuxSessions = next;
            root.filterResults();
        }
    }
    function scanTmux() {
        if (root.tmuxScanStarted || root.tmuxScanner.running) return;
        root.tmuxScanStarted = true;
        root.modeNotice = "";
        root.tmuxScanner.run(["tmux", "list-sessions", "-F",
            "#{session_name}\t#{session_windows}\t#{session_attached}"]);
    }
    function buildTmuxResults() {
        var items = [];
        for (var i = 0; i < root.tmuxSessions.length; i++) {
            var s = root.tmuxSessions[i];
            items.push({
                title: s.name,
                icon: "\uF120",
                subtitle: s.windows + " windows" + (s.attached > 0 ? " · attached" : " · detached"),
                action: "focus_tmux",
                actionParams: { session: s.name }
            });
        }
        return items;
    }

    // ── Chrome tabs (/) via nox-browser-bridge ──
    readonly property string browserCtlPath: (Quickshell.env("HOME") || "")
        + "/Documents/code/nox-browser-bridge/dist/server/ctl.js"
    property Components.Command chromeTabsScanner: Components.Command {
        label: "Chrome tabs"
        onExited: function(exitCode) {
            var next = [];
            root.chromeTabsError = "";
            if (exitCode !== 0) {
                root.chromeTabsError = "nox-browser-bridge is not running";
            } else {
                try {
                    var payload = JSON.parse(root.chromeTabsScanner.output || "{}");
                    var data = payload && payload.result ? payload.result : payload;
                    var seen = {};
                    function pushTab(tabId, title, subtitle, url) {
                        var key = String(tabId !== undefined && tabId !== null ? tabId : title + "|" + url);
                        if (seen[key]) return;
                        seen[key] = true;
                        next.push({
                            title: title || ("Tab " + (tabId !== undefined ? tabId : "")),
                            icon: "\uF268",
                            subtitle: subtitle || (url || "Chrome tab"),
                            action: "focus_chrome_tab",
                            actionParams: { tabId: tabId, url: url || "" }
                        });
                    }
                    if (data && Array.isArray(data.tabs)) {
                        for (var i = 0; i < data.tabs.length; i++) {
                            var t = data.tabs[i] || {};
                            pushTab(t.id !== undefined ? t.id : t.tabId, t.title, t.url, t.url);
                        }
                    }
                    if (data && Array.isArray(data.locks)) {
                        for (var j = 0; j < data.locks.length; j++) {
                            var l = data.locks[j] || {};
                            pushTab(l.tabId, l.tabTitle || l.title,
                                (l.agentName ? "Agent · " + l.agentName : "Chrome tab")
                                + (l.lease ? " · lease" : ""), l.url || "");
                        }
                    }
                    if (data && Array.isArray(data.awaitingHuman)) {
                        for (var k = 0; k < data.awaitingHuman.length; k++) {
                            var a = data.awaitingHuman[k] || {};
                            pushTab(a.tabId, a.reason || a.url || ("Tab " + a.tabId),
                                (a.agentName ? "Waiting · " + a.agentName : "Awaiting human"), a.url || "");
                        }
                    }
                    if (next.length === 0)
                        root.chromeTabsError = data && data.chromeConnected === false
                            ? "Chrome extension is not connected" : "No Chrome tabs reported by the bridge";
                } catch (e) {
                    root.chromeTabsError = "Bridge returned invalid tab data";
                }
            }
            root.chromeTabCache = next;
            root.modeNotice = next.length > 0 ? "" : root.chromeTabsError;
            root.filterResults();
        }
    }
    function scanChromeTabs() {
        if (root.chromeTabsScanStarted || root.chromeTabsScanner.running) return;
        root.chromeTabsScanStarted = true;
        root.modeNotice = "";
        root.chromeTabsScanner.run(["node", root.browserCtlPath, "status", "--json"]);
    }
    function buildChromeTabResults() { return root.chromeTabCache; }

    // ── Keybinds (?) ──
    readonly property string repoRootPath: {
        var url = String(Qt.resolvedUrl("../../../../"));
        if (url.indexOf("file://") === 0) url = url.slice(7);
        return decodeURIComponent(url).replace(/\/$/, "");
    }
    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }
    property Components.Command keybindScanner: Components.Command {
        label: "Parse live keybinds"
        onExited: function(exitCode) {
            root.keybindError = "";
            if (exitCode !== 0) {
                root.keybindError = root.keybindScanner.failureText();
                root.keybindCache = [];
            } else {
                root.keybindCache = KeybindParser.parseBundle(root.keybindScanner.output);
            }
            root.filterResults();
        }
    }
    function scanKeybinds() {
        if (root.keybindScanStarted || root.keybindScanner.running) return;
        root.keybindScanStarted = true;
        root.keybindError = "";
        root.modeNotice = "";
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
        root.keybindScanner.run(["sh", "-c", script]);
    }
    function buildKeybindResults() {
        var items = [];
        for (var i = 0; i < root.keybindCache.length && items.length < 60; i++) {
            var entry = root.keybindCache[i];
            if (!KeybindParser.matches(entry, root.activeQuery)) continue;
            items.push({
                title: entry.keys,
                icon: "\uF11C",
                iconName: "",
                iconPath: "",
                subtitle: entry.description + " · " + entry.source,
                action: "copy_text",
                actionParams: { text: entry.keys, label: entry.description }
            });
        }
        return items;
    }

    // ── Nerd icons (:) ──
    readonly property var iconCatalogue: [
        { name: "terminal", glyph: "\uF120" }, { name: "folder", glyph: "\uF07B" },
        { name: "file", glyph: "\uF15B" }, { name: "code", glyph: "\uF121" },
        { name: "git", glyph: "\uF1D3" }, { name: "branch", glyph: "\uF126" },
        { name: "search", glyph: "\uF002" }, { name: "settings", glyph: "\uF013" },
        { name: "home", glyph: "\uF015" }, { name: "lock", glyph: "\uF023" },
        { name: "unlock", glyph: "\uF3C1" }, { name: "key", glyph: "\uF084" },
        { name: "battery", glyph: "\uF240" }, { name: "bolt", glyph: "\uF0E7" },
        { name: "wifi", glyph: "\uF1EB" }, { name: "bluetooth", glyph: "\uF294" },
        { name: "volume", glyph: "\uF028" }, { name: "music", glyph: "\uF001" },
        { name: "play", glyph: "\uF04B" }, { name: "pause", glyph: "\uF04C" },
        { name: "calendar", glyph: "\uF073" }, { name: "clock", glyph: "\uF017" },
        { name: "cloud", glyph: "\uF0C2" }, { name: "sun", glyph: "\uF185" },
        { name: "moon", glyph: "\uF186" }, { name: "lock-screen", glyph: "\uF132" },
        { name: "camera", glyph: "\uF030" }, { name: "image", glyph: "\uF03E" },
        { name: "clipboard", glyph: "\uF0EA" }, { name: "copy", glyph: "\uF0C5" },
        { name: "save", glyph: "\uF0C7" }, { name: "trash", glyph: "\uF1F8" },
        { name: "edit", glyph: "\uF040" }, { name: "eye", glyph: "\uF06E" },
        { name: "globe", glyph: "\uF0AC" }, { name: "link", glyph: "\uF0C1" },
        { name: "chrome", glyph: "\uF268" }, { name: "firefox", glyph: "\uF269" },
        { name: "discord", glyph: "\uF086" }, { name: "spotify", glyph: "\uF001" },
        { name: "obsidian", glyph: "\uF044" }, { name: "win", glyph: "\uF17A" },
        { name: "arrow-up", glyph: "\uF062" }, { name: "arrow-down", glyph: "\uF063" },
        { name: "arrow-left", glyph: "\uF060" }, { name: "arrow-right", glyph: "\uF061" },
        { name: "check", glyph: "\uF00C" }, { name: "close", glyph: "\uF00D" },
        { name: "plus", glyph: "\uF067" }, { name: "refresh", glyph: "\uF021" }
    ]
    function buildIconResults() {
        var items = [];
        for (var i = 0; i < root.iconCatalogue.length; i++) {
            var entry = root.iconCatalogue[i];
            if (!matchesAllTerms(entry.name, root.activeQuery)) continue;
            var cp = entry.glyph.codePointAt(0).toString(16).toUpperCase();
            items.push({
                title: entry.glyph + "  " + entry.name,
                icon: entry.glyph,
                iconName: "",
                iconPath: "",
                subtitle: "Nerd Font · U+" + cp,
                action: "copy_text",
                actionParams: { text: entry.glyph, label: entry.name }
            });
        }
        return items;
    }

    // ── Timer (!timer <dur>) ──
    function parseDurationSeconds(text) {
        var value = String(text || "").trim().toLowerCase();
        var m = value.match(/^(\d+(?:\.\d+)?)\s*(s|sec|secs|m|min|mins|h|hr|hrs)?$/);
        if (!m) return -1;
        var n = parseFloat(m[1]);
        if (!isFinite(n) || n <= 0) return -1;
        var unit = m[2] || "m";
        var seconds = unit.charAt(0) === "h" ? n * 3600 : unit.charAt(0) === "s" ? n : n * 60;
        return Math.max(1, Math.round(seconds));
    }
    function formatDuration(seconds) {
        var s = Math.max(0, Math.round(seconds));
        var h = Math.floor(s / 3600);
        var m = Math.floor((s % 3600) / 60);
        var r = s % 60;
        var mm = String(m).padStart(2, "0");
        var rr = String(r).padStart(2, "0");
        return h > 0 ? h + ":" + mm + ":" + rr : m + ":" + rr;
    }
    function buildTimerResults() {
        if (root.activeQuery === "") return [{
            title: "!timer <duration>", icon: "\uF017",
            subtitle: "Island Pomodoro · examples: !timer 25m · !timer 90s · !timer 1h",
            action: "dismiss", actionParams: {}
        }];
        var seconds = parseDurationSeconds(root.activeQuery);
        if (seconds <= 0) return [{
            title: "!timer: " + root.activeQuery, icon: "\uF017",
            subtitle: "Invalid duration · use 25m, 90s, or 1h",
            action: "dismiss", actionParams: {}
        }];
        return [{
            title: "Start timer · " + formatDuration(seconds), icon: "\uF017",
            subtitle: "Island Pomodoro · " + root.activeQuery,
            action: "start_timer", actionParams: { seconds: seconds }
        }];
    }

    // ── Calculator (=) ──
    function buildCalcResults() {
        if (root.activeQuery === "") return [{
            title: "= expression", icon: "\uF1EC",
            subtitle: "Calculator · type an expression after =",
            action: "dismiss", actionParams: {}
        }];
        var result = evaluateCalc(root.activeQuery);
        if (result.valid) return [{
            title: "= " + result.display, icon: "\uF1EC",
            subtitle: "Calculation · " + root.activeQuery + " · Enter copies the result",
            action: "copy_result", actionParams: { value: result.value }
        }];
        return [{
            title: "= " + result.display, icon: "\uF1EC",
            subtitle: "Calculation error · " + root.activeQuery,
            action: "dismiss", actionParams: {}
        }];
    }

    // ── Commands (>) ──
    function parseNoxctlArgs(text) {
        var args = [];
        var re = /"([^"]*)"|'([^']*)'|(\S+)/g;
        var m;
        while ((m = re.exec(String(text || ""))) !== null) {
            var token = m[1] !== undefined ? m[1] : m[2] !== undefined ? m[2] : m[3];
            if (token !== undefined && token !== "") args.push(token);
        }
        return args;
    }
    function buildCommandPaletteResults() {
        var items = [
            { title: ">power", icon: "\uF011", subtitle: "Power overlay · lock, suspend, reboot, power off, logout", action: "open_power", actionParams: {} },
            { title: ">monitor", icon: "\uF108", subtitle: "Monitor layout & output controls", action: "open_monitor", actionParams: {} },
            { title: ">flow", icon: "\uF06E", subtitle: "Toggle Flow State (focus profile + DND)", action: "toggle_flow", actionParams: {} },
            { title: ">demo", icon: "\uF132", subtitle: "Jump to the Demo workspace preset", action: "demo_workspace", actionParams: {} },
            { title: ">shader clear", icon: "\uF1C5", subtitle: "Clear the screen shader", action: "set_shader", actionParams: { file: "" } },
            { title: ">shader grayscale-focus", icon: "\uF1C5", subtitle: "Grayscale Focus shader", action: "set_shader", actionParams: { file: "grayscale-focus.glsl" } },
            { title: ">shader warm-reading", icon: "\uF1C5", subtitle: "Warm Reading shader", action: "set_shader", actionParams: { file: "warm-reading.glsl" } },
            { title: ">shader anti-flashbang", icon: "\uF1C5", subtitle: "Anti-Flashbang shader", action: "set_shader", actionParams: { file: "anti-flashbang.glsl" } },
            { title: ">theme dark", icon: "\uF186", subtitle: "Matugen variant · dark mode", action: "theme_sync", actionParams: { args: ["--mode", "dark"] } },
            { title: ">theme light", icon: "\uF185", subtitle: "Matugen variant · light mode", action: "theme_sync", actionParams: { args: ["--mode", "light"] } },
            { title: ">theme oled", icon: "\uF030", subtitle: "Matugen variant · OLED black", action: "theme_sync", actionParams: { args: ["--mode", "oled"] } },
            { title: ">theme tonal-spot", icon: "\uF1FC", subtitle: "Matugen scheme · tonal-spot", action: "theme_sync", actionParams: { args: ["--variant", "tonal-spot"] } },
            { title: ">theme vibrant", icon: "\uF1FC", subtitle: "Matugen scheme · vibrant", action: "theme_sync", actionParams: { args: ["--variant", "vibrant"] } },
            { title: ">theme fidelity", icon: "\uF1FC", subtitle: "Matugen scheme · fidelity", action: "theme_sync", actionParams: { args: ["--variant", "fidelity"] } },
            { title: ">theme monochrome", icon: "\uF1FC", subtitle: "Matugen scheme · monochrome", action: "theme_sync", actionParams: { args: ["--variant", "monochrome"] } },
            { title: ">settings", icon: "\uF013", subtitle: "Open Settings", action: "open_settings", actionParams: {} },
            { title: ">lock", icon: "\uF023", subtitle: "Lock the screen", action: "lock", actionParams: {} },
            { title: ">suspend", icon: "\uF186", subtitle: "Suspend to RAM", action: "suspend", actionParams: {} },
            { title: ">reboot", icon: "\uF01E", subtitle: "Reboot the system", action: "reboot", actionParams: {} },
            { title: ">poweroff", icon: "\uF011", subtitle: "Shut down", action: "power_off", actionParams: {} }
        ];
        var panels = [
            ["wallpaper", "Wallpaper carousel", "\uF03E"],
            ["dashboard", "Developer dashboard", "\uF201"],
            ["atlas", "Atlas / keybinds", "\uF2D2"],
            ["notifications", "Notification centre", "\uF0F3"],
            ["media", "Media panel", "\uF001"],
            ["clipboard", "Clipboard history", "\uF0EA"],
            ["control", "Control centre", "\uF1DE"],
            ["calendar", "Calendar", "\uF073"],
            ["sync", "Sync panel", "\uF021"],
            ["ai-bridge", "AI browser bridge", "\uF0C1"],
            ["scratchpad", "Scratchpad note", "\uF040"]
        ];
        for (var p = 0; p < panels.length; p++) {
            items.push({ title: ">" + panels[p][0], icon: panels[p][2],
                subtitle: "Open " + panels[p][1], action: "open_panel",
                actionParams: { panel: panels[p][0] } });
        }
        var noxArgs = parseNoxctlArgs(root.activeQuery);
        if (noxArgs.length > 0 && String(noxArgs[0]).toLowerCase() === "noxctl" && noxArgs.length > 1) {
            var rest = noxArgs.slice(1);
            items.unshift({
                title: ">noxctl " + rest.join(" "),
                icon: "\uF120",
                subtitle: "Run noxctl " + rest.join(" "),
                action: "run_noxctl",
                actionParams: { args: rest }
            });
        }
        return items;
    }

    function iconSource(item) {
        // launcher.sh resolves most icons to files; load those directly. The
        // image://icon provider below rasterises SVGs at an unbounded size
        // (qt.svg.draw warnings), so it is only the fallback.
        if (item && item.iconPath) return "file://" + item.iconPath;
        var iconName = item && item.iconName ? String(item.iconName).trim() : "";
        if (iconName === "") return "";
        if (iconName.charAt(0) === "/") return "file://" + iconName;
        try {
            if (!Quickshell.hasThemeIcon(iconName)) return "";
            return Quickshell.iconPath(iconName) || "";
        } catch (e) { return ""; }
    }
    function parseDesktopFiles(data) { if (!data) return; try { var records = data.trim().split("\n"); var apps = []; for (var i = 0; i < records.length; i++) { var r = JSON.parse(records[i]); var id = r.desktopId; var title = r.name; if (!id || !title) continue; var basename = id.replace(/\.desktop$/, "").toLowerCase(); apps.push({ title:title, iconName:r.icon || basename, iconPath:r.iconPath || "", icon:root.nerdMap[basename] || root.defaultIcon, subtitle:id, action:"launch", actionParams:{desktopId:id} }) } if (apps.length === 0) throw new Error("empty application list"); appCache = apps; scanError = "" } catch (e) { appCache = buildDefaultApps(); scanError = "Application discovery returned invalid data" } }
    // Fallback list used only when .desktop discovery fails. Every entry is a
    // shell action: `launchProgram` resolves through config/Apps.qml so a
    // missing binary reports why instead of failing silently. Settings is a
    // shell surface, not gnome-control-center (not installed).
    function buildDefaultApps() { return [{ title:"Dolphin", iconName:"org.kde.dolphin", icon:"\uF07C", subtitle:"File manager", action:"launchProgram", actionParams:{program:"files"} }, { title:"Firefox", iconName:"firefox", icon:"\uF269", subtitle:"Browser", action:"launchProgram", actionParams:{program:"browser"} }, { title:"Kitty", iconName:"kitty", icon:"\uF120", subtitle:"Terminal", action:"launchProgram", actionParams:{program:"terminal"} }, { title:"Code", iconName:"code", icon:"\uF121", subtitle:"VS Code", action:"launchProgram", actionParams:{program:"editor"} }, { title:"Settings", iconName:"preferences-system", icon:"\uF013", subtitle:"Settings", action:"open_settings", actionParams:{} }, { title:"Obsidian", iconName:"obsidian", icon:"\uF044", subtitle:"Notes", action:"launchProgram", actionParams:{program:"notes"} }] }

    // ── Filtering ──
    function matchScore(item, query) {
        var title = String(item.title || item.name || "").toLowerCase();
        var haystack = (title + " " + String(item.subtitle || "")).toLowerCase();
        if (query === "") return 0;
        var exact = title === query ? 1000 : 0;
        var prefix = title.indexOf(query) === 0 ? 500 : title.indexOf(query) >= 0 ? 250 : 0;
        var cursor = 0;
        for (var i = 0; i < query.length; i++) {
            var at = haystack.indexOf(query[i], cursor);
            if (at < 0) return -1;
            cursor = at + 1;
        }
        return exact + prefix + Math.max(0, 100 - cursor);
    }
    function previewActionLabel(item) {
        if (!item) return "No selection"
        if (item.action === "open_file") return "Open file"
        if (item.action === "copy_text") return "Copy to clipboard"
        if (item.action === "start_timer") return "Start Island timer"
        if (item.action === "focus_tmux") return "Attach tmux session"
        if (item.action === "focus_chrome_tab") return "Focus Chrome"
        if (item.action === "open_power") return "Open power overlay"
        if (item.action === "open_monitor") return "Open monitor controls"
        if (item.action === "toggle_flow") return "Toggle Flow State"
        if (item.action === "demo_workspace") return "Open Demo workspace"
        if (item.action === "set_shader") return "Apply screen shader"
        if (item.action === "theme_sync") return "Apply theme mode/variant"
        if (item.action === "open_panel") return "Open panel"
        if (item.action === "run_noxctl") return "Run noxctl"
        if (item.action === "dismiss") return "Close"
        if (item.action === "resume_project") return "Open project context"
        if (item.action === "project_action") {
            var command = item.actionParams ? String(item.actionParams.command || "") : ""
            return command === "edit" ? "Open project editor"
                : command === "shell" ? "Open project terminal"
                : command === "tmux" ? "Open project session" : "Project action"
        }
        if (item.action === "launch") return "Open application"
        if (item.action === "launchProgram") return "Run desktop action"
        if (item.action === "focus_window") return "Focus open window"
        if (item.action === "copy_result") return "Copy result to clipboard"
        if (item.action === "open_clipboard") return "Open clipboard history"
        if (item.action === "screenshot") return "Select a screenshot region"
        if (item.action === "open_settings") return "Open Nox Studio"
        return String(item.action || "Command").replace(/_/g, " ")
    }
    function recentPosition(item) {
        return historyReady ? CommandHistory.position(recentCommandKeys, item) : -1
    }
    function hasRecentResults() {
        if (!historyReady || recentCommandKeys.length === 0) return false
        for (var i = 0; i < filteredResults.length; i++) {
            if (recentPosition(filteredResults[i]) >= 0) return true
        }
        return false
    }
    function recordRecentKey(key) {
        if (!key) return
        if (!historyReady) {
            queuedHistoryKeys = CommandHistory.normalize([key].concat(queuedHistoryKeys))
            return
        }
        recentCommandKeys = CommandHistory.normalize([key].concat(recentCommandKeys))
        writeRecentCommands()
        filterResults()
    }
    function recordRecentCommand(item) {
        recordRecentKey(CommandHistory.keyFor(item))
    }
    function writeRecentCommands() {
        var payload = JSON.stringify({ schemaVersion: 1, commands: recentCommandKeys })
        if (historyWriter.running) {
            historyWriteAgain = true
            return
        }
        var script = "umask 077; dir=${1%/*}; mkdir -p -- \"$dir\" || exit 1; tmp=\"$dir/.launcher-history.$$\"; trap 'rm -f -- \"$tmp\"' EXIT; printf %s \"$2\" > \"$tmp\" && chmod 600 \"$tmp\" && mv -f -- \"$tmp\" \"$1\""
        historyWriter.run(["sh", "-c", script, "noxflow-history", launcherHistoryPath, payload])
    }
    function hierarchyBoost(item) {
        var action = item && item.action ? String(item.action) : ""
        if (action === "launch" || action === "launchProgram") return 300
        if (action === "focus_window") return 200
        if (action === "open_settings") return 150
        return 0
    }
    function ranked(items, query, limit) {
        var scored = [];
        for (var i = 0; i < items.length; i++) {
            var score = matchScore(items[i], query);
            if (query === "" || score >= 0) scored.push({ item: items[i], score: score });
        }
        scored.sort(function(a, b) {
            if (query === "") {
                var aRecent = root.recentPosition(a.item)
                var bRecent = root.recentPosition(b.item)
                if (aRecent !== bRecent) {
                    if (aRecent < 0) return 1
                    if (bRecent < 0) return -1
                    return aRecent - bRecent
                }
            }
            var scoreDelta = b.score - a.score;
            if (scoreDelta !== 0) return scoreDelta;
            var hierarchyDelta = root.hierarchyBoost(b.item) - root.hierarchyBoost(a.item);
            if (hierarchyDelta !== 0) return hierarchyDelta;
            var aTitle = String(a.item.title || a.item.name || "");
            var bTitle = String(b.item.title || b.item.name || "");
            return aTitle.localeCompare(bTitle);
        });
        return scored.slice(0, limit || 30).map(function(entry) { return entry.item; });
    }
    function filterResults() {
        var parsed = root.parsePrefix(root.searchText);
        root.activePrefix = parsed.prefix;
        root.activeQuery = parsed.query;
        selectedIndex = 0;
        if (root.activeMode === 5) { filteredResults = []; return; }
        if (parsed.prefix === "all") {
            if (!root.scanStarted) { appCache = buildDefaultApps(); scanDesktopFiles(); }
            if (!root.projectScanStarted) scanProjects();
            scanScreenshots();
            var q = parsed.query.toLowerCase();
            var src = buildAllResults();
            filteredResults = ranked(src, q, q === "" ? 24 : 30);
        } else if (parsed.prefix === "commands") {
            filteredResults = filterModeResults(buildCommandPaletteResults(), parsed.query, 40);
        } else if (parsed.prefix === "projects") {
            scanProjects();
            filteredResults = filterModeResults(buildProjectResults(), parsed.query, 40);
        } else if (parsed.prefix === "tmux") {
            scanTmux();
            filteredResults = filterModeResults(buildTmuxResults(), parsed.query, 40);
        } else if (parsed.prefix === "tabs") {
            scanChromeTabs();
            filteredResults = filterModeResults(buildChromeTabResults(), parsed.query, 40);
        } else if (parsed.prefix === "timer") {
            filteredResults = buildTimerResults();
        } else if (parsed.prefix === "calc") {
            filteredResults = buildCalcResults();
        } else if (parsed.prefix === "icons") {
            filteredResults = buildIconResults();
        } else if (parsed.prefix === "keybinds") {
            scanKeybinds();
            filteredResults = buildKeybindResults();
            if (root.keybindError !== "") root.modeNotice = root.keybindError;
        } else {
            filteredResults = [];
        }
    }
    function buildAppResults() { return appCache.length > 0 ? appCache : buildDefaultApps() }
    function buildProjectResults() {
        var items = []
        projectCache.forEach(function(project) {
            if (!project || !project.id || !project.name) return
            var id = String(project.id)
            var prefix = String(project.name)
            var selectors = [id].concat(Array.isArray(project.aliases) ? project.aliases : []).join(" ")
            items.push({ title: prefix + " — Restore context", icon: "\uF07C",
                subtitle: "Project · " + selectors + " · editor, terminal, and saved tools", action: "resume_project",
                actionParams: { id: id } })
            items.push({ title: prefix + " — Open editor", icon: "\uF121",
                subtitle: "Project · " + selectors, action: "project_action",
                actionParams: { id: id, command: "edit" } })
            items.push({ title: prefix + " — Terminal", icon: "\uF120",
                subtitle: "Project · " + selectors, action: "project_action",
                actionParams: { id: id, command: "shell" } })
            items.push({ title: prefix + " — tmux session", icon: "\uF120",
                subtitle: "Project · " + selectors, action: "project_action",
                actionParams: { id: id, command: "tmux" } })
        })
        return items
    }
    function buildAllResults() {
        var items = buildAppResults().concat(buildScreenshotItems(), buildWindowResults(),
            buildCommandResults(), buildProjectResults())
        var hasSettingsAction = false
        for (var s = 0; s < items.length; s++)
            if (items[s] && items[s].action === "open_settings") { hasSettingsAction = true; break }
        if (!hasSettingsAction)
            items.push({ title: "Settings", icon: "\uF013",
                subtitle: "NoxFlow settings · theme, appearance, shell, AI",
                action: "open_settings", actionParams: {} })
        items.push({ title: "Open clipboard history", icon: "\uF0EA",
            subtitle: "Clipboard · Search, copy, pin, and manage history",
            action:"open_clipboard", actionParams: {} })
        if (root.activeQuery !== "") {
            var expression = root.activeQuery
            var result = evaluateCalc(expression)
            if (result.valid) items.push({ title: "= " + result.display, icon: "\uF1EC",
                subtitle: "Calculation · " + expression, action: "copy_result",
                actionParams: { value: result.value } })
        }
        return items
    }
    function buildScreenshotItems() { return root.screenshotCache; }
    function buildWindowResults() { try { if (!hyprland || !hyprland.windows) return []; var out = []; var wins = hyprland.windows; for (var i = 0; i < wins.length; i++) { var w = wins[i]; if (!w) continue; var wsLabel = ""; if (w.workspace) wsLabel = "ws " + (w.workspace.name || w.workspace.id || ""); out.push({ title:w.title||"Untitled", icon:"\uF2D2", subtitle:wsLabel !== "" ? "Window · " + wsLabel : "Window", action:"focus_window", actionParams:{address:w.address||""} }) } return out } catch(e) { return [] } }
    function buildCommandResults() {
        return [
            { title: "Lock", icon: "\uF023", subtitle: "Lock the screen", action: "lock", actionParams: {} },
            { title: "Suspend", icon: "\uF186", subtitle: "Suspend to RAM", action: "suspend", actionParams: {} },
            { title: "Reboot", icon: "\uF01E", subtitle: "Reboot the system", action: "reboot", actionParams: {} },
            { title: "Power Off", icon: "\uF011", subtitle: "Shut down", action: "power_off", actionParams: {} },
            { title: "Screenshot", icon: "\uF030", subtitle: "Take a screenshot", action: "screenshot", actionParams: {} },
            { title: "Reload shell", icon: "\uF021", subtitle: "Restart NoxFlow shell", action: "reload_shell", actionParams: {} }
        ]
    }

    // Safe calculator with proper input validation.
    // Returns { valid: bool, display: string, value: number|string }.
    // display shows the human-readable result or error message.
    // value is only set for valid finite numbers (used for copy action).
    function evaluateCalc(expr) {
        // Reject obviously malformed queries before tokenizing
        if (!expr || expr.length === 0) return { valid: false, display: "?", value: "" };
        var ch, num = "", tokens = [];
        // Tokenize with strict character validation
        for (var i = 0; i < expr.length; i++) {
            ch = expr[i];
            if ((ch >= '0' && ch <= '9') || ch === '.') {
                num += ch;
                continue;
            }
            if (num) {
                var n = parseFloat(num);
            if (!/^(?:\d+(?:\.\d*)?|\.\d+)$/.test(num) || isNaN(n)) return { valid: false, display: "Invalid number", value: "" };
                tokens.push({ t: "num", v: n });
                num = "";
            }
            if (ch === ' ') continue;
            if (ch === '+' || ch === '-' || ch === '*' || ch === '/' || ch === '(' || ch === ')' || ch === '%') {
                tokens.push({ t: ch, v: ch });
                continue;
            }
            // Unknown character — reject
            return { valid: false, display: "Invalid character", value: "" };
        }
        if (num) {
            var n2 = parseFloat(num);
        if (!/^(?:\d+(?:\.\d*)?|\.\d+)$/.test(num) || isNaN(n2)) return { valid: false, display: "Invalid number", value: "" };
            tokens.push({ t: "num", v: n2 });
            num = "";
        }
        if (tokens.length === 0) return { valid: false, display: "?", value: "" };

        var pos = 0;
        function peek() { return pos < tokens.length ? tokens[pos] : null; }
        function consume() { return pos < tokens.length ? tokens[pos++] : null; }

        // parseExpr → parseTerm → parseFactor with binary operators
        function parseExpr() {
            var left = parseTerm();
            while (peek() && (peek().t === '+' || peek().t === '-')) {
                var op = consume().v;
                var right = parseTerm();
                left = op === '+' ? left + right : left - right;
            }
            return left;
        }
        function parseTerm() {
            var left = parseFactor();
            while (peek() && (peek().t === '*' || peek().t === '/' || peek().t === '%')) {
                var op = consume().v;
                var right = parseFactor();
                if (op === '*') {
                    left *= right;
                } else if (op === '/') {
                    if (right === 0) throw new Error("div0");
                    left /= right;
                } else { // '%'
                    if (right === 0) throw new Error("mod0");
                    left = left % right;
                }
            }
            return left;
        }
        function parseFactor() {
            if (peek() && peek().t === '-') {
                consume();
                return -parseFactor();
            }
            if (peek() && peek().t === '(') {
                consume();
                var val = parseExpr();
                if (!peek() || peek().t !== ')') throw new Error("unclosed");
                consume(); // consume ')'
                return val;
            }
            var tok = consume();
            if (!tok || tok.t !== "num") throw new Error("bad");
            return tok.v;
        }

        try {
            var result = parseExpr();
            // Check for unconsumed tokens
            if (pos < tokens.length) throw new Error("unconsumed");
            if (typeof result !== "number" || !isFinite(result)) throw new Error("notfinite");
            var rounded = Math.round(result * 100) / 100;
            return { valid: true, display: String(rounded), value: rounded };
        } catch(e) {
            var msg = e.message || String(e);
            if (msg === "div0" || msg === "mod0") return { valid: false, display: "Division by zero", value: "" };
            if (msg === "unclosed") return { valid: false, display: "Unclosed parenthesis", value: "" };
            if (msg === "bad") return { valid: false, display: "Invalid expression", value: "" };
            if (msg === "unconsumed") return { valid: false, display: "Trailing operators", value: "" };
            if (msg === "notfinite") return { valid: false, display: "Invalid result", value: "" };
            return { valid: false, display: "?", value: "" };
        }
    }
    function moveList(d) { if (filteredResults.length === 0) return; selectedIndex = (selectedIndex + d + filteredResults.length) % filteredResults.length; resultsList.currentIndex = selectedIndex; resultsList.positionViewAtIndex(selectedIndex, ListView.Contain) }
    function selectBoundary(last) { if (filteredResults.length === 0) return; selectedIndex = last ? filteredResults.length - 1 : 0; resultsList.currentIndex = selectedIndex; resultsList.positionViewAtIndex(selectedIndex, ListView.Contain) }
    function activateSelected() {
        if (activeMode === 5) { triggerAiQuery(); return }
        if (launchBusy || selectedIndex < 0 || selectedIndex >= filteredResults.length) return
        var item = filteredResults[selectedIndex]
        if (!item || !item.action) return
        switch (item.action) {
        case "resume_project":
            if (!item.actionParams || !item.actionParams.id) return
            launchTarget = item.title || "project"
            launchError = ""
            launchProcess.label = "Open project context"
            pendingHistoryKey = CommandHistory.keyFor(item)
            if (!launchProcess.run([Quickshell.env("HOME") + "/.config/hypr/scripts/project-resume.sh",
                "restore", "--project", String(item.actionParams.id)])) pendingHistoryKey = ""
            break
        case "project_action":
            if (!item.actionParams || !item.actionParams.id
                    || ["edit", "shell", "tmux"].indexOf(item.actionParams.command) < 0) return
            if (!root.dotfilesRoot) return
            Quickshell.execDetached([root.dotfilesRoot + "/setup/project-profile.sh",
                String(item.actionParams.command), String(item.actionParams.id)])
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "copy_result":
            if (!item.actionParams || item.actionParams.value === undefined) return
            launchBusy = true
            launchTarget = "result"
            copyResultProcess.run(["sh", "-c", "printf %s \"$1\" | wl-copy --type text/plain",
                "launcher", String(item.actionParams.value)])
            break
        case "launch":
            if (!item.actionParams) return
            launchTarget = item.title || "application"
            launchError = ""
            launchProcess.label = "Launch application"
            var argv;
            if (item.actionParams.desktopId) argv = ["uwsm", "app", "-t", "service", "--", item.actionParams.desktopId];
            else if (item.actionParams.command) argv = ["uwsm", "app", "-t", "service", "--", item.actionParams.command];
            if (argv) {
                pendingHistoryKey = CommandHistory.keyFor(item)
                if (!launchProcess.run(argv)) pendingHistoryKey = ""
            } else return;
            break
        case "launchProgram":
            // Registry-backed launch: availability was probed at startup, so a
            // missing binary reports the reason instead of failing silently.
            if (!item.actionParams || !item.actionParams.program) return
            launchTarget = item.title || "application"
            launchError = ""
            var launched = Config.Apps.invoke(item.actionParams.program, item.actionParams.args || [])
            if (launched.ok) {
                recordRecentCommand(item)
                lifecycle.requestClose("action")
            }
            else { launchError = launched.reason }
            break
        case "open_settings":
            // NoxFlow's own settings panel — not gnome-control-center, which
            // is not installed on this workstation.
            lifecycle.requestClose("openSettings")
            if (shellRoot && typeof shellRoot.openSettings === "function") {
                shellRoot.openSettings()
                recordRecentCommand(item)
            }
            break
        case "focus_window":
            // Shell-local: dispatch via hyprctl. No typed daemon action exists.
            if (item.actionParams && item.actionParams.address) root.focusWindowByAddress(item.actionParams.address);
            lifecycle.requestClose("action")
            break
        case "open_clipboard":
            Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/cliphist-rofi.sh"])
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "open_file":
            if (!item.actionParams || !item.actionParams.path) return
            var opened = Config.Apps.invoke("xdgOpen", [item.actionParams.path])
            if (opened.ok) { recordRecentCommand(item); lifecycle.requestClose("action") }
            else root.launchError = opened.reason
            break
        case "copy_text":
            if (!item.actionParams || item.actionParams.text === undefined) return
            launchBusy = true
            root.pendingCopyText = String(item.actionParams.text)
            copyTextProcess.stdinEnabled = true
            copyTextProcess.run(["wl-copy"])
            Qt.callLater(function() {
                if (root.copyTextProcess.running && root.copyTextProcess.stdinEnabled) {
                    root.copyTextProcess.process.write(root.pendingCopyText)
                    root.copyTextProcess.stdinEnabled = false
                }
            })
            break
        case "dismiss":
            lifecycle.requestClose("action")
            break
        case "start_timer":
            if (!item.actionParams || !item.actionParams.seconds) return
            var host = null
            if (typeof shellRoot !== "undefined" && shellRoot && typeof shellRoot.activeIslandHost === "function")
                host = shellRoot.activeIslandHost()
            if (host && typeof host.startTimer === "function") {
                host.startTimer(Number(item.actionParams.seconds))
                recordRecentCommand(item)
                lifecycle.requestClose("action")
            } else {
                root.launchError = "Island timer host is not available"
            }
            break
        case "focus_tmux":
            if (!item.actionParams || !item.actionParams.session) return
            var attached = Config.Apps.invoke("terminal", ["-e", "tmux", "attach-session", "-t", String(item.actionParams.session)])
            if (attached.ok) { recordRecentCommand(item); lifecycle.requestClose("action") }
            else root.launchError = attached.reason
            break
        case "focus_chrome_tab":
            windowFocusProcess.run(["hyprctl", "dispatch", "focuswindow", "class:^(google-chrome|google-chrome-stable|chromium|Chromium)$"])
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "open_power":
            if (typeof shellRoot !== "undefined" && shellRoot) {
                var powerFn = typeof shellRoot.openPowerOverlay === "function" ? shellRoot.openPowerOverlay
                    : typeof shellRoot.togglePowerOverlay === "function" ? shellRoot.togglePowerOverlay : null
                if (powerFn) { powerFn(); recordRecentCommand(item); lifecycle.requestClose("action"); break }
            }
            Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/noxctl", "panel", "toggle", "power"])
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "open_monitor":
            Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/monitor-control.sh", "menu"])
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "toggle_flow":
            shellRoot.toggleFlow()
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "demo_workspace":
            Quickshell.execDetached(["hyprctl", "eval", "_G.NOX_HYPR_DEMO()"])
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "set_shader":
            var shaderFile = item.actionParams && item.actionParams.file ? String(item.actionParams.file) : ""
            var shaderPath = ""
            if (shaderFile !== "") {
                var candidates = [root.repoRootPath + "/hypr/shaders/" + shaderFile,
                    Quickshell.env("HOME") + "/.config/hypr/shaders/" + shaderFile]
                shaderPath = candidates[0]
            }
            launchTarget = "shader"
            launchError = ""
            launchProcess.label = "Screen shader"
            launchProcess.run(["hyprctl", "keyword", "decoration:screen_shader", shaderPath])
            break
        case "theme_sync":
            var args = item.actionParams && Array.isArray(item.actionParams.args) ? item.actionParams.args : []
            launchTarget = "theme"
            launchError = ""
            launchProcess.label = "Theme sync"
            if (!launchProcess.run([Quickshell.env("HOME") + "/.config/hypr/scripts/theme-sync.sh"].concat(args)))
                launchError = "Theme sync is already running"
            break
        case "open_panel":
            if (!item.actionParams || !item.actionParams.panel) return
            var panelName = String(item.actionParams.panel)
            if (panelName === "ai-bridge") {
                if (!root.toggleAiBridgePanel()) {
                    root.launchError = "AI bridge panel is not available in the shell"
                    return
                }
                recordRecentCommand(item)
                lifecycle.requestClose("action")
                break
            }
            Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/noxctl", "panel", "toggle", panelName])
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "run_noxctl":
            if (!item.actionParams || !Array.isArray(item.actionParams.args)) return
            Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/noxctl"].concat(item.actionParams.args))
            recordRecentCommand(item)
            lifecycle.requestClose("action")
            break
        case "lock": if (root.noxd && root.noxd.connected) root.noxd.runAction({lock:{}}); lifecycle.requestClose("action"); break
        case "suspend": if (root.noxd && root.noxd.connected) root.noxd.runAction({suspend:{}}); lifecycle.requestClose("action"); break
        case "reboot": if (root.noxd && root.noxd.connected) root.noxd.runAction({reboot:{}}); lifecycle.requestClose("action"); break
        case "power_off": if (root.noxd && root.noxd.connected) root.noxd.runAction({power_off:{}}); lifecycle.requestClose("action"); break
        case "screenshot": recordRecentCommand(item); lifecycle.requestClose("screenshot"); break
        case "reload_shell":
            launchTarget = "NoxFlow"
            launchProcess.label = "Restart shell";
            launchProcess.run(["systemctl", "--user", "restart", "noxflow-shell.service"]);
            break
        default:
            if (root.noxd && root.noxd.connected) { var a = {}; a[item.action] = item.actionParams || {}; root.noxd.runAction(a) }
            lifecycle.requestClose("action")
            break
        }
    }

    function toggle() { lifecycle.toggle() }
    function open() { lifecycle.open() }
    function close() { lifecycle.requestClose("close") }
}
