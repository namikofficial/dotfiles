import QtQuick
import Quickshell
import Quickshell.Io
import "../../theme" as Theme

// CavaSpectrum — live cava audio visualisation for Media Card 2.0.
//
// cava only runs while the panel is visible AND playback is active (0% CPU
// when silent, per W2.4). The raw ASCII frame format keeps the parser tiny:
// each frame is a newline-terminated `;`-separated list of bar values.
Item {
    id: root

    property bool active: false
    property bool isPlaying: false
    property int barCount: 22
    property var values: []
    property bool failed: false
    property bool running: false

    readonly property string script: [
        "cava -p <(printf '[general]\\nframerate=60\\nbars=22\\n[output]\\nmethod=raw\\nraw_target=/dev/stdout\\ndata_format=ascii\\nbar_delimiter=59\\nframe_delimiter=10\\nchannels=mono\\n[input]\\nmethod=pulse\\nsource=auto\\n')"
    ].join("")

    function ingest(line) {
        if (!line) return;
        var parts = String(line).split(";");
        var next = [];
        for (var i = 0; i < Math.min(root.barCount, parts.length); i++) {
            var n = Number(parts[i]);
            if (!isFinite(n)) n = 0;
            next.push(Math.max(0, Math.min(100, n)));
        }
        if (next.length > 0) root.values = next;
    }

    function sync() {
        var should = root.active && root.isPlaying && !root.failed;
        if (proc.running !== should) proc.running = should;
        root.running = proc.running;
        if (!should) root.values = [];
        if (root.active && root.isPlaying && root.failed) {
            // A missing cava binary is not retried every frame; the panel
            // shows the unavailable state instead.
        }
    }

    onActiveChanged: root.sync()
    onIsPlayingChanged: root.sync()
    Component.onCompleted: Qt.callLater(root.sync)

    Process {
        id: proc
        command: ["bash", "-c", root.script]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) { root.ingest(line) }
        }
        onExited: function(code) {
            root.running = false;
            if (code !== 0) {
                root.failed = true;
                root.values = [];
            }
        }
    }

    implicitHeight: Theme.Tokens.scaled(28)

    Row {
        id: spectrumRow
        anchors.fill: parent
        anchors.leftMargin: Theme.Tokens.scaled(4)
        anchors.rightMargin: Theme.Tokens.scaled(4)
        spacing: Theme.Tokens.scaled(2)
        visible: !root.failed

        Repeater {
            model: root.barCount
            delegate: Rectangle {
                required property int index
                readonly property real level: index < root.values.length
                    ? root.values[index] / 100 : 0
                width: Math.max(Theme.Tokens.scaled(2),
                    (spectrumRow.width - (root.barCount - 1) * spectrumRow.spacing) / root.barCount)
                height: Math.max(Theme.Tokens.scaled(2), Theme.Tokens.scaled(26) * level)
                radius: 1
                anchors.bottom: parent.bottom
                color: Theme.Tokens.tonalSecondary
                opacity: 0.35 + 0.65 * level
                Behavior on height { enabled: !Theme.Tokens.reducedMotion; NumberAnimation { duration: Theme.Tokens.durationShort } }
            }
        }
    }
}
