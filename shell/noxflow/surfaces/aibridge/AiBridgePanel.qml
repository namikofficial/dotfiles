// AiBridgePanel — interactive AI Control Center for nox-browser-bridge.
//
// Toggled by `noxctl panel toggle ai-bridge` (SUPER+ALT+O) or the bar's
// AiBridgePill. Status and control actions share shellRoot.aiBridge
// (AiBridgeModel) over the local control socket, so opening this panel does
// not spawn `node ctl.js` every second. Playbooks still use the CLI because
// the control socket does not expose playbook execution.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "../../theme" as Theme
import "../../components" as Components
import "../../bar/AiBridgeStatus.js" as AiBridgeStatus

Item {
    id: root

    property var screen
    property var aiBridge: null
    property string initialSection: ""

    Components.SurfaceLifecycle { id: lifecycle }
    property alias openProgress: lifecycle.openProgress
    Behavior on openProgress {
        NumberAnimation {
            duration: lifecycle.animDuration
            easing.type: lifecycle.easingType
        }
    }

    readonly property string ctlPath: Quickshell.env("HOME")
        + "/Documents/code/nox-browser-bridge/dist/server/ctl.js"
    readonly property string stateHome: {
        var configured = Quickshell.env("XDG_STATE_HOME");
        return configured && configured.length > 0
            ? configured
            : Quickshell.env("HOME") + "/.local/state";
    }
    readonly property string pendingDocPath: root.stateHome + "/nox-browser-bridge/pending-human.md"
    readonly property string pendingDocDisplay: {
        var home = Quickshell.env("HOME");
        if (home && root.pendingDocPath.indexOf(home) === 0)
            return "~" + root.pendingDocPath.substring(home.length);
        return root.pendingDocPath;
    }
    property var playbooks: [
        "product-qa-sweep",
        "saas-daily-digest",
        "growth-draft-pipeline"
    ]

    readonly property var detail: root.aiBridge ? root.aiBridge.detail : null
    readonly property bool probed: root.aiBridge ? root.aiBridge.probed : false
    readonly property string pollError: root.aiBridge ? String(root.aiBridge.lastError || "") : ""
    readonly property bool restarting: !!(root.aiBridge && root.aiBridge.restarting)
    property string actionStatus: ""
    property bool actionFailed: false
    property string lastCommandLabel: ""
    property bool killConfirmPending: false

    readonly property bool online: !!(root.aiBridge && root.aiBridge.statusAvailable && root.detail)
    readonly property var clients: root.detail ? root.detail.clients : []
    readonly property var locks: root.detail ? root.detail.locks : []
    readonly property var awaiting: root.detail ? root.detail.awaitingHuman : []
    readonly property bool busy: !!((root.aiBridge && root.aiBridge.actionBusy)
        || root.restarting || root.copyCmd.busy || root.playbookCmd.busy)
    readonly property string gateReason: {
        if (!root.aiBridge) return "AI bridge model is not available";
        if (!root.probed) return "Waiting for the bridge status probe…";
        if (!root.online) return "AI browser bridge is offline — start or restart it first";
        if (root.restarting) return "Bridge restart is in progress…";
        if (root.busy) return "Another bridge action is still running…";
        return "";
    }
    readonly property bool actionsEnabled: root.gateReason === ""
    readonly property var tabs: {
        var d = root.detail;
        if (!d) return [];
        if (Array.isArray(d.tabs) && d.tabs.length > 0) return d.tabs;
        var out = [];
        var seen = {};
        var lockList = d.locks || [];
        for (var i = 0; i < lockList.length; i++) {
            var lock = lockList[i];
            if (!lock || lock.tabId === undefined || lock.tabId === null) continue;
            var key = String(lock.tabId);
            if (seen[key]) continue;
            seen[key] = true;
            out.push({
                id: lock.tabId,
                title: String(lock.agentName || "agent") + " lock",
                url: root.tabUrlFor(lock.tabId),
                active: false,
                agent: String(lock.agentName || ""),
                lease: lock.lease === true,
                awaiting: false
            });
        }
        var waitList = d.awaitingHuman || [];
        for (var j = 0; j < waitList.length; j++) {
            var wait = waitList[j];
            if (!wait || wait.tabId === null || wait.tabId === undefined) continue;
            var waitKey = String(wait.tabId);
            if (seen[waitKey]) continue;
            seen[waitKey] = true;
            out.push({
                id: wait.tabId,
                title: String(wait.agentName || "agent") + " · " + String(wait.kind || "approval"),
                url: String(wait.url || ""),
                active: true,
                agent: String(wait.agentName || ""),
                lease: false,
                awaiting: true
            });
        }
        return out;
    }
    readonly property color connectionColor: {
        if (!root.probed) return Theme.Tokens.textMuted;
        if (!root.online) return Theme.Tokens.stateDanger;
        if (root.aiBridge && root.aiBridge.chromeConnected) return Theme.Tokens.stateSuccess;
        return Theme.Tokens.stateWarning;
    }
    readonly property string connectionText: {
        if (!root.probed) return "Connecting…";
        if (!root.online) return "Bridge offline";
        var chrome = root.detail && root.detail.chromeConnected
            ? "Chrome connected" : "Chrome disconnected";
        var windowLabel = root.detail && root.detail.aiWindowId !== null
            ? "window #" + root.detail.aiWindowId : "no AI window";
        return chrome + " · " + windowLabel;
    }

    anchors.fill: parent
    visible: lifecycle.active

    Timer {
        id: killConfirmTimer
        interval: 4000
        repeat: false
        onTriggered: {
            root.killConfirmPending = false;
            if (root.actionStatus.indexOf("Confirm Kill All") === 0)
                root.actionStatus = "Kill All cancelled (confirmation timed out)";
        }
    }

    function open() { lifecycle.open(); }
    function close() { lifecycle.requestClose("close"); }
    function toggle() { lifecycle.toggle(); }

    function setPanelActive(active) {
        if (!root.aiBridge) return;
        root.aiBridge.fastPoll = !!active;
        if (active && typeof root.aiBridge.refresh === "function") root.aiBridge.refresh();
    }

    function refresh() {
        if (root.aiBridge && typeof root.aiBridge.refresh === "function") root.aiBridge.refresh();
    }

    function tabUrlFor(tabId) {
        var waiting = root.awaiting;
        for (var i = 0; i < waiting.length; i++) {
            if (waiting[i] && waiting[i].tabId !== null && waiting[i].tabId !== undefined
                    && Number(waiting[i].tabId) === Number(tabId))
                return String(waiting[i].url || "");
        }
        return "";
    }

    function describeAction(label, success, error) {
        root.actionFailed = !success;
        if (success) {
            root.actionStatus = (label || "Action") + " completed";
            return;
        }
        var message = String(error || "bridge action failed");
        if (message.length > 240) message = message.substring(0, 237) + "...";
        root.actionStatus = message;
    }

    function sendAction(command, id, label) {
        if (!root.aiBridge || typeof root.aiBridge.runAction !== "function") {
            root.actionFailed = true;
            root.actionStatus = "AI bridge model is not available";
            return;
        }
        if (root.gateReason !== "") {
            root.actionFailed = true;
            root.actionStatus = root.gateReason;
            return;
        }
        if (command !== "kill-all") {
            root.killConfirmPending = false;
            killConfirmTimer.stop();
        }
        root.lastCommandLabel = label || "Action";
        root.actionFailed = false;
        var accepted = root.aiBridge.runAction(command, id, function(success, result, error) {
            root.describeAction(label, success, error);
        });
        if (!accepted) {
            root.actionFailed = true;
            root.actionStatus = String(root.aiBridge.lastError || "AI bridge is offline");
        }
    }

    function requestKillAll() {
        if (root.gateReason !== "") {
            root.actionFailed = true;
            root.actionStatus = root.gateReason;
            return;
        }
        if (!root.killConfirmPending) {
            root.killConfirmPending = true;
            root.actionFailed = false;
            root.actionStatus = "Confirm Kill All: press again within 4s to stop every AI agent";
            killConfirmTimer.restart();
            return;
        }
        root.killConfirmPending = false;
        killConfirmTimer.stop();
        root.runRequest("kill-all", "Emergency kill-switch");
    }

    function runRequest(command, label) {
        root.sendAction(command, "", label);
    }

    function resolveHandoff(id, action, label) {
        root.sendAction(action, id, label);
    }

    function resumeHandoff(item) {
        root.resolveHandoff(item && item.id, "resume",
            item && item.kind === "approval" ? "Approve" : "Resume");
    }

    function abortHandoff(item) {
        root.resolveHandoff(item && item.id, "abort",
            item && item.kind === "approval" ? "Deny" : "Abort");
    }

    function markdownFor(tab) {
        if (!tab) return "";
        var url = String(tab.url || "");
        if (url === "") return "";
        var title = String(tab.title
            || ("Tab " + (tab.id !== undefined && tab.id !== null ? tab.id : "")));
        title = title.replace(/\\/g, "\\\\").replace(/\[/g, "\\[").replace(/\]/g, "\\]");
        return "[" + title + "](" + url + ")";
    }

    function copyMarkdown(tab) {
        if (root.copyCmd.busy) return;
        var text = root.markdownFor(tab);
        if (text === "") {
            root.actionFailed = true;
            root.actionStatus = "No URL available to copy as Markdown";
            return;
        }
        root.lastCommandLabel = "Copy Markdown link";
        root.actionFailed = false;
        root.copyCmd.stdinEnabled = true;
        if (!root.copyCmd.run(["wl-copy"])) {
            root.copyCmd.stdinEnabled = false;
            root.actionFailed = true;
            root.actionStatus = "Clipboard writer is busy";
            return;
        }
        Qt.callLater(function() {
            if (!root.copyCmd.running) return;
            try { root.copyCmd.process.write(text); } catch (error) {}
            root.copyCmd.stdinEnabled = false;
        });
    }

    function copyAwaitingMarkdown(item) {
        if (!item) return;
        root.copyMarkdown({
            id: item.tabId !== null && item.tabId !== undefined ? item.tabId : item.id,
            title: String(item.agentName || "agent") + " · " + String(item.kind || "approval"),
            url: item.url || ""
        });
    }

    function runPlaybook(name) {
        if (!root.online || root.playbookCmd.busy) return;
        root.lastCommandLabel = "Playbook " + name;
        root.actionFailed = false;
        root.playbookCmd.run(["node", root.ctlPath, "playbook", "run", String(name)]);
    }

    function openPendingDocument() {
        if (root.openDocCmd.busy) return;
        root.openDocCmd.run(["xdg-open", root.pendingDocPath]);
    }

    function restartBridge() {
        if (!root.aiBridge || typeof root.aiBridge.restartBridge !== "function") {
            root.actionFailed = true;
            root.actionStatus = "AI bridge model does not support restart";
            return;
        }
        root.killConfirmPending = false;
        killConfirmTimer.stop();
        root.actionFailed = false;
        root.actionStatus = "Restarting Nox Browser Bridge…";
        var accepted = root.aiBridge.restartBridge(function(success, code, detail) {
            root.actionFailed = !success;
            var exitText = (code !== undefined && code !== null && Number(code) >= 0)
                ? " (exit " + code + ")" : "";
            if (success) {
                root.actionStatus = "Bridge restarted" + exitText
                    + " — status re-probed: online";
                root.refresh();
            } else {
                root.actionStatus = "Bridge restart failed" + exitText + ": "
                    + String(detail || "bridge did not come back online");
            }
            if (root.actionStatus.length > 240)
                root.actionStatus = root.actionStatus.substring(0, 237) + "...";
        });
        if (!accepted) {
            root.actionFailed = true;
            root.actionStatus = "Bridge restart is already in progress";
        }
    }

    property Components.Command copyCmd: Components.Command {
        label: "Copy Markdown link"
        onExited: function (code) {
            root.actionFailed = code !== 0;
            if (code === 0) {
                root.actionStatus = (root.lastCommandLabel || "Copied") + " completed";
            } else {
                var message = root.copyCmd.failureText();
                if (message.length > 240) message = message.substring(0, 237) + "...";
                root.actionStatus = message;
            }
        }
    }

    property Components.Command playbookCmd: Components.Command {
        label: "AI bridge playbook"
        onExited: function (code) {
            root.actionFailed = code !== 0;
            if (code === 0) {
                root.actionStatus = (root.lastCommandLabel || "Playbook") + " completed";
            } else {
                var message = root.playbookCmd.failureText();
                if (message.length > 240) message = message.substring(0, 237) + "...";
                root.actionStatus = message;
            }
            root.refresh();
        }
    }

    property Components.Command openDocCmd: Components.Command {
        label: "Open pending-human.md"
        onExited: function (code) {
            root.actionFailed = code !== 0;
            if (code === 0) {
                root.actionStatus = "Opened " + root.pendingDocDisplay;
            } else {
                var message = root.openDocCmd.failureText();
                if (message.length > 240) message = message.substring(0, 237) + "...";
                root.actionStatus = message;
            }
        }
    }

    Connections {
        target: lifecycle
        function onOpened() { root.setPanelActive(true); }
        function onClosed() { root.setPanelActive(false); }
    }

    Connections {
        target: root.aiBridge
        function onRestartingChanged() {
            if (root.aiBridge && root.aiBridge.restarting) {
                root.actionFailed = false;
                root.actionStatus = "Restarting Nox Browser Bridge…";
            }
        }
    }

    Component.onCompleted: if (lifecycle.active) root.setPanelActive(true)
    Component.onDestruction: if (root.aiBridge) root.aiBridge.fastPoll = false

    FocusScope {
        id: focusRoot
        focus: lifecycle.interactive
        anchors.fill: parent
        Keys.onEscapePressed: lifecycle.requestClose("escape")

        Rectangle {
            anchors.fill: parent
            radius: Theme.Tokens.radiusXl
            color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh)
            border.color: Theme.Tokens.glass(Theme.Tokens.outlineDefault, Theme.Tokens.glassBorderAlpha)
            border.width: 1
            opacity: root.openProgress
            scale: 0.9 + 0.1 * root.openProgress
            transformOrigin: Item.TopRight
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.Tokens.spacingLg
                spacing: Theme.Tokens.spacingSm

                // ── Header ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.Tokens.spacingSm

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: "AI CONTROL CENTER"
                            color: Theme.Tokens.tonalPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.1
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingXs
                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: Theme.Tokens.scaled(7)
                                implicitHeight: Theme.Tokens.scaled(7)
                                radius: width / 2
                                color: root.connectionColor
                            }
                            Text {
                                Layout.fillWidth: true
                                text: root.connectionText
                                color: root.connectionColor
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                elide: Text.ElideRight
                            }
                        }
                    }
                    Components.TextButton {
                        id: restartBridgeButton
                        text: root.restarting ? "Restarting…" : "Restart bridge"
                        accessibleName: "Restart Nox Browser Bridge"
                        enabled: !root.restarting && !root.busy
                        onClicked: root.restartBridge()
                        Components.Tooltip {
                            target: restartBridgeButton
                            text: root.restarting ? "Bridge restart is in progress"
                                : root.busy ? "Another bridge action is running"
                                : "Run systemctl --user restart nox-browser-bridge.service and re-probe"
                        }
                    }
                    Components.IconButton {
                        iconText: "\uF021"
                        accessibleName: "Refresh AI bridge status"
                        enabled: !root.busy
                        onClicked: root.refresh()
                    }
                    Components.IconButton {
                        iconText: "\uF00D"
                        accessibleName: "Close AI control center"
                        onClicked: lifecycle.requestClose("closeButton")
                    }
                }

                Components.Divider { Layout.fillWidth: true }

                // ── Offline banner ──
                Rectangle {
                    visible: root.probed && !root.online
                    Layout.fillWidth: true
                    implicitHeight: offlineRow.implicitHeight + Theme.Tokens.spacingSm * 2
                    radius: Theme.Tokens.radiusMd
                    color: Theme.Tokens.glass(Theme.Tokens.stateDangerContainer, 0.78)
                    border.color: Theme.Tokens.stateDanger
                    border.width: 1

                    RowLayout {
                        id: offlineRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: Theme.Tokens.spacingMd
                        anchors.rightMargin: Theme.Tokens.spacingMd
                        anchors.topMargin: Theme.Tokens.spacingSm
                        spacing: Theme.Tokens.spacingSm

                        Text {
                            Layout.alignment: Qt.AlignTop
                            text: "\uF071"
                            color: Theme.Tokens.stateDanger
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.iconXs
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "Nox Browser Bridge is offline — "
                                + (root.pollError || "control socket unavailable")
                                + " · use Restart bridge above"
                            color: Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Text {
                    visible: root.gateReason !== ""
                    Layout.fillWidth: true
                    text: "Actions disabled: " + root.gateReason
                    color: Theme.Tokens.stateWarning
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    wrapMode: Text.Wrap
                }

                // ── Scrollable body ──
                Flickable {
                    id: scroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: body.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: body
                        width: scroll.width - Theme.Tokens.spacingSm
                        spacing: Theme.Tokens.spacingMd

                        // ── 1. Live Chrome tabs ──
                        Text {
                            text: "LIVE CHROME TABS"
                            color: Theme.Tokens.tonalPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.1
                        }

                        Text {
                            visible: root.online && root.tabs.length === 0
                            text: "No live Chrome tabs reported."
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            Layout.fillWidth: true
                        }

                        Repeater {
                            model: root.tabs
                            delegate: Rectangle {
                                id: tabRowCard
                                required property var modelData
                                readonly property string tabTitle: String(modelData.title
                                    || ("Tab " + modelData.id))
                                readonly property string tabUrl: String(modelData.url || "")
                                readonly property string tabAgent: String(modelData.agent || "")
                                Layout.fillWidth: true
                                implicitHeight: tabRow.implicitHeight + Theme.Tokens.spacingSm * 2
                                radius: Theme.Tokens.radiusMd
                                color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, Theme.Tokens.glassCardAlpha)
                                border.color: Theme.Tokens.glass(Theme.Tokens.outlineSubtle, Theme.Tokens.glassBorderAlpha)
                                border.width: 1

                                RowLayout {
                                    id: tabRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: Theme.Tokens.spacingSm
                                    spacing: Theme.Tokens.spacingSm

                                    Rectangle {
                                        Layout.alignment: Qt.AlignVCenter
                                        width: Theme.Tokens.scaled(8)
                                        height: Theme.Tokens.scaled(8)
                                        radius: width / 2
                                        color: tabRowCard.modelData.active === true
                                            ? Theme.Tokens.stateSuccess
                                            : tabRowCard.modelData.awaiting === true
                                                ? Theme.Tokens.stateWarning
                                                : Theme.Tokens.textMuted
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.Tokens.spacingXs

                                            Text {
                                                text: "tab " + tabRowCard.modelData.id
                                                color: Theme.Tokens.textMuted
                                                font.family: Theme.Tokens.typographyFontFamily
                                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: tabRowCard.tabTitle
                                                color: Theme.Tokens.textPrimary
                                                font.family: Theme.Tokens.typographyFontFamily
                                                font.pixelSize: Theme.Tokens.typographyBodySmall
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                visible: tabRowCard.tabAgent !== ""
                                                text: tabRowCard.tabAgent
                                                color: Theme.Tokens.textSecondary
                                                font.family: Theme.Tokens.typographyFontFamily
                                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                            }
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            visible: tabRowCard.tabUrl !== ""
                                            text: tabRowCard.tabUrl
                                            color: Theme.Tokens.stateInfo
                                            font.family: Theme.Tokens.typographyFontFamily
                                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                                            elide: Text.ElideMiddle
                                        }
                                    }
                                    Components.TextButton {
                                        text: "Copy Markdown"
                                        accessibleName: "Copy Markdown link for " + tabRowCard.tabTitle
                                        enabled: tabRowCard.tabUrl !== "" && !root.busy
                                        onClicked: root.copyMarkdown(tabRowCard.modelData)
                                    }
                                }
                            }
                        }

                        // ── 1b. Live agents & WS 9 tabs ──
                        Text {
                            text: "AGENTS & WS 9 TABS"
                            color: Theme.Tokens.tonalSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.1
                        }

                        Text {
                            visible: root.online && root.clients.length === 0 && root.locks.length === 0
                            text: "No AI agents connected to workspace 9."
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            Layout.fillWidth: true
                        }

                        Repeater {
                            model: root.clients
                            delegate: Rectangle {
                                id: agentRow
                                required property var modelData
                                readonly property var agentLocks: {
                                    var result = [];
                                    var source = root.locks;
                                    for (var i = 0; i < source.length; i++) {
                                        var lock = source[i];
                                        if ((lock.clientId && lock.clientId === agentRow.modelData.id)
                                                || (!lock.clientId && lock.agentName === agentRow.modelData.agentName))
                                            result.push(lock);
                                    }
                                    return result;
                                }
                                Layout.fillWidth: true
                                implicitHeight: agentLayout.implicitHeight + Theme.Tokens.spacingSm * 2
                                radius: Theme.Tokens.radiusMd
                                color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, Theme.Tokens.glassCardAlpha)
                                border.color: Theme.Tokens.glass(Theme.Tokens.outlineSubtle, Theme.Tokens.glassBorderAlpha)
                                border.width: 1

                                RowLayout {
                                    id: agentLayout
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: Theme.Tokens.spacingMd
                                    anchors.rightMargin: Theme.Tokens.spacingMd
                                    anchors.topMargin: Theme.Tokens.spacingSm
                                    spacing: Theme.Tokens.spacingSm

                                    Rectangle {
                                        Layout.alignment: Qt.AlignVCenter
                                        width: Theme.Tokens.scaled(10)
                                        height: Theme.Tokens.scaled(10)
                                        radius: width / 2
                                        color: AiBridgeStatus.groupColorFor(agentRow.modelData.groupColor)
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: agentRow.modelData.agentName
                                        color: Theme.Tokens.textPrimary
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyBodyMedium
                                        font.bold: true
                                        elide: Text.ElideRight
                                    }
                                    Repeater {
                                        model: agentRow.agentLocks
                                        delegate: Rectangle {
                                            required property var modelData
                                            Layout.alignment: Qt.AlignVCenter
                                            implicitWidth: lockText.implicitWidth + Theme.Tokens.spacingSm * 2
                                            implicitHeight: Theme.Tokens.scaled(22)
                                            radius: Theme.Tokens.radiusSm
                                            color: Theme.Tokens.glass(Theme.Tokens.stateWarningContainer, 0.78)
                                            border.color: Theme.Tokens.stateWarning
                                            border.width: 1

                                            Text {
                                                id: lockText
                                                anchors.centerIn: parent
                                                text: "\uF023 tab " + modelData.tabId
                                                    + (modelData.lease ? " lease" : "")
                                                color: Theme.Tokens.stateOnWarningContainer
                                                font.family: Theme.Tokens.typographyFontFamily
                                                font.pixelSize: Theme.Tokens.typographyLabelSmall
                                            }
                                        }
                                    }
                                    Text {
                                        visible: agentRow.agentLocks.length === 0
                                        text: "no locks"
                                        color: Theme.Tokens.textMuted
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    }
                                }
                            }
                        }

                        // ── 2. Attention queue ──
                        Text {
                            text: "ATTENTION QUEUE"
                            color: Theme.Tokens.stateWarning
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.1
                        }

                        Text {
                            visible: root.online && root.awaiting.length === 0
                            text: "Nothing awaiting human input."
                            color: Theme.Tokens.textMuted
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            Layout.fillWidth: true
                        }

                        Repeater {
                            model: root.awaiting
                            delegate: Rectangle {
                                id: pendingCard
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: pendingColumn.implicitHeight + Theme.Tokens.spacingMd * 2
                                radius: Theme.Tokens.radiusMd
                                color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainer, Theme.Tokens.glassCardAlpha)
                                border.color: Theme.Tokens.stateWarning
                                border.width: 1

                                ColumnLayout {
                                    id: pendingColumn
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: Theme.Tokens.spacingMd
                                    anchors.rightMargin: Theme.Tokens.spacingMd
                                    anchors.topMargin: Theme.Tokens.spacingMd
                                    spacing: Theme.Tokens.spacingXs

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.Tokens.spacingSm

                                        Text {
                                            text: pendingCard.modelData.kind.toUpperCase()
                                            color: Theme.Tokens.stateWarning
                                            font.family: Theme.Tokens.typographyFontFamily
                                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                                            font.bold: true
                                            font.letterSpacing: 0.8
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: pendingCard.modelData.agentName
                                            color: Theme.Tokens.textPrimary
                                            font.family: Theme.Tokens.typographyFontFamily
                                            font.pixelSize: Theme.Tokens.typographyBodySmall
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            visible: pendingCard.modelData.tabId !== null
                                            text: pendingCard.modelData.tabId !== null
                                                ? "tab " + pendingCard.modelData.tabId : ""
                                            color: Theme.Tokens.textMuted
                                            font.family: Theme.Tokens.typographyFontFamily
                                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: pendingCard.modelData.reason
                                        color: Theme.Tokens.textPrimary
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyBodySmall
                                        wrapMode: Text.Wrap
                                    }

                                    Text {
                                        visible: pendingCard.modelData.url !== ""
                                        Layout.fillWidth: true
                                        text: pendingCard.modelData.url
                                        color: Theme.Tokens.stateInfo
                                        font.family: Theme.Tokens.typographyFontFamily
                                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                                        elide: Text.ElideMiddle
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.topMargin: Theme.Tokens.spacingXs
                                        spacing: Theme.Tokens.spacingXs

                                        Components.TextButton {
                                            text: pendingCard.modelData.kind === "approval" ? "Approve" : "Resume"
                                            accessibleName: (pendingCard.modelData.kind === "approval" ? "Approve " : "Resume ")
                                                + pendingCard.modelData.agentName
                                            enabled: root.actionsEnabled
                                            onClicked: root.resumeHandoff(pendingCard.modelData)
                                        }
                                        Components.TextButton {
                                            text: pendingCard.modelData.kind === "approval" ? "Deny" : "Abort"
                                            accessibleName: (pendingCard.modelData.kind === "approval" ? "Deny " : "Abort ")
                                                + pendingCard.modelData.agentName
                                            enabled: root.actionsEnabled
                                            onClicked: root.abortHandoff(pendingCard.modelData)
                                        }
                                        Components.TextButton {
                                            visible: pendingCard.modelData.url !== ""
                                            text: "Copy Markdown"
                                            accessibleName: "Copy Markdown link for " + pendingCard.modelData.agentName
                                            enabled: !root.busy
                                            onClicked: root.copyAwaitingMarkdown(pendingCard.modelData)
                                        }
                                        Item { Layout.fillWidth: true }
                                        Components.TextButton {
                                            text: "Jump to WS 9"
                                            enabled: root.actionsEnabled
                                            onClicked: root.runRequest("peek-ws9", "Jump to WS 9")
                                        }
                                        Components.TextButton {
                                            text: "Pull Tab Here"
                                            enabled: root.actionsEnabled
                                            onClicked: root.runRequest("pull-ai-tab", "Pull Tab Here")
                                        }
                                    }
                                }
                            }
                        }

                        // ── 3. Playbooks & pending human log ──
                        Text {
                            text: "PLAYBOOKS & PENDING HUMAN LOG"
                            color: Theme.Tokens.tonalTertiary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.1
                        }

                        Repeater {
                            model: root.playbooks
                            delegate: RowLayout {
                                id: playbookRow
                                required property string modelData
                                Layout.fillWidth: true
                                spacing: Theme.Tokens.spacingSm

                                Text {
                                    Layout.fillWidth: true
                                    text: playbookRow.modelData
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyBodySmall
                                    elide: Text.ElideRight
                                }
                                Components.TextButton {
                                    text: "Run"
                                    accessibleName: "Run playbook " + playbookRow.modelData
                                    enabled: root.actionsEnabled
                                    onClicked: root.runPlaybook(playbookRow.modelData)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                Text {
                                    text: "Pending human log"
                                    color: Theme.Tokens.textPrimary
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyBodySmall
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: root.pendingDocDisplay
                                    color: Theme.Tokens.textMuted
                                    font.family: Theme.Tokens.typographyFontFamily
                                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                                    elide: Text.ElideMiddle
                                }
                            }
                            Components.TextButton {
                                text: "Open pending-human.md"
                                accessibleName: "Open pending-human.md"
                                onClicked: root.openPendingDocument()
                            }
                        }

                        // ── 4. Quick controls ──
                        Text {
                            text: "QUICK CONTROLS"
                            color: Theme.Tokens.tonalPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: true
                            font.letterSpacing: 1.1
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.Tokens.spacingSm

                            Components.TextButton {
                                Layout.fillWidth: true
                                text: "Send Active Tab → WS 9"
                                accessibleName: "Send active Chrome tab to workspace 9"
                                enabled: root.actionsEnabled
                                onClicked: root.runRequest("send-active-tab", "Send Active Tab")
                            }
                            Components.TextButton {
                                Layout.fillWidth: true
                                text: "Pull AI Tab Here"
                                enabled: root.actionsEnabled
                                onClicked: root.runRequest("pull-ai-tab", "Pull AI Tab Here")
                            }
                        }

                        Components.TextButton {
                            Layout.fillWidth: true
                            text: "Jump to WS 9"
                            enabled: root.actionsEnabled
                            onClicked: root.runRequest("peek-ws9", "Jump to WS 9")
                        }

                        FocusScope {
                            id: killSwitch
                            Layout.fillWidth: true
                            implicitHeight: Theme.Tokens.scaled(44)
                            property bool hovered: false
                            property bool pressed: false
                            activeFocusOnTab: true
                            focus: false
                            enabled: root.actionsEnabled
                            opacity: enabled ? 1.0 : Theme.Tokens.opacityDisabled
                            scale: pressed ? 0.98 : hovered ? 1.01 : 1.0
                            Accessible.role: Accessible.Button
                            Accessible.name: "Emergency kill-switch: stop all AI agents"

                            Behavior on scale {
                                NumberAnimation {
                                    duration: Theme.Tokens.durationShort
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.Tokens.radiusPill
                                color: killSwitch.pressed
                                    ? Theme.Tokens.stateDangerContainer
                                    : killSwitch.hovered
                                        ? Theme.Tokens.withAlpha(Theme.Tokens.stateDanger, 0.88)
                                        : Theme.Tokens.stateDanger
                                border.color: killSwitch.activeFocus
                                    ? Theme.Tokens.outlineFocus : "transparent"
                                border.width: killSwitch.activeFocus ? 2 : 0
                            }
                            Text {
                                anchors.centerIn: parent
                                text: root.killConfirmPending
                                    ? "\uF071  CLICK AGAIN TO CONFIRM KILL ALL"
                                    : "\uF071  EMERGENCY KILL-SWITCH"
                                color: Theme.Tokens.stateOnDanger
                                font.family: Theme.Tokens.typographyFontFamily
                                font.pixelSize: Theme.Tokens.typographyLabelLarge
                                font.bold: true
                            }
                            HoverHandler {
                                cursorShape: Qt.PointingHandCursor
                                onHoveredChanged: killSwitch.hovered = hovered
                            }
                            TapHandler {
                                onPressedChanged: killSwitch.pressed = pressed
                                onTapped: {
                                    if (!killSwitch.enabled) return;
                                    killSwitch.forceActiveFocus();
                                    root.requestKillAll();
                                }
                            }
                            Keys.onSpacePressed: {
                                if (killSwitch.enabled)
                                    root.requestKillAll();
                            }
                            Keys.onReturnPressed: {
                                if (killSwitch.enabled)
                                    root.requestKillAll();
                            }
                            Components.Tooltip {
                                target: killSwitch
                                text: root.gateReason !== "" ? root.gateReason
                                    : (root.killConfirmPending
                                        ? "Press again within 4s to confirm"
                                        : "Stops every AI agent and closes its tab locks")
                            }
                        }
                    }
                }

                // ── Last action result ──
                Text {
                    visible: root.actionStatus !== ""
                    Layout.fillWidth: true
                    text: root.actionStatus
                    color: root.actionFailed ? Theme.Tokens.stateDanger : Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
        }
    }
}
