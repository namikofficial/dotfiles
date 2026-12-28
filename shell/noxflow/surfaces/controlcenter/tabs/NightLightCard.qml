import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components
import "../../../bar/state" as State

// NightLightCard — hyprsunset temperature, toggle and automatic schedule.
Rectangle {
    id: root
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: Theme.Tokens.outlineSubtle
    border.width: 1

    property real pendingTemp: State.ShellMode.nightLightTemperature
    onPendingTempChanged: tempTimer.restart()
    property Timer tempTimer: Timer {
        id: tempTimer
        interval: 150
        repeat: false
        onTriggered: State.ShellMode.setNightLightTemperature(Math.round(root.pendingTemp))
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
                text: "\uF186"
                color: Theme.Tokens.stateInfo
                font.family: Theme.Tokens.iconFont
                font.pixelSize: Theme.Tokens.iconSm
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: "Night light"
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                }
                Text {
                    text: State.ShellMode.nightLightEnabled
                        ? "hyprsunset · " + State.ShellMode.nightLightTemperature + "K"
                        : "Off"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
            Components.Toggle {
                accessibleName: "Night light"
                checked: State.ShellMode.nightLightEnabled
                onToggled: function(value) { State.ShellMode.setNightLight(value); }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingSm
            Text {
                text: "Warmth"
                color: Theme.Tokens.textSecondary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyLabelSmall
            }
            Components.Slider {
                Layout.fillWidth: true
                accessibleName: "Night light temperature"
                from: 2500
                to: 6500
                value: root.pendingTemp
                onMoved: function(value) { root.pendingTemp = Math.round(value); }
            }
            Text {
                text: Math.round(root.pendingTemp) + "K"
                color: Theme.Tokens.textSecondary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyLabelSmall
                Layout.preferredWidth: Theme.Tokens.scaled(40)
                horizontalAlignment: Text.AlignRight
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingSm
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: "Auto schedule"
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodySmall
                }
                Text {
                    text: String(State.ShellMode.nightLightStartHour).padStart(2, "0") + ":00 → "
                        + String(State.ShellMode.nightLightEndHour).padStart(2, "0") + ":00"
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                }
            }
            Components.Toggle {
                accessibleName: "Night light schedule"
                checked: State.ShellMode.nightLightSchedule
                onToggled: function(value) { State.ShellMode.setNightLightSchedule(value); }
            }
        }
    }
}
