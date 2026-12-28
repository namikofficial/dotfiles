import QtQuick

// IslandAgentActivity — live background agent/build activity pill and voice
// dictation waveform producer.
//
// Consumes noxd's `activity` provider snapshot (scanned by the daemon from
// /proc, with TMUX_PANE inherited from each process) so the shell never runs
// its own ps/tmux polling loop.
Item {
    id: root

    property var host: null
    property var noxd: null
    property bool active: true

    // The daemon re-publishes this provider only when the scanned set changes.
    readonly property var activitySnapshot: root.noxd && root.noxd.snapshotCache
        ? root.noxd.snapshotCache.activity : null

    onActivitySnapshotChanged: root.applySnapshot(root.activitySnapshot)
    Component.onCompleted: Qt.callLater(function() { root.applySnapshot(root.activitySnapshot); })

    function formatElapsed(seconds) {
        var total = Math.max(0, Math.floor(Number(seconds) || 0));
        var m = Math.floor(total / 60);
        var s = total % 60;
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    function applySnapshot(snapshot) {
        if (!root.active || !root.host) return;
        var data = snapshot && snapshot.data ? snapshot.data : null;
        if (!data) return;
        var items = Array.isArray(data.items) ? data.items : [];
        var primary = null;
        var dictation = null;
        for (var i = 0; i < items.length; i++) {
            var item = items[i];
            if (!item) continue;
            if (item.kind === "dictation") {
                if (!dictation) dictation = item;
            } else if (!primary) {
                primary = item;
            }
        }
        if (primary) {
            var elapsed = parseInt(primary.elapsed_seconds, 10);
            var cmd = String(primary.command || primary.process || "agent");
            var pane = primary.tmux_pane ? String(primary.tmux_pane).trim() : "";
            if (!isNaN(elapsed)) {
                root.host.agentPane = pane;
                root.host.agentElapsedSeconds = elapsed;
                root.host.agentCommand = cmd;
                var label = cmd + " · " + root.formatElapsed(elapsed);
                root.host.enqueue("agent-activity", label, "\uF0AD", 0, 1, 1, 5000);
            }
            return;
        }
        if (dictation) {
            var dictElapsed = parseInt(dictation.elapsed_seconds, 10);
            if (!isNaN(dictElapsed)) {
                root.host.agentPane = "";
                root.host.enqueue("dictation", "Listening · " + root.formatElapsed(dictElapsed),
                                  "\uF130", 0, 1, 8, 5000);
            }
            return;
        }
        if (root.host.agentPane !== "" && root.host.currentKind !== "agent-activity")
            root.host.agentPane = "";
        if (items.length === 0) root.host.agentPane = "";
    }
}
