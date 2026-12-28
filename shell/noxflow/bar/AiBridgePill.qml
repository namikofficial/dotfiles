import QtQuick
import Quickshell._Window
import "../theme" as Theme
import "." as Local

// AiBridgePill.qml — nox-browser-bridge state in the bar's right zone.
//
// Reads the shared AiBridgeModel in shell.qml instead of spawning a
// `node ctl.js status` process per monitor. The pill is always present and
// clickable, even when the bridge is offline: it never hides on a failed probe.
// States: dimmed "Bridge offline", amber "Chrome disconnected", danger
// "CU LOCK", warning "AI !<n>" (awaiting human), accent "AI Ready (N)".
Local.BarStatusPill {
    id: root

    property var aiBridge: null
    property bool menuOpen: false
    property string feedbackText: ""
    property bool feedbackFailed: false
    signal activated()

    readonly property bool hasBridge: !!root.aiBridge
    readonly property bool online: root.hasBridge && root.aiBridge.statusAvailable === true
    readonly property bool offline: !root.online
    readonly property bool chromeConnected: root.hasBridge && root.aiBridge.chromeConnected === true
    readonly property bool desktopLocked: root.hasBridge && root.aiBridge.desktopLocked === true
    readonly property int activeCount: root.hasBridge ? Number(root.aiBridge.activeAgents || 0) : 0
    readonly property int awaitingCount: root.hasBridge ? Number(root.aiBridge.awaitingHuman || 0) : 0
    readonly property string state: {
        if (root.offline) return "offline";
        if (root.desktopLocked) return "locked";
        if (root.awaitingCount > 0) return "awaiting";
        if (!root.chromeConnected) return "chrome-disconnected";
        return "ready";
    }

    occupied: true
    railItem: true
    minimumWidth: Theme.Tokens.scaled(40)
    horizontalPadding: Theme.Tokens.scaled(10)
    active: root.state === "locked" || root.state === "awaiting"
        || (root.state === "ready" && root.activeCount > 0)
    opacity: root.state === "offline" ? 0.62 : 1.0

    readonly property string label: {
        if (root.state === "offline") return "Bridge offline";
        if (root.state === "locked") return "CU LOCK";
        if (root.state === "awaiting") return "AI !" + root.awaitingCount;
        if (root.state === "chrome-disconnected") return "Chrome disconnected";
        return "AI Ready (" + root.activeCount + ")";
    }
    readonly property color labelColor: {
        if (root.state === "offline") return Theme.Tokens.textMuted;
        if (root.state === "locked") return Theme.Tokens.stateDanger;
        if (root.state === "awaiting" || root.state === "chrome-disconnected")
            return Theme.Tokens.stateWarning;
        return Theme.Tokens.textPrimary;
    }
    readonly property color dotColor: {
        if (root.state === "offline") return Theme.Tokens.textMuted;
        if (root.state === "locked") return Theme.Tokens.stateDanger;
        if (root.state === "awaiting" || root.state === "chrome-disconnected")
            return Theme.Tokens.stateWarning;
        return Theme.Tokens.tonalPrimary;
    }
    tooltipText: {
        var base;
        if (root.state === "offline")
            base = "Bridge offline — click to open AI control center and start/restart";
        else if (root.state === "locked")
            base = "Computer-use lock active — AI is driving OS input";
        else if (root.state === "awaiting")
            base = root.awaitingCount + " AI agent" + (root.awaitingCount === 1 ? "" : "s")
                + " awaiting human input";
        else if (root.state === "chrome-disconnected")
            base = "AI bridge online, Chrome disconnected — click to open AI control center";
        else
            base = "AI Ready (" + root.activeCount + ") — "
                + root.activeCount + " active AI tab" + (root.activeCount === 1 ? "" : "s")
                + " on workspace 9";
        return base + " · click: AI control center · right-click: actions";
    }

    function showFeedback(message, failed) {
        var text = String(message || "");
        if (text.length > 240) text = text.substring(0, 237) + "...";
        root.feedbackText = text;
        root.feedbackFailed = !!failed;
        feedbackTimer.restart();
    }

    function runAction(command, label) {
        var actionLabel = label || command;
        if (!root.aiBridge || typeof root.aiBridge.runAction !== "function") {
            root.showFeedback(actionLabel + " failed: AI bridge unavailable", true);
            return;
        }
        root.showFeedback(actionLabel + " requested…", false);
        var accepted = root.aiBridge.runAction(command, "", function(success, result, error) {
            if (success) root.showFeedback(actionLabel + " completed", false);
            else root.showFeedback(actionLabel + " failed: "
                + String(error || "bridge error"), true);
        });
        if (!accepted) {
            root.showFeedback(actionLabel + " failed: "
                + String(root.aiBridge.lastError || "bridge unavailable"), true);
        }
    }

    onTapped: {
        if (root.offline && root.aiBridge) {
            if (typeof root.aiBridge.restartBridge === "function" && !root.aiBridge.restarting)
                root.aiBridge.restartBridge();
            else if (typeof root.aiBridge.refresh === "function")
                root.aiBridge.refresh();
        }
        root.activated();
    }
    onSecondaryTapped: root.menuOpen = !root.menuOpen

    Timer {
        id: feedbackTimer
        interval: 4000
        repeat: false
        onTriggered: root.feedbackText = ""
    }

    Rectangle {
        width: Theme.Tokens.scaled(7)
        height: Theme.Tokens.scaled(7)
        radius: Theme.Tokens.scaled(4)
        color: root.dotColor
    }
    Text {
        text: root.label
        color: root.labelColor
        font.family: Theme.Tokens.typographyFontFamily
        font.pixelSize: Theme.Tokens.typographyLabelSmall
        font.bold: root.state === "locked" || root.state === "awaiting"
            || root.state === "ready"
    }

    PopupWindow {
        id: actionMenu
        visible: root.menuOpen
        grabFocus: true
        anchor.window: root.window ? root.window : null
        anchor.item: root
        anchor.rect.x: -Theme.Tokens.scaled(Theme.Tokens.spacingXs)
        anchor.rect.y: root.height + Theme.Tokens.scaled(Theme.Tokens.spacingXs)
        implicitWidth: Theme.Tokens.scaled(168)
        implicitHeight: list.implicitHeight + Theme.Tokens.scaled(Theme.Tokens.spacingSm) * 2
        color: "transparent"

        onClosed: root.menuOpen = false

        Rectangle {
            anchors.fill: parent
            radius: Theme.Tokens.radiusSm
            color: Theme.Tokens.surfaceSurfaceContainerHigh
            border.color: Theme.Tokens.outlineStrong
            border.width: 1

            Column {
                id: list
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.Tokens.scaled(Theme.Tokens.spacingSm)
                spacing: Theme.Tokens.scaled(2)

                Repeater {
                    model: [
                        { label: "Pull AI Tab", command: "pull-ai-tab" },
                        { label: "Resume", command: "resume" },
                        { label: "Kill All", command: "kill-all" }
                    ]
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        width: list.width
                        height: Theme.Tokens.scaled(30)
                        radius: Theme.Tokens.radiusXs
                        color: rowHover.hovered ? Theme.Tokens.surfaceSurfaceHighest : "transparent"

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.Tokens.scaled(Theme.Tokens.spacingSm)
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.label
                            color: row.modelData.command === "kill-all"
                                ? Theme.Tokens.stateDanger : Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyBodySmall
                        }
                        HoverHandler {
                            id: rowHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            onTapped: {
                                root.runAction(row.modelData.command, row.modelData.label);
                                root.menuOpen = false;
                            }
                        }
                    }
                }
            }
        }
    }

    PopupWindow {
        id: feedbackPopup
        visible: root.feedbackText !== ""
        grabFocus: false
        anchor.window: root.window ? root.window : null
        anchor.item: root
        anchor.rect.x: -Theme.Tokens.scaled(Theme.Tokens.spacingMd)
        anchor.rect.y: root.height + Theme.Tokens.scaled(Theme.Tokens.spacingXs)
        implicitWidth: Theme.Tokens.scaled(260)
        implicitHeight: feedbackLabel.implicitHeight + Theme.Tokens.scaled(Theme.Tokens.spacingSm) * 2
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            radius: Theme.Tokens.radiusMd
            color: Theme.Tokens.surfaceInverseSurface
            border.color: root.feedbackFailed
                ? Theme.Tokens.stateDanger : Theme.Tokens.outlineStrong
            border.width: 1
        }
        Text {
            id: feedbackLabel
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.Tokens.scaled(Theme.Tokens.spacingSm)
            text: root.feedbackText
            color: root.feedbackFailed
                ? Theme.Tokens.stateDanger : Theme.Tokens.surfaceInverseOnSurface
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyBodySmall
            wrapMode: Text.Wrap
        }
    }
}
