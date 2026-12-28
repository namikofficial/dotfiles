import QtQuick
import Quickshell._Window
import "../theme" as Theme
import "." as Local

// AiBridgePill.qml — nox-browser-bridge state in the bar's right zone.
//
// Reads the shared AiBridgeModel in shell.qml instead of spawning a
// `node ctl.js status` process per monitor. When the daemon is offline the
// pill hides; when online it shows AI (idle), AI <n> (active tabs), amber
// AI !<n> (awaiting human) or red CU LOCK (DesktopLock held).
Local.BarStatusPill {
    id: root

    property var aiBridge: null
    property bool menuOpen: false
    signal activated()

    readonly property var status: root.aiBridge ? root.aiBridge.status : null
    readonly property string state: root.aiBridge ? root.aiBridge.state : "offline"

    visible: root.status !== null
    occupied: true
    railItem: true
    minimumWidth: Theme.Tokens.scaled(40)
    horizontalPadding: Theme.Tokens.scaled(10)
    active: root.state === "locked" || root.state === "awaiting" || root.state === "active"

    readonly property string label: root.aiBridge ? root.aiBridge.label : "AI"
    readonly property color labelColor: {
        if (root.state === "locked") return Theme.Tokens.stateDanger;
        if (root.state === "awaiting") return Theme.Tokens.stateWarning;
        if (root.state === "active") return Theme.Tokens.textPrimary;
        return Theme.Tokens.textMuted;
    }
    tooltipText: {
        var base;
        if (root.state === "locked") base = "Computer-use lock active — AI is driving OS input";
        else if (root.state === "awaiting")
            base = root.status.awaiting + " AI agent" + (root.status.awaiting === 1 ? "" : "s")
                + " awaiting human input";
        else if (root.state === "active")
            base = root.status.active + " active AI tab" + (root.status.active === 1 ? "" : "s")
                + " on workspace 9";
        else base = "AI browser bridge idle";
        return base + " · click: AI control center · right-click: actions";
    }

    function runAction(command) {
        if (!root.aiBridge || typeof root.aiBridge.runAction !== "function") return;
        root.aiBridge.runAction(command, "", function() {});
    }

    onTapped: root.activated()
    onSecondaryTapped: root.menuOpen = !root.menuOpen

    Rectangle {
        width: Theme.Tokens.scaled(7)
        height: Theme.Tokens.scaled(7)
        radius: Theme.Tokens.scaled(4)
        color: root.state === "locked"
            ? Theme.Tokens.stateDanger
            : root.state === "awaiting"
                ? Theme.Tokens.stateWarning
                : root.state === "active"
                    ? Theme.Tokens.stateSuccess
                    : Theme.Tokens.textMuted
    }
    Text {
        text: root.label
        color: root.labelColor
        font.family: Theme.Tokens.typographyFontFamily
        font.pixelSize: Theme.Tokens.typographyLabelSmall
        font.bold: root.state === "locked" || root.state === "awaiting" || root.state === "active"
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
                                root.runAction(row.modelData.command);
                                root.menuOpen = false;
                            }
                        }
                    }
                }
            }
        }
    }
}
