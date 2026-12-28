import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components
import "../../../bar/state" as State

// ShaderCard — one-click GLSL screen-shader toggles. Hyprland applies one
// decoration:screen_shader at a time; clicking the active shader turns it off
// and restores the previous shader.
Rectangle {
    id: root
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: Theme.Tokens.outlineSubtle
    border.width: 1

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.Tokens.spacingMd
        spacing: Theme.Tokens.spacingSm

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "GLSL shaders"
                color: Theme.Tokens.textPrimary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyBodyMedium
                Layout.fillWidth: true
            }
            Text {
                text: State.ShellMode.activeShader === "" ? "None"
                    : State.ShellMode.activeShader
                color: State.ShellMode.activeShader === ""
                    ? Theme.Tokens.textMuted : Theme.Tokens.tonalPrimary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyLabelSmall
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingXs
            Repeater {
                model: [
                    { id: "anti-flashbang", label: "Anti-Flashbang", icon: "\uF06E" },
                    { id: "grayscale-focus", label: "Grayscale Focus", icon: "\uF042" },
                    { id: "warm-reading", label: "Warm Reading", icon: "\uF02D" }
                ]
                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    readonly property bool active: State.ShellMode.activeShader === modelData.id
                    property bool hovered: false
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.Tokens.scaled(40)
                    radius: Theme.Tokens.radiusMd
                    color: active ? Theme.Tokens.tonalPrimaryContainer
                        : hovered ? Theme.Tokens.surfaceSurfaceContainerHigh
                        : Theme.Tokens.surfaceSurfaceBase
                    border.color: active ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
                    border.width: 1
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 1
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: chip.modelData.icon
                            color: chip.active ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.typographyBodyMedium
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: chip.modelData.label
                            color: chip.active ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                            font.family: Theme.Tokens.typographyFontFamily
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                            font.bold: chip.active
                        }
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: chip.hovered = hovered
                    }
                    TapHandler {
                        onTapped: State.ShellMode.setShader(chip.modelData.id)
                    }
                }
            }
        }
    }
}
