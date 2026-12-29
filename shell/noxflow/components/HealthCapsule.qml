import QtQuick
import QtQuick.Layouts
import "../theme" as Theme
FocusScope {
    id: root
    required property var systemModel

    // Maps the SystemModel's freshness status to a short, accessible phrase.
    // The capsule stays visually compact but the accessible name always
    // discloses whether the numbers below are live, stale, or unavailable —
    // it must never present stale telemetry as a fresh reading.
    readonly property string freshness: !systemModel ? "pending"
        : systemModel.status === "stale" ? "stale"
        : systemModel.status === "unavailable" ? "unavailable"
        : systemModel.status === "pending" ? "pending"
        : "live"
    readonly property bool ready: freshness === "live" || freshness === "stale"
    readonly property int ageSeconds: systemModel && systemModel.ageMs > 0
        ? Math.round(systemModel.ageMs / 1000) : -1
    readonly property string freshnessLabel: freshness === "pending" ? "waiting"
        : freshness === "live" ? "live"
        : freshness === "stale" ? ("stale " + ageSeconds + "s")
        : "unavailable"

    property bool ho: false
    property bool hovered: ho
    signal openSystem()

    // CPU temperature only renders when the parser flagged it as available
    // and as positive. SystemModel reads it from the CPU package sensor
    // (coretemp/k10temp, or the x86_pkg_temp fallback). When unavailable, the
    // em dash (—) is honest.
    readonly property real temperature: (ready && systemModel.cpuTempAvailable && systemModel.cpuTemp > 0)
        ? Number(systemModel.cpuTemp) : 0
    readonly property color temperatureColor: !ready || temperature <= 0 ? Theme.Tokens.textSecondary
        : temperature >= 85 ? Theme.Tokens.stateDanger
        : temperature >= 75 ? Theme.Tokens.stateWarning
        : Theme.Tokens.textSecondary
    readonly property string thermalState: temperature <= 0 ? ""
        : temperature >= 85 ? "critical"
        : temperature >= 75 ? "warning" : ""
    readonly property string memoryLabel: ready ? (Number(systemModel.memUsed || 0) / 1048576).toFixed(1) + "G" : "—"
    readonly property string cpuLabel: ready ? Math.round(systemModel.cpuUsage) + "%" : "—"
    readonly property string temperatureLabel: temperature > 0 ? Math.round(temperature) + "°C" : "—"
    readonly property string sourceLabel: {
        var src = systemModel && systemModel.dataSource ? String(systemModel.dataSource) : "proc";
        return src === "proc" ? "/proc and /sys"
            : src === "proc+nvidia" ? "/proc and NVIDIA"
            : src === "proc+integrated" ? "/proc and integrated GPU"
            : "system telemetry";
    }
    readonly property string tooltipText: {
        if (!systemModel) return "System health unavailable";
        if (freshness === "pending") return "System health waiting for telemetry · click for details";
        if (freshness === "unavailable")
            return "System health unavailable" + (systemModel.lastError ? ": " + systemModel.lastError : "");
        var parts = ["System health " + freshnessLabel,
            "CPU " + cpuLabel,
            "memory " + memoryLabel];
        if (temperature > 0) {
            parts.push("CPU package sensor " + Math.round(temperature) + "°C"
                + (thermalState !== "" ? " (" + thermalState + " temperature)" : ""));
        } else {
            parts.push("CPU temperature unavailable");
        }
        parts.push(sourceLabel);
        if (freshness === "stale") parts.push("data " + ageSeconds + "s old");
        return parts.join(" · ") + " · click for details";
    }

    implicitWidth: Theme.Tokens.scaled(Theme.Tokens.heightChip)
    implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: {
        if (!systemModel) return "System health unavailable";
        if (freshness === "pending") return "System health not yet ready";
        if (freshness === "unavailable") return "System health unavailable: " + (systemModel.lastError || "no data");
        var cpu = "CPU " + Math.round(systemModel.cpuUsage) + " percent";
        var mem = "memory " + memoryLabel;
        var therm = temperature > 0
            ? ", CPU package sensor " + Math.round(temperature) + " degrees Celsius"
                + (thermalState !== "" ? ", " + thermalState + " temperature" : "")
            : ", CPU temperature unavailable";
        var stale = freshness === "stale" ? ", data is " + ageSeconds + " seconds old" : "";
        return "System health " + freshnessLabel + ": " + cpu + ", " + mem + therm
            + ", from " + sourceLabel + stale;
    }

    Rectangle { anchors.fill: parent; radius: Theme.Tokens.radiusMd; color: root.hovered ? Theme.Tokens.surfaceSurfaceHighest : "transparent"; border.color: root.activeFocus ? Theme.Tokens.outlineFocus : "transparent"; border.width: root.activeFocus ? 2 : 0 }
    RowLayout {
        id: values; anchors.centerIn: parent; spacing: Theme.Tokens.scaled(6)
        Text { text: "\uF2DB"; color: root.temperatureColor; font.family: Theme.Tokens.iconFont; font.pixelSize: Theme.Tokens.iconXs }
    }
    HoverHandler { onHoveredChanged: root.ho = hovered }
    TapHandler { onTapped: root.openSystem() }
    Keys.onReturnPressed: root.openSystem()
    Keys.onSpacePressed: root.openSystem()

    Tooltip {
        target: root
        text: root.tooltipText
    }
}
