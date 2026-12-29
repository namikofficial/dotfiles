import QtQuick
import QtQuick.Layouts
import "../theme" as Theme
import "../components" as Components

// ContextPill — calm exception-only battery / thermal / dGPU-awake pill.
//
// Normal battery percentage already lives in AudioPowerCapsule right next to
// this pill, so it stays hidden unless something needs attention:
//   • low battery (< 25%)
//   • a meaningful CPU thermal warning (>= 75 °C)
//   • the NVIDIA compute GPU reporting activity (awake)
// Values are left out rather than invented when telemetry is unavailable.
FocusScope {
    id: root

    property var battery: null
    property var systemModel: null
    property bool hovered: false
    property bool suppressed: false
    property bool railMode: false
    signal openBattery()

    readonly property bool batteryReady: !!battery && battery.present
        && battery.percentage !== null && battery.percentage !== undefined
        && Number.isFinite(Number(battery.percentage))
    readonly property int batteryPercent: batteryReady ? Math.round(Number(battery.percentage)) : 0
    readonly property bool charging: batteryReady && battery.chargingState === "charging"
    readonly property string batteryGlyph: batteryPercent >= 85 ? "\uF240"
        : batteryPercent >= 60 ? "\uF241"
        : batteryPercent >= 35 ? "\uF242"
        : batteryPercent >= 15 ? "\uF243" : "\uF244"
    readonly property bool telemetryReady: !!systemModel
        && (systemModel.status === "live" || systemModel.status === "stale")
    readonly property real cpuTemp: telemetryReady && systemModel.cpuTempAvailable
        && systemModel.cpuTemp > 0 ? Number(systemModel.cpuTemp) : 0
    readonly property bool telemetryStale: telemetryReady && systemModel.status === "stale"
    readonly property bool gpuKnown: telemetryReady && !!systemModel.gpuAvailable
    readonly property bool dgpuAwake: gpuKnown
        && systemModel.gpuSource === "nvidia"
        && ((Number(systemModel.gpuPower) || 0) > 0 || (Number(systemModel.gpuUsage) || 0) > 0)
    readonly property color tempColor: cpuTemp >= 85 ? Theme.Tokens.stateDanger
        : cpuTemp >= 75 ? Theme.Tokens.stateWarning
        : Theme.Tokens.textSecondary
    readonly property bool lowBattery: batteryReady
        && Number(battery.percentage) < 25
    readonly property bool thermalWarning: cpuTemp >= 75
    readonly property string tempLabel: cpuTemp > 0 ? Math.round(cpuTemp) + "°C" : ""
    readonly property string thermalState: cpuTemp >= 85 ? "critical"
        : cpuTemp >= 75 ? "warning" : ""
    readonly property string statusText: {
        var parts = [];
        if (batteryReady) parts.push("Battery " + batteryPercent + "%"
            + (charging ? " (charging)" : ""));
        if (cpuTemp > 0) {
            parts.push("CPU package temperature " + Math.round(cpuTemp) + "°C"
                + (thermalState !== "" ? ", " + thermalState + " temperature" : "")
                + (telemetryStale ? " (stale)" : ""));
        } else if (telemetryReady) {
            parts.push("CPU temperature unavailable");
        }
        if (gpuKnown) parts.push(dgpuAwake ? "dGPU awake" : "dGPU asleep");
        return parts.length > 0 ? parts.join(" · ") : "Power and thermals unavailable";
    }
    readonly property string tooltipText: statusText + " · click for power"
    readonly property bool showBattery: lowBattery
    readonly property bool showThermal: thermalWarning
    readonly property bool showDgpu: dgpuAwake
    visible: !root.suppressed && (showBattery || showThermal || showDgpu)

    implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
    implicitWidth: Math.max(Theme.Tokens.scaled(Theme.Tokens.heightChip),
                            row.implicitWidth + Theme.Tokens.scaled(20))
    Layout.alignment: Qt.AlignVCenter
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: statusText + ". Open power settings"

    Rectangle {
        anchors.fill: parent
        radius: root.railMode ? Theme.Tokens.radiusSm : Theme.Tokens.radiusPill
        color: root.railMode
            ? (root.hovered ? Theme.Tokens.surfaceSurface2 : "transparent")
            : root.hovered ? Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceHighest, 0.78)
            : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.62)
        border.color: root.activeFocus ? Theme.Tokens.outlineFocus : "transparent"
        border.width: root.activeFocus ? 2 : 0
        Behavior on color { ColorAnimation { duration: Theme.Tokens.durationShort } }
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: Theme.Tokens.scaled(5)

        Text {
            visible: root.showBattery
            text: root.batteryGlyph
            color: root.charging ? Theme.Tokens.stateSuccess
                : root.battery && root.battery.critical
                ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary
            font.family: Theme.Tokens.iconFont
            font.pixelSize: Theme.Tokens.iconXs
        }
        Text {
            visible: root.showBattery && root.charging
            text: "\uF0E7"
            color: Theme.Tokens.stateSuccess
            font.family: Theme.Tokens.iconFont
            font.pixelSize: Theme.Tokens.typographyLabelSmall
        }
        Text {
            visible: root.showBattery
            text: root.showBattery ? root.batteryPercent + "%" : ""
            color: root.charging ? Theme.Tokens.stateSuccess
                : root.battery && root.battery.critical
                ? Theme.Tokens.stateDanger : Theme.Tokens.textSecondary
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelMedium
        }
        Text {
            visible: root.showThermal
            text: "\uF2DC"
            color: root.tempColor
            font.family: Theme.Tokens.iconFont
            font.pixelSize: Theme.Tokens.iconXs
        }
        Text {
            visible: root.showThermal
            text: root.showThermal ? root.tempLabel : ""
            color: root.tempColor
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelSmall
        }
        Rectangle {
            visible: root.showDgpu
            width: Theme.Tokens.scaled(6)
            height: Theme.Tokens.scaled(6)
            radius: 3
            color: Theme.Tokens.tonalSecondary
            opacity: 0.9
        }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: root.hovered = hovered
    }
    TapHandler { onTapped: root.openBattery() }
    Keys.onReturnPressed: root.openBattery()
    Keys.onSpacePressed: root.openBattery()

    Components.Tooltip {
        target: root
        text: root.tooltipText
    }
}
