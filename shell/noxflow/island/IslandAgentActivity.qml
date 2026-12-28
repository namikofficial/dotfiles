import QtQuick
import "../components" as Components

// IslandAgentActivity — live background agent/build activity pill and voice
// dictation waveform producer.
//
// Polls the process table at a low cadence for omp/opencode/cargo/pnpm and for
// the local push-to-talk whisper process, resolving the matching tmux pane so
// clicking the island can jump to that pane. When noxd exposes a native
// `activity` provider the daemon supersedes this probe (the pill reads the same
// kind either way).
Item {
    id: root

    property var host: null
    property var noxd: null
    property bool active: true
    readonly property int intervalMs: 2500
    property string script: [
        "a=$(ps -eo etimes=,comm=,args= 2>/dev/null | awk '{ c=$2; if (c==\"omp\" || c==\"opencode\" || c==\"cargo\" || c==\"pnpm\" || $3 ~ /(^|\\/)pnpm$/) { print $1 \"|\" c; exit } }')",
        "if [ -n \"$a\" ]; then",
        "  p=$(tmux list-panes -a -F '#{pane_id}|#{pane_current_command}' 2>/dev/null | awk -F'|' 'tolower($2) ~ /^(omp|opencode|cargo|pnpm)$/ {print $1; exit}')",
        "  printf 'agent|%s|%s' \"$a\" \"$p\"",
        "else",
        "  d=$(ps -eo etimes=,args= 2>/dev/null | awk '/nox-whisper|-m whisper|whisper-dictation/ && !/awk/ {print $1; exit}')",
        "  [ -n \"$d\" ] && printf 'dictation|%s' \"$d\"",
        "fi"
    ].join("\n")

    function formatElapsed(seconds) {
        var total = Math.max(0, Math.floor(Number(seconds) || 0));
        var m = Math.floor(total / 60);
        var s = total % 60;
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    function poll() {
        if (!root.active || !root.host || probe.busy) return;
        probe.runShell(root.script);
    }

    property Components.Command probe: Components.Command {
        label: "Agent activity probe"
        onExited: function(code) {
            if (code === 0 && root.host) {
                var text = String(root.probe.output || "").trim();
                if (text.indexOf("agent|") === 0) {
                    var parts = text.split("|");
                    var elapsed = parseInt(parts[1], 10);
                    var cmd = String(parts[2] || "agent");
                    var pane = parts.length > 3 ? String(parts[3] || "").trim() : "";
                    if (!isNaN(elapsed)) {
                        root.host.agentPane = pane;
                        root.host.agentElapsedSeconds = elapsed;
                        root.host.agentCommand = cmd;
                        var label = cmd + " · " + root.formatElapsed(elapsed);
                        root.host.enqueue("agent-activity", label, "\uF0AD", 0, 1, 1, 5000);
                    }
                } else if (text.indexOf("dictation|") === 0) {
                    var dictParts = text.split("|");
                    var dictElapsed = parseInt(dictParts[1], 10);
                    if (!isNaN(dictElapsed)) {
                        root.host.agentPane = "";
                        root.host.enqueue("dictation", "Listening · " + root.formatElapsed(dictElapsed),
                                          "\uF130", 0, 1, 8, 5000);
                    }
                } else {
                    if (root.host.agentPane !== "" && root.host.currentKind !== "agent-activity")
                        root.host.agentPane = "";
                    if (!text.length) root.host.agentPane = "";
                }
            }
            pollTimer.restart();
        }
    }

    Timer {
        id: pollTimer
        interval: root.intervalMs
        repeat: false
        onTriggered: root.poll()
    }

    Component.onCompleted: Qt.callLater(function() { pollTimer.start(); })
}
