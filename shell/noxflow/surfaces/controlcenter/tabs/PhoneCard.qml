import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../../theme" as Theme
import "../../../components" as Components

// PhoneCard — hypr-phone widget bound to Hyprland's special:phone workspace.
Rectangle {
    id: root
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: phoneActive ? Theme.Tokens.tonalPrimary : Theme.Tokens.outlineSubtle
    border.width: 1

    property var hyprland: null

    readonly property bool phoneActive: {
        var ws = root.hyprland ? root.hyprland.workspaces : [];
        for (var i = 0; i < ws.length; i++) {
            var name = ws[i] && ws[i].name !== undefined && ws[i].name !== null
                ? String(ws[i].name) : String(ws[i] ? ws[i].id || "" : "");
            if (name === "special:phone") return Number(ws[i].windows || 0) > 0;
        }
        return false;
    }

    function togglePhone() {
        Quickshell.execDetached(["hyprctl", "eval",
            'hl.dispatch(hl.dsp.workspace.toggle_special("phone"))']);
    }
    function mirrorPhone() {
        Quickshell.execDetached(["sh", "-c",
            "b=\"$HOME/.local/bin/hypr-phone\"; [ -x \"$b\" ] && exec \"$b\" mirror --profile default"]);
    }

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.Tokens.spacingMd
        spacing: Theme.Tokens.spacingSm

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingSm
            Text {
                text: "\uF095"
                color: root.phoneActive ? Theme.Tokens.tonalPrimary : Theme.Tokens.textSecondary
                font.family: Theme.Tokens.iconFont
                font.pixelSize: Theme.Tokens.iconSm
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: "hypr-phone"
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                }
                Text {
                    text: root.phoneActive ? "special:phone active" : "special:phone hidden"
                    color: root.phoneActive ? Theme.Tokens.stateSuccess : Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
            Components.TextButton {
                text: root.phoneActive ? "Hide" : "Show"
                onClicked: root.togglePhone()
            }
            Components.TextButton {
                text: "Mirror"
                onClicked: root.mirrorPhone()
            }
        }
    }
}
