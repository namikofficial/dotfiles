import QtQuick
import QtQuick.Layouts
import "../theme" as Theme
FocusScope {
    id: root
    required property var audio
    required property var battery
    property bool railMode: false
    property bool ho: false
    property bool hovered: ho
    signal toggleMute()
    signal adjustVolume(int delta)
    signal openPower()
    property alias audioActionItem: audioAction
    property alias powerActionItem: powerAction
    readonly property bool batteryReady: !!battery && battery.present
        && battery.percentage !== null && battery.percentage !== undefined
        && Number.isFinite(Number(battery.percentage))
    readonly property int batteryPercent: batteryReady ? Math.round(Number(battery.percentage)) : 0
    readonly property bool charging: batteryReady && battery.chargingState === "charging"
    readonly property string batteryGlyph: batteryPercent >= 85 ? "\uF240"
        : batteryPercent >= 60 ? "\uF241"
        : batteryPercent >= 35 ? "\uF242"
        : batteryPercent >= 15 ? "\uF243" : "\uF244"
    readonly property string audioLabel: !root.audio ? "Audio unavailable"
        : root.audio.outputMuted ? "Volume muted"
        : "Volume " + root.audio.outputVolumePercent + " percent"
    readonly property string audioTooltip: {
        var parts = [root.audioLabel];
        if (root.audio && root.audio.outputName) parts.push(String(root.audio.outputName));
        parts.push("click to mute, scroll to adjust");
        return parts.join(" · ");
    }
    readonly property string batteryLabel: root.batteryReady
        ? "Battery " + root.batteryPercent + " percent"
            + (root.charging ? ", charging"
                : root.battery.chargingState === "fully_charged"
                    || root.battery.chargingState === "fully-charged"
                    || root.battery.chargingState === "full"
                    ? ", fully charged" : "")
            + (root.battery && root.battery.critical ? ", critical" : "")
        : "Battery unavailable"
    readonly property string batteryTooltip: root.batteryLabel + " · click for power settings"
    implicitWidth: Math.max(Theme.Tokens.scaled(Theme.Tokens.heightChip), values.implicitWidth + Theme.Tokens.scaled(24))
    implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
    Rectangle {
        anchors.fill: parent
        radius: Theme.Tokens.radiusPill
        color: root.railMode ? "transparent"
            : root.hovered ? Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceHighest, 0.78)
            : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.62)
    }
    RowLayout {
        id: values; anchors.centerIn: parent; spacing: Theme.Tokens.scaled(6)
        FocusScope {
            id: audioAction
            activeFocusOnTab: true
            readonly property bool hovered: audioHover.hovered
            implicitWidth: audioValues.implicitWidth + Theme.Tokens.scaled(8)
            implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
            Accessible.role: Accessible.Button
            Accessible.name: root.audioLabel
            Rectangle {
                anchors.fill: parent
                radius: Theme.Tokens.radiusSm
                color: audioAction.activeFocus ? Theme.Tokens.glass(Theme.Tokens.outlineFocus, 0.20)
                    : audioTap.pressed ? Theme.Tokens.surfaceSurfaceHighest
                    : audioHover.hovered ? Theme.Tokens.surfaceSurface2 : "transparent"
                border.color: audioAction.activeFocus ? Theme.Tokens.outlineFocus : "transparent"
                border.width: audioAction.activeFocus ? 2 : 0
            }
            RowLayout {
                id: audioValues
                anchors.centerIn: parent
                spacing: Theme.Tokens.scaled(6)
                Text { text: root.audio.outputMuted ? "\uF026" : "\uF028"; color: root.audio.outputMuted ? Theme.Tokens.stateWarning : Theme.Tokens.textSecondary; font.family: Theme.Tokens.iconFont; font.pixelSize: Theme.Tokens.iconXs }
                Text { visible: !root.audio.outputMuted; text: String(root.audio.outputVolumePercent); color: Theme.Tokens.textSecondary; font.family: Theme.Tokens.typographyFontFamily; font.pixelSize: Theme.Tokens.typographyLabelMedium }
            }
            HoverHandler { id: audioHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: audioTap; onTapped: root.toggleMute() }
            WheelHandler { onWheel: function(event) { root.adjustVolume(event.angleDelta.y > 0 ? 5 : -5); event.accepted = true; } }
            Keys.onReturnPressed: root.toggleMute()
            Keys.onSpacePressed: root.toggleMute()
            Tooltip { target: audioAction; text: root.audioTooltip }
        }
        Rectangle { visible: root.batteryReady; width: 1; height: Theme.Tokens.scaled(14); color: Theme.Tokens.outlineSubtle }
        FocusScope {
            id: powerAction
            visible: root.batteryReady
            activeFocusOnTab: visible
            readonly property bool hovered: powerHover.hovered
            implicitWidth: powerValues.implicitWidth + Theme.Tokens.scaled(8)
            implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
            Accessible.role: Accessible.Button
            Accessible.name: root.batteryLabel + ". Open power settings"
            Rectangle {
                anchors.fill: parent
                radius: Theme.Tokens.radiusSm
                color: powerAction.activeFocus ? Theme.Tokens.glass(Theme.Tokens.outlineFocus, 0.20)
                    : powerTap.pressed ? Theme.Tokens.surfaceSurfaceHighest
                    : powerHover.hovered ? Theme.Tokens.surfaceSurface2 : "transparent"
                border.color: powerAction.activeFocus ? Theme.Tokens.outlineFocus : "transparent"
                border.width: powerAction.activeFocus ? 2 : 0
            }
            RowLayout {
                id: powerValues
                anchors.centerIn: parent
                spacing: Theme.Tokens.scaled(6)
                Text { text: root.batteryGlyph; color: root.charging ? Theme.Tokens.stateSuccess : root.battery && root.battery.critical ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary; font.family: Theme.Tokens.iconFont; font.pixelSize: Theme.Tokens.iconXs }
                Text { visible: root.charging; text: "\uF0E7"; color: Theme.Tokens.stateSuccess; font.family: Theme.Tokens.iconFont; font.pixelSize: Theme.Tokens.typographyLabelSmall }
                Text { text: root.batteryPercent + "%"; color: root.charging ? Theme.Tokens.stateSuccess : root.battery && root.battery.critical ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary; font.family: Theme.Tokens.typographyFontFamily; font.pixelSize: Theme.Tokens.typographyLabelMedium }
            }
            HoverHandler { id: powerHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: powerTap; onTapped: root.openPower() }
            Keys.onReturnPressed: root.openPower()
            Keys.onSpacePressed: root.openPower()
            Tooltip { target: powerAction; text: root.batteryTooltip }
        }
    }
    HoverHandler { onHoveredChanged: root.ho = hovered }
}
