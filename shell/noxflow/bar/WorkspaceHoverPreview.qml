import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell._Window
import "../theme" as Theme

// WorkspaceHoverPreview — live ScreencopyView preview shown while hovering a
// workspace pill. The capture only runs while the popup is visible; the
// window list comes from the Hyprland snapshot so each workspace's title is
// meaningful even when the preview shows the current screen.
PopupWindow {
    id: root

    property Item target: null
    property var screen: null
    property string workspaceName: ""
    property var windows: []
    property bool active: false

    readonly property point targetPos: {
        if (!root.target || typeof root.target.mapToItem !== "function") return Qt.point(0, 0);
        try { return root.target.mapToItem(null, 0, 0); } catch (error) { return Qt.point(0, 0); }
    }
    readonly property real windowWidth: root.target && root.target.window ? root.target.window.width : 0
    readonly property int edge: Theme.Tokens.scaled(8)
    readonly property int gap: Theme.Tokens.scaled(6)
    implicitWidth: Theme.Tokens.scaled(300)
    implicitHeight: Theme.Tokens.scaled(206)
    readonly property real desiredX: targetPos.x + (root.target ? root.target.width : 0) / 2 - implicitWidth / 2
    readonly property real clampedX: windowWidth > 0
        ? Math.max(edge, Math.min(desiredX, Math.max(edge, windowWidth - implicitWidth - edge)))
        : desiredX

    visible: root.active && root.target !== null
    color: "transparent"
    anchor.window: root.target && root.target.window ? root.target.window : null
    anchor.item: root.target
    anchor.rect.x: root.target ? clampedX - targetPos.x : 0
    anchor.rect.y: root.target ? root.target.height + gap : 0

    Rectangle {
        anchors.fill: parent
        radius: Theme.Tokens.radiusMd
        color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.96)
        border.color: Theme.Tokens.outlineStrong
        border.width: 1
        clip: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.Tokens.scaled(6)
            spacing: Theme.Tokens.scaled(4)

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.Tokens.scaled(150)
                radius: Theme.Tokens.radiusSm
                color: Theme.Tokens.surfaceSurfaceBase
                clip: true

                ScreencopyView {
                    anchors.fill: parent
                    captureSource: root.visible ? root.screen : null
                    live: root.visible
                    paintCursor: false
                    visible: root.visible && root.screen !== null
                }
                Text {
                    anchors.centerIn: parent
                    visible: !root.screen || !root.visible
                    text: "Preview unavailable"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.margins: Theme.Tokens.scaled(6)
                    implicitWidth: wsLabel.implicitWidth + Theme.Tokens.scaled(12)
                    implicitHeight: Theme.Tokens.scaled(20)
                    radius: Theme.Tokens.radiusPill
                    color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHighest, 0.86)
                    Text {
                        id: wsLabel
                        anchors.centerIn: parent
                        text: "Workspace " + root.workspaceName
                        color: Theme.Tokens.textPrimary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        font.bold: true
                    }
                }
            }

            Repeater {
                model: root.windows.slice(0, 2)
                delegate: Text {
                    required property var modelData
                    Layout.fillWidth: true
                    text: "\uF2D0  " + (modelData.title || modelData.class || "Window")
                    color: Theme.Tokens.textSecondary
                    font.family: Theme.Tokens.iconFont
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
            }
            Text {
                visible: root.windows.length === 0
                Layout.fillWidth: true
                text: "Empty workspace"
                color: Theme.Tokens.textMuted
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyLabelSmall
            }
        }
    }
}
