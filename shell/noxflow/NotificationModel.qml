// NotificationModel — the shell's notification store.
//
// Decision 5: Quickshell owns org.freedesktop.Notifications and dunst is
// retired, so this is a plain in-memory store fed by services/NotificationBridge
// with Do Not Disturb as one property right here.
//
// It used to carry two dead paths: a `dunstctl` query and setter for DND, and a
// noxd `notifications` provider snapshot. noxd registers no such provider, so
// `applySnapshot` could never fire — and `addNotification` had no caller at all,
// which is why the bar's notification pill and the notification centre rendered
// permanently empty while looking perfectly healthy.

import QtQml
import Quickshell
import "ModelUtils.js" as Utils

QtObject {
    id: root

    property string providerName: "notifications"
    // Quickshell's NotificationServer is the ingress. `source` stays
    // "quickshell" so the views and the log can say which daemon owns the bus.
    property string source: "quickshell"
    property string ingressStatus: "quickshell"
    property string status: "available"
    readonly property bool available: status === "available"

    // ── State ──
    property bool dnd: false
    // Keep details hidden while locked, while screen sharing, or until the
    // PipeWire capture state has been checked. Notifications remain available
    // in memory and return to normal when the privacy condition ends.
    property bool lockedRedacted: true
    property bool screenCaptureActive: false
    property bool screenCaptureStatusKnown: false
    readonly property bool privacyRedacted: lockedRedacted
        || !screenCaptureStatusKnown || screenCaptureActive
    // Human-readable cause for the current redaction. The centre renders this
    // verbatim instead of assuming every redacted state is a locked session.
    readonly property string redactionReason: {
        if (root.noxdConnectionState !== "subscribed") return "Daemon offline";
        if (root.lockedRedacted) return "Locked";
        if (root.screenCaptureActive) return "Screen sharing active";
        if (!root.screenCaptureStatusKnown) return "Screen status unknown";
        return "";
    }
    // Privacy/pipewire state comes from noxd snapshots only. While noxd is
    // connecting or reconnecting the model keeps fail-closed defaults:
    // unknown capture status redacts content instead of guessing.
    property var noxd: null
    property string noxdConnectionState: "connecting"
    property var notifications: []      // active notifications
    property var history: []            // dismissed/expired (max 50)
    // Active toast popups are a presentation queue separate from the live
    // notification list: a toast may disappear while its notification and
    // action buttons stay available in the centre.
    property var toasts: []
    property int maxToasts: 3
    // Seen state tracks the unread count independently of toast expiry and
    // retention: notifications stay retained in the active list or history
    // after they have been seen.
    property var seenIds: []
    readonly property int unreadCount: root.countUnread(root.notifications)
    property int maxActive: 20
    property int maxHistory: 50
    property int nextId: 1

    function setConnectionState(state) {
        root.noxdConnectionState = state || "disconnected";
        if (root.noxdConnectionState !== "subscribed") {
            root.screenCaptureActive = false;
            root.screenCaptureStatusKnown = false;
        }
    }

    function privacyValue(data, keys) {
        if (!data || typeof data !== "object") return undefined;
        for (var i = 0; i < keys.length; i++) {
            var value = data[keys[i]];
            if (value !== undefined && value !== null) return value;
        }
        return undefined;
    }

    function booleanValue(value) {
        if (typeof value === "boolean") return value;
        if (typeof value === "number") return value !== 0;
        if (typeof value === "string") {
            var lower = value.toLowerCase();
            return lower === "active" || lower === "true" || lower === "yes"
                || lower === "running" || lower === "1";
        }
        if (value && typeof value === "object") {
            if (typeof value.active === "boolean") return value.active;
            if (typeof value.running === "boolean") return value.running;
            if (typeof value.enabled === "boolean") return value.enabled;
        }
        return undefined;
    }

    function applyPrivacyRecord(record) {
        if (!record || typeof record !== "object") return false;
        var privacy = record.privacy && typeof record.privacy === "object" ? record.privacy : record;
        var active = root.booleanValue(root.privacyValue(privacy, [
            "screen_capture_active", "screen_capture", "screen_share_active",
            "screen_share", "screen_sharing", "sharing_screen",
            "screencast_active", "screen_capture_running"
        ]));
        if (active !== undefined) {
            root.screenCaptureActive = active;
            root.screenCaptureStatusKnown = true;
            return true;
        }
        var known = root.privacyValue(privacy, [
            "screen_capture_known", "screen_share_known", "privacy_known"
        ]);
        if (typeof known === "boolean") {
            root.screenCaptureStatusKnown = known;
            if (!known) root.screenCaptureActive = false;
            return true;
        }
        var status = root.privacyValue(privacy, ["screen_capture_status", "privacy_status"]);
        if (typeof status === "string") {
            var lower = status.toLowerCase();
            if (lower === "available" || lower === "ok" || lower === "none" || lower === "inactive") {
                root.screenCaptureActive = false;
                root.screenCaptureStatusKnown = true;
                return true;
            }
            if (lower === "active" || lower === "sharing" || lower === "capturing") {
                root.screenCaptureActive = true;
                root.screenCaptureStatusKnown = true;
                return true;
            }
            if (lower === "unknown" || lower === "unavailable" || lower === "error") {
                root.screenCaptureActive = false;
                root.screenCaptureStatusKnown = false;
                return true;
            }
        }
        return false;
    }

    function applyNoxdSnapshot(provider, snapshot) {
        if (!snapshot || typeof snapshot !== "object") return false;
        var isPrivacyProvider = provider === "privacy" || provider === "pipewire";
        if (!isPrivacyProvider && provider !== "audio") return false;
        if (snapshot.status === "unavailable" || snapshot.status === "error") {
            if (!isPrivacyProvider) return false;
            root.screenCaptureActive = false;
            root.screenCaptureStatusKnown = false;
            return true;
        }
        var data = snapshot.data && typeof snapshot.data === "object" ? snapshot.data : null;
        if (!data) return false;
        return root.applyPrivacyRecord(data);
    }

    // ── Signals (names prefixed to avoid clashing with property change signals) ──
    signal sigNotificationAdded(var notification)
    signal sigNotificationRemoved(int id)
    signal sigNotificationDismissed(int id)
    signal sigDndChanged(bool enabled)

    // ── Public API ──
    function addNotification(appName, summary, body, icon, urgency, actions, timeout) {
        var notification = {
            id: nextId++,
            app_name: appName || "",
            app_icon: icon || "",
            summary: summary || "",
            body: body || "",
            urgency: urgency || "normal",
            time: Date.now(),
            actions: Utils.asArray(actions),
            dismissable: true,
            timeout: timeout === undefined ? 5000 : Math.max(0, Number(timeout)),
            timestamp: new Date().toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
        };

        // DND suppresses presentation but retains the notification in history;
        // critical notifications remain visible immediately.
        if (dnd && urgency !== "critical") {
            pushHistory(notification);
            return notification.id;
        }

        // Trim active list
        while (notifications.length >= maxActive) {
            var removed = notifications.shift();
            pushHistory(removed);
        }

        notifications = notifications.concat([notification]);
        root.notifyArrival(notification);
        return notification.id;
    }

    /// Called by NotificationBridge for a genuinely NEW notification id (not
    /// a replacement). Emits the arrival signal (the shell's sound hook) and
    /// enqueues a bounded toast when presentation is allowed.
    function notifyArrival(note) {
        if (!note) return false;
        root.sigNotificationAdded(note);
        return root.pushToast(note);
    }

    function toastIndex(id) {
        var key = String(id);
        for (var i = 0; i < root.toasts.length; i++) {
            var note = root.toasts[i];
            if (note && String(note.id) === key) return i;
        }
        return -1;
    }

    function hasToast(id) {
        return root.toastIndex(id) >= 0;
    }

    function pushToast(note) {
        if (!note) return false;
        // DND suppresses presentation (critical alerts still surface) and
        // nothing may be toasted while privacy redaction is active.
        if (root.dnd && note.urgency !== "critical") return false;
        if (root.privacyRedacted) return false;
        var key = String(note.id);
        var next = [note];
        for (var i = 0; i < root.toasts.length; i++) {
            var existing = root.toasts[i];
            if (existing && String(existing.id) !== key) next.push(existing);
        }
        root.toasts = next.slice(0, root.maxToasts);
        return true;
    }

    function updateToast(note) {
        if (!note) return false;
        var key = String(note.id);
        var idx = root.toastIndex(key);
        if (root.dnd && note.urgency !== "critical") {
            root.removeToast(key);
            return false;
        }
        if (root.privacyRedacted) return false;
        if (idx < 0) return false;
        var next = root.toasts.slice();
        next[idx] = note;
        root.toasts = next;
        return true;
    }

    function removeToast(id) {
        var key = String(id);
        var next = [];
        var removed = false;
        for (var i = 0; i < root.toasts.length; i++) {
            var note = root.toasts[i];
            if (note && String(note.id) === key) {
                removed = true;
                continue;
            }
            next.push(note);
        }
        if (removed) root.toasts = next;
        return removed;
    }

    function clearToasts() {
        if (root.toasts.length > 0) root.toasts = [];
    }

    function isSeen(id) {
        var key = id !== undefined && id !== null ? String(id) : "";
        return key !== "" && (root.seenIds || []).indexOf(key) >= 0;
    }

    function isUnread(note) {
        if (!note) return false;
        var key = note.id !== undefined && note.id !== null ? String(note.id) : "";
        return key === "" || !root.isSeen(key);
    }

    function countUnread(items) {
        var list = items || [];
        var count = 0;
        for (var i = 0; i < list.length; i++) {
            if (root.isUnread(list[i])) count++;
        }
        return count;
    }

    function markSeen(id) {
        var key = id !== undefined && id !== null ? String(id) : "";
        if (key === "" || root.isSeen(key)) return;
        root.seenIds = root.seenIds.concat([key]).slice(-400);
    }

    function markAllSeen() {
        var next = root.seenIds.slice();
        for (var i = 0; i < root.notifications.length; i++) {
            var note = root.notifications[i];
            var key = note && note.id !== undefined && note.id !== null ? String(note.id) : "";
            if (key !== "" && next.indexOf(key) < 0) next.push(key);
        }
        root.seenIds = next.slice(-400);
    }

    function dismissNotification(id) {
        var idx = findIndex(id);
        if (idx < 0) return false;
        var note = notifications[idx];
        notifications = notifications.slice(0, idx).concat(notifications.slice(idx + 1));
        sigNotificationRemoved(id);
        sigNotificationDismissed(id);
        pushHistory(note);
        return true;
    }

    function clearAll() {
        var active = notifications;
        notifications = [];
        for (var i = 0; i < active.length; i++) {
            var note = active[i];
            pushHistory(note);
        }
    }

    function clearHistory() {
        history = [];
    }

    function findIndex(id) {
        for (var i = 0; i < notifications.length; i++) {
            if (notifications[i].id === id) return i;
        }
        return -1;
    }

    function dedupePrependHistory(currentHistory, note) {
        var list = Utils.asArray(currentHistory);
        if (!note) return list;
        var noteId = note.id !== undefined && note.id !== null ? String(note.id) : "";
        var filtered = [];
        for (var i = 0; i < list.length; i++) {
            var existing = list[i];
            var existingId = existing && existing.id !== undefined && existing.id !== null
                ? String(existing.id) : "";
            if (noteId !== "" && existingId === noteId) continue;
            filtered.push(existing);
        }
        return [note].concat(filtered).slice(0, maxHistory);
    }

    function pushHistory(note) {
        history = dedupePrependHistory(history, note);
    }

    function removeFromHistory(id) {
        var targetId = String(id);
        history = history.filter(function(entry) {
            return !entry || String(entry.id) !== targetId;
        });
    }

    function pullNonCriticalToHistory() {
        var nextHistory = root.history.slice();
        var keep = [];
        // Active notifications arrive newest-first; walk oldest-to-newest
        // before prepending so the newest archived note stays at the front.
        for (var i = root.notifications.length - 1; i >= 0; i--) {
            var note = root.notifications[i];
            if (note && note.urgency === "critical") keep.unshift(note);
            else nextHistory = dedupePrependHistory(nextHistory, note);
        }
        notifications = keep;
        root.history = nextHistory.slice(0, root.maxHistory);
    }

    /// Toggle Do Not Disturb. This is the single write path: there is no
    /// daemon to ask, so the property *is* the state.
    function toggleDnd() {
        setDnd(!root.dnd);
    }

    function setDnd(enabled) {
        var nextDnd = !!enabled;
        if (root.dnd === nextDnd) return;
        root.dnd = nextDnd;
        if (nextDnd) {
            pullNonCriticalToHistory();
            root.clearToasts();
        }
        root.sigDndChanged(root.dnd);
    }

    property string dndOutput: ""

    /// Replace the whole active list from the bridge. The bridge owns the live
    /// set, so this replaces rather than merges — a merge would leave notes
    /// behind that the server no longer holds.
    function replaceAll(items, dndEnabled) {
        if (dndEnabled !== undefined) root.dnd = !!dndEnabled;
        var next = [];
        var nextHistory = root.history.slice();
        // The bridge publishes newest-first. Walk oldest-to-newest before
        // prepending so history stays newest-first, and unshift the active
        // list so its incoming order is preserved.
        for (var i = items.length - 1; i >= 0; i--) {
            var note = items[i];
            // DND suppresses presentation but keeps the note in history, the
            // same rule addNotification() has always used.
            if (root.dnd && note && note.urgency !== "critical") {
                nextHistory = dedupePrependHistory(nextHistory, note);
                continue;
            }
            next.unshift(note);
        }
        notifications = next;
        root.history = nextHistory.slice(0, root.maxHistory);
    }

    /// Called when DND flips so already-visible notes are pulled back.
    function applyDnd(enabled) {
        var nextDnd = !!enabled;
        var changed = root.dnd !== nextDnd;
        root.dnd = nextDnd;
        if (nextDnd) {
            pullNonCriticalToHistory();
            root.clearToasts();
        }
        if (changed) root.sigDndChanged(nextDnd);
    }
}
