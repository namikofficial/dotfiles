// AiBridgePanel — interactive AI Control Center for nox-browser-bridge.
//
// Toggled by `noxctl panel toggle ai-bridge` (SUPER+ALT+O) or the bar's
// AiBridgePill. Every control maps to a real nox-bridge-ctl command from
// nox-browser-bridge/src/server/ctl.ts (status, resume, abort, peek-ws9,
// pull-ai-tab, send-active-tab, kill-all). Status is polled once a second only
// while the panel is open, and the panel degrades to an offline banner when
// the bridge control socket is unreachable.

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

    property var detail: null
    property bool probed: false
    property string pollError: ""
    property string actionStatus: ""
    property bool actionFailed: false
    property string lastCommandLabel: ""

    readonly property bool online: root.detail !== null
    readonly property var clients: root.detail ? root.detail.clients : []
    readonly property var locks: root.detail ? root.detail.locks : []
    readonly property var awaiting: root.detail ? root.detail.awaitingHuman : []
    readonly property bool busy: root.actionCmd.busy
    readonly property color connectionColor: {
        if (!root.probed) return Theme.Tokens.textMuted;
        if (!root.online) return Theme.Tokens.stateDanger;
        if (root.detail && root.detail.chromeConnected) return Theme.Tokens.stateSuccess;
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

    function open() { lifecycle.open(); }
    function close() { lifecycle.requestClose("close"); }
    function toggle() { lifecycle.toggle(); }

    function poll() {
        if (!lifecycle.active || root.probe.busy) return;
        root.probe.run(["node", root.ctlPath, "status", "--json"]);
    }

    function runCtl(args, label) {
        if (root.actionCmd.busy || !root.online) return;
        root.lastCommandLabel = label || "Action";
        var argv = ["node", root.ctlPath];
        for (var i = 0; i < args.length; i++) argv.push(String(args[i]));
        root.actionCmd.run(argv);
    }

    function runRequest(command, label) {
        root.runCtl([command], label);
    }

    function resolveHandoff(id, action, label) {
        var args = [action];
        if (id && String(id).length > 0) args.push(String(id));
        root.runCtl(args, label);
    }

    function resumeHandoff(item) {
        root.resolveHandoff(item && item.id, "resume",
            item && item.kind === "approval" ? "Approve" : "Resume");
    }

    function abortHandoff(item) {
        root.resolveHandoff(item && item.id, "abort",
            item && item.kind === "approval" ? "Deny" : "Abort");
    }

    function runPlaybook(name) {
        root.runCtl(["playbook", "run", name], "Playbook " + name);
    }

    function openPendingDocument() {
        if (root.openDocCmd.busy) return;
        root.openDocCmd.run(["xdg-open", root.pendingDocPath]);
    }

    property Components.Command probe: Components.Command {
        label: "AI bridge status"
        onExited: function (code) {
            root.probed = true;
            if (code === 0) {
                var parsed = AiBridgeStatus.parseDetail(root.probe.output);
                root.detail = parsed;
                root.pollError = parsed ? "" : "Unexpected status response";
            } else {
                root.detail = null;
                root.pollError = root.probe.errorOutput.trim()
                    || "nox-browser-bridge is not running";
            }
        }
    }

    property Components.Command actionCmd: Components.Command {
        label: "AI bridge action"
        onExited: function (code) {
            root.actionFailed = code !== 0;
            if (code === 0) {
                root.actionStatus = (root.lastCommandLabel || "Action") + " completed";
            } else {
                var message = root.actionCmd.failureText();
                if (message.length > 240) message = message.substring(0, 237) + "...";
                root.actionStatus = message;
            }
            root.poll();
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

    Timer {
        id: pollTimer
        interval: 1000
        repeat: true
        running: lifecycle.interactive
        onTriggered: root.poll()
    }

    Connections {
        target: lifecycle
        function onOpened() { root.poll(); }
    }

    Component.onCompleted: if (lifecycle.active) root.poll()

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

                    Text {
                        Layout.fillWidth: true
                        text: "AI CONTROL CENTER"
                        color: Theme.Tokens.tonalPrimary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                        font.letterSpacing: 1.1
                    }
                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        width: Theme.Tokens.scaled(8)
                        height: Theme.Tokens.scaled(8)
                        radius: width / 2
                        color: root.connectionColor
                    }
                    Text {
                        Layout.maximumWidth: Theme.Tokens.scaled(220)
                        text: root.connectionText
                        color: root.connectionColor
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        elide: Text.ElideRight
                    }
                    Components.IconButton {
                        iconText: "\uF021"
                        accessibleName: "Refresh AI bridge status"
                        enabled: !root.probe.busy
                        onClicked: root.poll()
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
                            color: Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                            wrapMode: Text.Wrap
                        }
                    }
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

                        // ── 1. Live agents & WS 9 tabs ──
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
                                            enabled: root.online && !root.actionCmd.busy
                                            onClicked: root.resumeHandoff(pendingCard.modelData)
                                        }
                                        Components.TextButton {
                                            text: pendingCard.modelData.kind === "approval" ? "Deny" : "Abort"
                                            accessibleName: (pendingCard.modelData.kind === "approval" ? "Deny " : "Abort ")
                                                + pendingCard.modelData.agentName
                                            enabled: root.online && !root.actionCmd.busy
                                            onClicked: root.abortHandoff(pendingCard.modelData)
                                        }
                                        Item { Layout.fillWidth: true }
                                        Components.TextButton {
                                            text: "Jump to WS 9"
                                            enabled: root.online && !root.actionCmd.busy
                                            onClicked: root.runRequest("peek-ws9", "Jump to WS 9")
                                        }
                                        Components.TextButton {
                                            text: "Pull Tab Here"
                                            enabled: root.online && !root.actionCmd.busy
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
                                    enabled: root.online && !root.actionCmd.busy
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
                                enabled: root.online && !root.actionCmd.busy
                                onClicked: root.runRequest("send-active-tab", "Send Active Tab")
                            }
                            Components.TextButton {
                                Layout.fillWidth: true
                                text: "Pull AI Tab Here"
                                enabled: root.online && !root.actionCmd.busy
                                onClicked: root.runRequest("pull-ai-tab", "Pull AI Tab Here")
                            }
                        }

                        Components.TextButton {
                            Layout.fillWidth: true
                            text: "Jump to WS 9"
                            enabled: root.online && !root.actionCmd.busy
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
                            enabled: root.online && !root.actionCmd.busy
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
                                text: "\uF071  EMERGENCY KILL-SWITCH"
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
                                    root.runRequest("kill-all", "Emergency kill-switch");
                                }
                            }
                            Keys.onSpacePressed: {
                                if (killSwitch.enabled)
                                    root.runRequest("kill-all", "Emergency kill-switch");
                            }
                            Keys.onReturnPressed: {
                                if (killSwitch.enabled)
                                    root.runRequest("kill-all", "Emergency kill-switch");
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
