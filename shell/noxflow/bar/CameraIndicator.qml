import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../theme" as Theme
import "." as Local
import "../components" as Components

// Pulsing amber camera privacy dot. Uses noxd's PipeWire privacy snapshot
// when present and otherwise falls back to the running-camera probe.
Local.BarStatusPill {
    id: root

    visible: root.cameraInUse
    occupied: true
    railItem: true
    minimumWidth: Theme.Tokens.scaled(30)
    horizontalPadding: Theme.Tokens.scaled(8)
    tooltipText: "Camera in use"

    property var noxd: null
    property bool cameraInUse: false
    readonly property int pollIntervalMs: 4000

    function noxdFlag() {
        var cache = root.noxd && root.noxd.snapshotCache ? root.noxd.snapshotCache : null;
        if (!cache) return null;
        var provider = cache.pipewire || cache.privacy;
        if (!provider || !provider.data) return null;
        var data = provider.data;
        if (data.camera_active !== undefined) return !!data.camera_active;
        if (data.privacy && data.privacy.camera_active !== undefined) return !!data.privacy.camera_active;
        return null;
    }

    function poll() {
        var known = root.noxdFlag();
        if (known !== null) {
            root.cameraInUse = known;
            pollTimer.restart();
            return;
        }
        if (probe.running) return;
        probe.runShell(
            "pw-dump 2>/dev/null | jq -r "
            + "'.[] | select(.type == \"PipeWire:Interface:Node\") "
            + "| select(.info.state == \"running\") "
            + "| .info.props as $p "
            + "| select($p[\"media.class\"] == \"Video/Source\" "
            + "and $p[\"media.role\"] == \"Camera\") | \"in-use\"' "
            + "| head -n 1");
    }

    Component.onCompleted: Qt.callLater(root.poll)

    property Components.Command probe: Components.Command {
        label: "Camera activity probe"
        onExited: function (code) {
            root.cameraInUse = code === 0 && root.probe.output.trim() === "in-use";
            pollTimer.restart();
        }
    }

    Timer {
        id: pollTimer
        interval: root.pollIntervalMs
        repeat: true
        running: true
        onTriggered: root.poll()
    }

    Rectangle {
        width: Theme.Tokens.scaled(8)
        height: Theme.Tokens.scaled(8)
        radius: 4
        color: Theme.Tokens.stateWarning
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: root.cameraInUse
            NumberAnimation { from: 1.0; to: 0.3; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.3; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
        }
    }
    Text {
        text: "\uF03D"
        color: Theme.Tokens.stateWarning
        font.family: Theme.Tokens.iconFont
        font.pixelSize: Theme.Tokens.typographyLabelMedium
    }
}
