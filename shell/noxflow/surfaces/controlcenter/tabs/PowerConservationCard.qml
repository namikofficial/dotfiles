import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components
import "../../../bar/state" as State

// PowerConservationCard — 80% battery charge-conservation toggle.
// Finds the real sysfs charge threshold path at runtime; read-only files are
// reported honestly instead of pretending the cap was applied.
Rectangle {
    id: root
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: Theme.Tokens.outlineSubtle
    border.width: 1

    property string thresholdPath: ""
    property int currentThreshold: -1
    property bool writable: false
    property string status: ""

    function probe() {
        if (probeCmd.busy) return;
        probeCmd.runShell(
            "for f in /sys/class/power_supply/BAT*/charge_control_end_threshold; do "
            + "[ -e \"$f\" ] || continue; "
            + "printf '%s|%s|%s' \"$f\" \"$(cat \"$f\" 2>/dev/null)\" "
            + "\"$([ -w \"$f\" ] && echo 1 || echo 0)\"; break; done");
    }
    function applyConservation(enabled) {
        State.ShellMode.setBatteryConservation(enabled);
        root.status = enabled ? "Applying 80% cap…" : "Restoring full charge…";
        recheckTimer.restart();
    }

    Components.Command {
        id: probeCmd
        label: "Battery threshold probe"
        onExited: function(code) {
            var text = String(probeCmd.output || "").trim();
            if (code === 0 && text !== "") {
                var parts = text.split("|");
                root.thresholdPath = parts[0] || "";
                root.currentThreshold = parseInt(parts[1] || "-1", 10);
                root.writable = String(parts[2] || "0") === "1";
                root.status = !root.writable ? "Threshold file is read-only (needs privilege)"
                    : "Charge limit: " + root.currentThreshold + "%";
            } else {
                root.thresholdPath = "";
                root.status = "Charge threshold not supported on this device";
            }
        }
    }
    Timer {
        id: recheckTimer
        interval: 450
        repeat: false
        onTriggered: root.probe()
    }
    Component.onCompleted: Qt.callLater(root.probe)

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
                text: "\uF240"
                color: State.ShellMode.batteryConservation
                    ? Theme.Tokens.stateSuccess : Theme.Tokens.textSecondary
                font.family: Theme.Tokens.iconFont
                font.pixelSize: Theme.Tokens.iconSm
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: "Battery conservation (80%)"
                    color: Theme.Tokens.textPrimary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyBodyMedium
                }
                Text {
                    Layout.fillWidth: true
                    text: root.status
                    color: Theme.Tokens.textMuted
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    elide: Text.ElideRight
                }
            }
            Components.Toggle {
                accessibleName: "Battery conservation 80 percent"
                enabled: root.thresholdPath !== "" && root.writable
                checked: State.ShellMode.batteryConservation
                onToggled: function(value) { root.applyConservation(value); }
            }
        }
    }
}
