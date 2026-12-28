import QtQuick
import Quickshell
import Quickshell.Io
import "../theme" as Theme
import "." as Local
import "../components" as Components

// MicIndicator.qml — pulsing amber privacy dot while an application captures
// the microphone. Reads noxd's PipeWire privacy state when the daemon exposes
// it; until then it falls back to the running-source probe.
Local.BarStatusPill {
    id: root

    visible: root.micInUse
    occupied: true
    railItem: true
    minimumWidth: Theme.Tokens.scaled(30)
    horizontalPadding: Theme.Tokens.scaled(8)
    tooltipText: "Microphone in use" + (root.captureNames.length > 0 ? " by " + root.captureNames.join(", ") : "")

    property var noxd: null
    property bool micInUse: false
    property var captureNames: []

    readonly property int pollIntervalMs: 4000

    function noxdFlag() {
        var cache = root.noxd && root.noxd.snapshotCache ? root.noxd.snapshotCache : null;
        if (!cache) return null;
        var provider = cache.pipewire || cache.privacy || cache.audio;
        if (!provider || !provider.data) return null;
        var data = provider.data;
        if (data.mic_active !== undefined) return !!data.mic_active;
        if (data.privacy && data.privacy.mic_active !== undefined) return !!data.privacy.mic_active;
        return null;
    }

    function poll() {
        var known = root.noxdFlag();
        if (known !== null) {
            root.micInUse = known;
            if (!known) root.captureNames = [];
            pollTimer.restart();
            return;
        }
        if (probe.running) return;
        captureNames = [];
        probe.runShell(
            "pactl list sources 2>/dev/null | awk -F': *' "
            + "'/^Source:/ { state=\"\" } "
            + "/^\\s*State:/ { state=$2 } "
            + "/^\\s*Name:/ { if (state == \"RUNNING\" && $2 !~ /\\.monitor$/) print $2 }'");
    }

    Component.onCompleted: Qt.callLater(root.poll)

    property Components.Command probe: Components.Command {
        label: "Microphone probe"
        onExited: function (code) {
            if (code === 0) {
                root.captureNames = root.probe.output.split("\n")
                    .map(function(line) { return String(line).trim() })
                    .filter(function(line) { return line !== ""; });
                root.micInUse = root.captureNames.length > 0;
            } else {
                root.micInUse = false;
                root.captureNames = [];
            }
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
            running: root.micInUse
            NumberAnimation { from: 1.0; to: 0.3; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.3; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
        }
    }
    Text {
        text: "\uF130"
        color: Theme.Tokens.stateWarning
        font.family: Theme.Tokens.iconFont
        font.pixelSize: Theme.Tokens.typographyLabelMedium
    }
}
