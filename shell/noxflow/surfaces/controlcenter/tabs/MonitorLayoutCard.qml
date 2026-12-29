import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../../theme" as Theme
import "../../../components" as Components

// MonitorLayoutCard — live monitor layout switcher.
//
// Discovers all outputs via `hyprctl -j monitors all` and applies layouts
// through monitor-control.sh without hardcoding DRM card numbers.
Rectangle {
    id: root
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Theme.Tokens.spacingMd * 2
    radius: Theme.Tokens.radiusMd
    color: Theme.Tokens.surfaceSurfaceContainer
    border.color: Theme.Tokens.outlineSubtle
    border.width: 1

    property var monitors: []
    property string status: ""
    property string error: ""
    property string pending: ""

    readonly property string controlScript: (Quickshell.env("XDG_CONFIG_HOME")
        || (Quickshell.env("HOME") + "/.config")) + "/hypr/scripts/monitor-control.sh"

    readonly property var internalName: {
        for (var i = 0; i < root.monitors.length; i++) {
            var n = String(root.monitors[i].name || "");
            if (/^(eDP|LVDS|DSI)/i.test(n)) return n;
        }
        return "";
    }
    readonly property var externalNames: {
        var out = [];
        for (var i = 0; i < root.monitors.length; i++) {
            var n = String(root.monitors[i].name || "");
            if (n !== "" && n !== root.internalName) out.push(n);
        }
        return out;
    }

    function refresh() {
        if (probe.busy) return;
        probe.run(["hyprctl", "-j", "monitors", "all"]);
    }
    function applyLayout(mode) {
        if (applyCmd.busy || root.monitors.length === 0) return;
        if (root.internalName === "" || (mode === "mirror" && root.externalNames.length === 0)) return;
        root.pending = mode;
        root.error = "";
        root.status = "Applying " + mode + "…";
        if (!applyCmd.run([root.controlScript, mode])) {
            root.pending = "";
            root.status = "";
            root.error = "Another monitor layout change is still running";
        }
    }

    Components.Command {
        id: probe
        label: "Monitor layout probe"
        onExited: function(code) {
            if (code === 0) {
                try {
                    var parsed = JSON.parse(probe.output);
                    root.monitors = Array.isArray(parsed) ? parsed : [];
                    root.status = root.monitors.length + " monitor"
                        + (root.monitors.length === 1 ? "" : "s") + " · "
                        + root.monitors.map(function(m) { return (m.name || "?") + (m.disabled ? " (disabled)" : ""); }).join(", ");
                } catch (error) {
                    root.status = "Monitor probe parse failed";
                }
            } else {
                root.status = "Hyprland monitor query unavailable";
            }
        }
    }
    Components.Command {
        id: applyCmd
        label: "Monitor layout apply"
        onExited: function(code) {
            if (code === 0) {
                root.error = "";
                root.status = "Layout applied: " + root.pending;
            } else {
                root.status = "Layout change failed";
                root.error = applyCmd.failureText();
            }
            root.pending = "";
            root.refresh();
        }
    }
    Component.onCompleted: Qt.callLater(root.refresh)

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
                text: "Monitor layout"
                color: Theme.Tokens.textPrimary
                font.family: Theme.Tokens.typographyFontFamily
                font.pixelSize: Theme.Tokens.typographyBodyMedium
                Layout.fillWidth: true
            }
            Components.IconButton {
                iconText: "\uF021"
                accessibleName: "Refresh monitors"
                onClicked: root.refresh()
            }
        }
        Text {
            Layout.fillWidth: true
            text: root.status !== "" ? root.status : "Querying monitors…"
            color: Theme.Tokens.textMuted
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelSmall
            elide: Text.ElideRight
        }
        Text {
            Layout.fillWidth: true
            visible: root.error !== ""
            text: root.error
            color: Theme.Tokens.stateDanger
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelSmall
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            visible: root.monitors.length > 0 && (root.internalName === "" || root.externalNames.length === 0)
            text: root.internalName === "" ? "Laptop display unavailable" : "Connect an external display to mirror."
            color: Theme.Tokens.textMuted
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelSmall
            wrapMode: Text.Wrap
        }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingXs
            Repeater {
                model: [
                    { id: "extend", label: "Extend", icon: "\uF108" },
                    { id: "laptop-only", label: "Laptop only", icon: "\uF2CC" },
                    { id: "mirror", label: "Mirror", icon: "\uF24D" }
                ]
                delegate: Components.TextButton {
                    required property var modelData
                    text: modelData.label
                    enabled: !applyCmd.busy && root.internalName !== ""
                        && (modelData.id !== "mirror" || root.externalNames.length > 0)
                    onClicked: root.applyLayout(modelData.id)
                }
            }
        }
    }
}
