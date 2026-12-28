// WindowThumb — live ScreencopyView thumbnail for a Hyprland toplevel.
// Used by WorkspaceOverview (workspace grid and Alt+Tab switcher).

import QtQuick
import Quickshell.Wayland
import "../../theme" as Theme

Item {
    id: root

    property var client: null
    property bool live: false
    property bool selected: false
    property bool hovered: false
    signal activated(var client)

    readonly property var surface: client && client.wayland ? client.wayland : null
    readonly property string title: client && client.title ? String(client.title).trim() : ""
    readonly property string appName: {
        if (!client) return "Window";
        var raw = "";
        if (client.wayland && client.wayland.appId) raw = String(client.wayland.appId);
        else if (client.initialClass) raw = String(client.initialClass);
        if (raw === "") return "Window";
        var parts = raw.split(".");
        var label = parts[parts.length - 1].replace(/[-_]+/g, " ");
        return label.charAt(0).toUpperCase() + label.slice(1);
    }
    readonly property string address: client && client.address ? String(client.address) : ""

    Accessible.role: Accessible.Button
    Accessible.name: (title || appName) + ", " + appName

    Rectangle {
        anchors.fill: parent
        radius: Theme.Tokens.radiusMd
        color: Theme.Tokens.surfaceSurface2
        border.color: root.selected ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
        border.width: root.selected ? 2 : 1
        clip: true

        ScreencopyView {
            id: preview
            anchors.fill: parent
            anchors.bottomMargin: caption.visible ? caption.height : 0
            captureSource: root.surface
            live: root.live && root.surface !== null && root.visible
            paintCursor: false
            constraintSize: Qt.size(960, 540)
        }

        // Placeholder while the first frame has not arrived (or capture is
        // unavailable, e.g. on a window with no wl_surface yet).
        Rectangle {
            anchors.fill: preview
            visible: !preview.hasContent
            color: Theme.Tokens.surfaceSurfaceContainerHigh
            Column {
                anchors.centerIn: parent
                spacing: Theme.Tokens.spacingXs
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "\uF2D2"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.iconLg
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, preview.width - Theme.Tokens.scaled(16))
                    text: root.title || root.appName
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
            }
        }

        Rectangle {
            id: caption
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Theme.Tokens.scaled(36)
            color: root.selected
                ? Theme.Tokens.tonalPrimaryContainer
                : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.88)
            Row {
                anchors.fill: parent
                anchors.leftMargin: Theme.Tokens.spacingSm
                anchors.rightMargin: Theme.Tokens.spacingSm
                spacing: Theme.Tokens.scaled(6)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\uF2D2"
                    color: Theme.Tokens.tonalSecondary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width * 0.4)
                    text: root.appName
                    color: Theme.Tokens.tonalSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.bold: true
                    elide: Text.ElideRight
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - x - Theme.Tokens.scaled(4))
                    text: root.title || "Untitled"
                    color: root.selected ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelMedium
                    elide: Text.ElideRight
                }
            }
        }
    }

    HoverHandler {
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: root.hovered = hovered
    }
    TapHandler {
        onTapped: root.activated(root.client)
    }
}
