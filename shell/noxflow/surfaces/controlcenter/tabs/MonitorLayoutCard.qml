import QtQuick
import QtQuick.Layouts
import "../../../theme" as Theme
import "../../../components" as Components

// MonitorLayoutCard — live monitor layout switcher.
//
// Discovers connected outputs at runtime via `hyprctl monitors -j` (never
// hardcoding DRM card numbers) and applies the chosen layout through hyprctl.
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

    readonly property var internalName: {
        for (var i = 0; i < root.monitors.length; i++) {
            var n = String(root.monitors[i].name || "");
            if (/^(eDP|LVDS|DSI)/i.test(n)) return n;
        }
        return root.monitors.length > 0 ? String(root.monitors[0].name || "") : "";
    }
    readonly property var externalNames: {
        var out = [];
        for (var i = 0; i < root.monitors.length; i++) {
            var n = String(root.monitors[i].name || "");
            if (n !== "" && n !== root.internalName) out.push(n);
        }
        return out;
    }

    function safeName(name) {
        return /^[A-Za-z0-9._-]+$/.test(String(name || ""));
    }
    function refresh() {
        if (probe.busy) return;
        probe.run(["hyprctl", "monitors", "-j"]);
    }
    function applyLayout(mode) {
        if (applyCmd.busy || root.monitors.length === 0) return;
        if (!root.safeName(root.internalName)) return;
        var lines = [];
        if (mode === "laptop") {
            for (var i = 0; i < root.externalNames.length; i++) {
                if (root.safeName(root.externalNames[i]))
                    lines.push("hyprctl keyword monitor " + root.externalNames[i] + ",disable");
            }
            lines.push("hyprctl keyword monitor " + root.internalName + ",preferred,auto,1");
        } else if (mode === "mirror") {
            for (var j = 0; j < root.externalNames.length; j++) {
                if (root.safeName(root.externalNames[j]))
                    lines.push("hyprctl keyword monitor " + root.externalNames[j]
                        + ",preferred,auto,1,mirror," + root.internalName);
            }
        } else {
            // extend / auto: enable every output at preferred resolution.
            var all = root.monitors;
            for (var k = 0; k < all.length; k++) {
                var name = String(all[k].name || "");
                if (root.safeName(name))
                    lines.push("hyprctl keyword monitor " + name + ",preferred,auto,1");
            }
        }
        if (lines.length === 0) return;
        root.pending = mode;
        root.error = "";
        root.status = "Applying " + mode + "…";
        // `set -e` stops at the first rejected keyword; stderr is captured by
        // Command so the UI reports exactly which monitor command failed.
        if (!applyCmd.run(["sh", "-ec", lines.join("\n")])) {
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
                        + root.monitors.map(function(m) { return m.name || "?"; }).join(", ");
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
        Flow {
            Layout.fillWidth: true
            spacing: Theme.Tokens.spacingXs
            Repeater {
                model: [
                    { id: "extend", label: "Extend", icon: "\uF108" },
                    { id: "laptop", label: "Laptop only", icon: "\uF2CC" },
                    { id: "mirror", label: "Mirror", icon: "\uF24D" }
                ]
                delegate: Components.TextButton {
                    required property var modelData
                    text: modelData.label
                    enabled: !applyCmd.busy && root.monitors.length > 0
                    onClicked: root.applyLayout(modelData.id)
                }
            }
        }
    }
}
