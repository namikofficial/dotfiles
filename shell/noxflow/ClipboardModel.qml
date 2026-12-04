// Clipboard history is owned by Author Clipboard. This model adapts its
// versioned JSON response for NoxFlow without keeping a second history store.
import QtQml
import Quickshell
import "components" as Components

QtObject {
    id: root

    property var history: []
    property bool loading: false
    property string error: ""
    readonly property int count: history.length

    property Components.Command historyCommand: Components.Command {
        label: "Load Author Clipboard history"
        onExited: function(code) {
            root.loading = false;
            if (code !== 0) { root.error = errorOutput || "Clipboard history unavailable"; return; }
            try {
                var payload = JSON.parse(output);
                var items = payload && payload.data && Array.isArray(payload.data.items) ? payload.data.items : [];
                root.history = items.map(function(item) {
                    var stamp = Date.parse(item.timestamp || "");
                    var text = String(item.plain_text || item.preview || "");
                    if (!text) text = item.content_type === "image" ? "Image clipboard item" : "Clipboard item";
                    return { id: String(item.id), text: text, timestamp: isNaN(stamp) ? Date.now() : stamp,
                        contentType: String(item.content_type || "text"), mimeType: String(item.mime_type || "") };
                });
                root.error = "";
            } catch (e) {
                root.error = "Clipboard history response could not be read";
            }
        }
    }

    property Components.Command copyCommand: Components.Command {
        label: "Copy Author Clipboard item"
        onExited: function(code) {
            if (code !== 0) root.error = errorOutput || "Clipboard item could not be copied";
            else root.error = "";
        }
    }

    property Components.Command clearCommand: Components.Command {
        label: "Clear Author Clipboard history"
        onExited: function(code) {
            if (code !== 0) root.error = errorOutput || "Clipboard history could not be cleared";
            else root.refresh();
        }
    }

    function refresh() {
        if (historyCommand.running) return false;
        loading = true;
        return historyCommand.run(["author-clipboard-ctl", "history", "--json"]);
    }
    function copyEntry(id) {
        if (!id || copyCommand.running) return false;
        return copyCommand.run(["author-clipboard-ctl", "copy", String(id)]);
    }
    function removeEntry(id) {
        // Author Clipboard intentionally has no per-item delete operation.
        return false;
    }
    function clearAll() {
        if (clearCommand.running) return false;
        return clearCommand.run(["author-clipboard-ctl", "clear"]);
    }
    function formatTime(timestamp) {
        var diff = Date.now() - Number(timestamp);
        if (diff < 60000) return "just now";
        if (diff < 3600000) return Math.floor(diff / 60000) + "m ago";
        if (diff < 86400000) return Math.floor(diff / 3600000) + "h ago";
        return Math.floor(diff / 86400000) + "d ago";
    }
    function previewText(text) {
        var firstLine = String(text || "").split("\n")[0] || "";
        return firstLine.length > 60 ? firstLine.substring(0, 57) + "..." : firstLine;
    }
    function asLauncherItems(limit) {
        var items = [];
        for (var i = 0; i < Math.min(history.length, limit || 10); i++) {
            var entry = history[i];
            items.push({ title: previewText(entry.text), icon: entry.contentType === "image" ? "▧" : "◆",
                subtitle: formatTime(entry.timestamp), action: "copy_author_clipboard", actionParams: { id: entry.id }, entryId: entry.id });
        }
        return items;
    }
    Component.onCompleted: refresh()
}
