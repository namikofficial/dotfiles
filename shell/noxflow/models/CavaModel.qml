import QtQml
import Quickshell
import Quickshell.Io

// CavaModel — audio spectrum bars from a single `cava` raw-stdout process.
//
// The process exists only while output audio is actually playing (and not
// muted/zero-volume). When silent the Process is stopped and no timer, socket
// or subprocess remains running, so idle CPU is zero.
QtObject {
    id: root

    property var mediaModel: null
    property var audioModel: null
    property bool active: true
    property int barCount: 32
    property real maxValue: 100
    property var bars: []
    property bool running: false
    property bool available: true
    property string lastError: ""

    readonly property bool outputMuted: root.audioModel ? !!root.audioModel.outputMuted : false
    readonly property int outputVolumePercent: root.audioModel
        ? root.audioModel.outputVolumePercent : 100
    readonly property bool mediaPlaying: root.mediaModel
        ? root.mediaModel.playbackStatus === "playing" : false
    readonly property bool hasOutputStreams: {
        if (!root.audioModel || !root.audioModel.streams) return false;
        var streams = root.audioModel.streams;
        for (var i = 0; i < streams.length; i++) {
            if (streams[i] && streams[i].direction === "output") return true;
        }
        return false;
    }
    readonly property bool playing: root.active && !root.outputMuted
        && root.outputVolumePercent > 0
        && (root.mediaPlaying || root.hasOutputStreams)

    readonly property string stateDir: {
        var state = Quickshell.env("XDG_STATE_HOME");
        if (!state) state = (Quickshell.env("HOME") || "") + "/.local/state";
        return state + "/noxflow";
    }
    readonly property string configPath: stateDir + "/cava-raw.conf"
    readonly property string configText: "[general]\n"
        + "bars = " + root.barCount + "\n"
        + "framerate = 60\n"
        + "sensitivity = 100\n"
        + "[input]\n"
        + "method = pulse\n"
        + "source = auto\n"
        + "[output]\n"
        + "method = raw\n"
        + "raw_target = /dev/stdout\n"
        + "data_format = ascii\n"
        + "ascii_max_range = " + Math.round(root.maxValue) + "\n"
        + "bar_delimiter = 59\n"
        + "frame_delimiter = 10\n"

    onPlayingChanged: {
        if (root.playing) root.start();
        else root.stop();
    }
    onActiveChanged: if (!root.active) root.stop();

    function consumeFrame(line) {
        if (!root.running) return;
        var text = String(line || "").trim();
        if (text === "") return;
        var parts = text.split(";");
        var next = [];
        for (var i = 0; i < parts.length; i++) {
            var value = parseFloat(parts[i]);
            if (!isFinite(value)) continue;
            next.push(Math.max(0, Math.min(root.maxValue, value)));
        }
        if (next.length > 0) root.bars = next;
    }

    function start() {
        if (root.running || !root.playing) return;
        root.lastError = "";
        root.running = true;
        root.cavaProcess.running = true;
    }

    function stop() {
        if (root.cavaProcess.running) root.cavaProcess.running = false;
        root.running = false;
        root.bars = [];
    }

    property Process cavaProcess: Process {
        id: cavaProcess
        command: [
            "sh", "-c",
            "mkdir -p \"$1\" && printf '%s' \"$2\" > \"$3\" && exec cava -p \"$3\"",
            "sh", root.stateDir, root.configText, root.configPath
        ]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) { root.consumeFrame(line); }
        }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                var text = String(line || "").trim();
                if (text !== "") root.lastError = text;
            }
        }
        onRunningChanged: {
            if (!cavaProcess.running && root.running) root.running = false;
        }
        onExited: function(code) {
            root.running = false;
            root.bars = [];
            if (code !== 0) {
                root.available = false;
                if (root.lastError === "") root.lastError = "cava exited with code " + code;
            }
        }
    }
}
