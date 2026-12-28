// PinnedImage — standalone pinned screenshot overlay launched by Capture 2.0.
//
// Capture spawns `quickshell -p PinnedImage.qml` with NOX_PIN_IMAGE pointing at
// the captured file. The layer-shell panel floats above windows in the
// bottom-right corner until its close button (or Escape) dismisses it.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../theme" as Theme

ShellRoot {
    id: root

    readonly property string imagePath: Quickshell.env("NOX_PIN_IMAGE") || ""
    readonly property bool hasImage: imagePath !== "" && !root.closing
    property bool closing: false

    PanelWindow {
        id: win
        anchors.bottom: true
        anchors.right: true
        margins.bottom: Theme.Tokens.scaled(Theme.Tokens.spacingXl)
        margins.right: Theme.Tokens.scaled(Theme.Tokens.spacingXl)
        implicitWidth: Theme.Tokens.scaled(380)
        implicitHeight: Theme.Tokens.scaled(260)
        exclusiveZone: 0
        aboveWindows: true
        color: "transparent"
        visible: root.hasImage
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "noxflow-pinned"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.Tokens.radiusLg
            color: Theme.Tokens.glass(Theme.Tokens.surfaceCard, 0.94)
            border.color: Theme.Tokens.tonalPrimary
            border.width: 1
            clip: true

            Image {
                anchors.fill: parent
                anchors.bottomMargin: header.height
                source: root.hasImage ? "file://" + root.imagePath : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                smooth: true
            }

            Rectangle {
                id: header
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.Tokens.scaled(34)
                color: Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.9)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.Tokens.spacingSm
                    anchors.rightMargin: Theme.Tokens.spacingSm
                    spacing: Theme.Tokens.spacingXs

                    Text {
                        text: "\uF08D"
                        color: Theme.Tokens.tonalPrimary
                        font.family: Theme.Tokens.iconFont
                        font.pixelSize: Theme.Tokens.typographyBodySmall
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "Pinned screenshot"
                        color: Theme.Tokens.textSecondary
                        font.family: Theme.Tokens.typographyFontFamily
                        font.pixelSize: Theme.Tokens.typographyLabelSmall
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        width: Theme.Tokens.scaled(26)
                        height: width
                        radius: width / 2
                        color: closeMa.containsMouse ? Theme.Tokens.stateDangerContainer : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "\uF00D"
                            color: Theme.Tokens.textPrimary
                            font.family: Theme.Tokens.iconFont
                            font.pixelSize: Theme.Tokens.typographyLabelSmall
                        }
                        MouseArea {
                            id: closeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.quit()
                        }
                    }
                }
            }
        }

        FocusScope {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: Quickshell.quit()
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onDoubleClicked: Quickshell.quit()
            }
        }
    }
}
