import QtQml
import QtQuick
import Quickshell
import Quickshell.Services.Notifications as Notify
import "../surfaces/notifications" as NotificationSurfaces

// NotificationBridge.qml — the shell's org.freedesktop.Notifications owner.
//
// Decision 5: Quickshell owns notifications and dunst is retired, so there is
// one place for Do Not Disturb instead of three disagreeing write paths.
//
// Before this existed the notification pill and the notification centre
// rendered permanently empty: NotificationModel had no producer at all
// (`addNotification` had zero callers) and noxd registers no `notifications`
// provider, so the subscription Phase 2 removed was correct — but nothing
// replaced it. This is the replacement.
//
// ── How this Quickshell build actually behaves ──
// Everything here was established by measurement against quickshell 0.3.2, not
// from the docs, and three of the four obvious approaches do not work:
//
//   * `NotificationServer` is **not** usable as a bare singleton reference.
//     `NotificationServer.trackedNotifications` evaluates to `undefined` and
//     the DBus name is never claimed. It must be instantiated as an object;
//     only then does the server start and register.
//   * `trackedNotifications` is a QAbstractItemModel whose `rowCount()` stays
//     **0 even while a notification is live**. Wiring a Repeater to it — the
//     obvious way to learn about inserts and removes — yields a model that
//     silently produces zero delegates, forever. It is not an error, it is
//     just empty. Do not use it.
//   * The server exposes exactly one signal, `notification(Notification)`.
//     There is no `dismissed` signal and no `objectInserted`/`objectRemoved`
//     on the model — and `Notification.closed(reason)`, though it exists, is
//     never emitted, because the server never tracks what it hands to QML.
//     Measured: a notification sent with a 2000 ms expire_timeout was still
//     live ten seconds later, and a sender-initiated CloseNotification on the
//     DBus interface produced no `closed` either.
//
// So arrivals come from the `notification` signal and departures are owned by
// this file: a one-second sweep retires whatever has outlived its
// expire_timeout, and a dismiss here calls `Notification.dismiss()` so the
// sending application is still told. The one thing that cannot be observed is a
// sender closing its own notification behind our back; such a notification stays
// until its timeout. That is a real limitation of retiring dunst and is
// documented rather than papered over.
//
// Do Not Disturb is enforced here rather than by pausing a daemon. This
// NotificationServer has no pause API, so DND suppresses *presentation* and
// keeps the notification in history. A suppressed notification is not dropped
// — that is weaker than dunst's true pause and is the documented cost of
// retiring dunst.

Item {
    id: root

    // ── Inputs ──
    required property var model          // NotificationModel.qml

    // ── The notification server ──
    // Instantiated, never referenced as a singleton — see the note above.
    Notify.NotificationServer {
        id: server
        actionsSupported: true
        bodySupported: true
        imageSupported: true
        persistenceSupported: true
        keepOnReload: true
    }

    // ── Do Not Disturb ──
    // One property on one model. dunstctl set-paused/is-paused are gone.
    readonly property bool dnd: root.model ? root.model.dnd : false

    onDndChanged: {
        // Re-evaluate presentation: a notification already on screen when DND
        // turns on is pulled back to history rather than left visible.
        if (root.model) root.model.applyDnd(root.dnd);
        // Toast deadlines that no longer have a visible toast must not keep
        // the sweep running.
        root.refreshSweep();
    }

    // A screen-share that starts while a toast is on screen hides it at once
    // so redaction cannot leak through an already-visible popup.
    Connections {
        target: root.model
        function onPrivacyRedactedChanged() {
            if (root.model && root.model.privacyRedacted
                    && typeof root.model.clearToasts === "function")
                root.model.clearToasts();
            root.refreshSweep();
        }
    }

    // ── Live set ──
    // Keyed by the server's own notification id so a replacement of the same
    // id updates in place instead of duplicating.
    //
    // These are deliberately plain JS structures. They are only ever read
    // imperatively — never from a binding — because QML cannot observe a key
    // being written into a JS object. Anything that needs to react goes
    // through `order`, which *is* a property assignment.
    property var live: ({})          // id -> Notification object
    property var notes: ({})         // id -> translated note snapshot
    // Every id the server has ever announced here. A replacement (same id
    // arrives again) must not fire a second arrival event, toast, or sound.
    property var seen: ({})          // id -> true
    property var arrivedAt: ({})     // id -> { ms, label } recorded on arrival
    property var order: []            // ids, oldest first

    // Toast deadlines live only for the popup: expireTimeout === 0 keeps both
    // the toast and the notification alive; every other timeout hides the
    // toast after defaultTimeoutMs while the notification stays in the centre
    // until explicitly dismissed or closed by its sender.
    property var toastDeadline: ({}) // id -> epoch ms when the toast hides
    property var toastRemaining: ({})// id -> ms left while the toast is hovered
    property var toastHovered: ({})  // id -> true while hovering the toast
    // Sweep only runs while at least one toast has a pending deadline.
    property bool sweepArmed: false

    readonly property int count: root.order.length

    // Expiry is owned here, not by the server. Quickshell 0.3.2 does not track
    // notifications it hands to QML (trackedNotifications.rowCount() stays 0),
    // and consequently never expires them or emits `closed` — measured, not
    // assumed: a 2-second expire_timeout notification was still on the bus
    // ten seconds later. One sweep a second is enough for a toast and costs
    // nothing measurable; the alternative, a per-toast delegate holding a
    // Connections to `closed`, is both slower and provably dead on this build.
    // The timer is armed only while a toast deadline is pending, so an empty
    // notification set keeps a fully idle timer.
    readonly property int sweepIntervalMs: 1000
    readonly property int defaultTimeoutMs: 5000

    Timer {
        interval: root.sweepIntervalMs
        running: root.sweepArmed
        repeat: true
        onTriggered: root.sweep()
    }

    function toastTimeoutOf(entry) {
        var ms = entry && entry.expireTimeout !== undefined && entry.expireTimeout !== null
            ? Number(entry.expireTimeout) : -1;
        if (!isFinite(ms)) ms = -1;
        // The spec: 0 means persistent (never auto-dismiss), -1 means the
        // server picks. Toast popups never outlive defaultTimeoutMs.
        if (ms === 0) return 0;
        if (ms > 0) return Math.min(ms, root.defaultTimeoutMs);
        return root.defaultTimeoutMs;
    }

    /// Arm/clear the toast deadline and keep the sweep timer in sync with the
    /// set of live toast deadlines.
    function armToastDeadline(key, entry) {
        var timeout = root.toastTimeoutOf(entry);
        if (timeout > 0) {
            root.toastDeadline[key] = Date.now() + timeout;
            root.toastRemaining[key] = undefined;
            root.toastHovered[key] = false;
        } else {
            delete root.toastDeadline[key];
            delete root.toastRemaining[key];
            delete root.toastHovered[key];
        }
        root.refreshSweep();
    }

    function refreshSweep() {
        var armed = false;
        for (var key in root.toastDeadline) {
            if (root.toastDeadline[key] === undefined) continue;
            if (root.model && typeof root.model.hasToast === "function"
                    && !root.model.hasToast(key)) {
                // The queue trimmed this toast; a deadline on a hidden popup
                // would only keep the timer spinning.
                delete root.toastDeadline[key];
                delete root.toastRemaining[key];
                delete root.toastHovered[key];
                continue;
            }
            armed = true;
        }
        root.sweepArmed = armed;
    }

    function forgetToastState(key) {
        delete root.toastDeadline[key];
        delete root.toastRemaining[key];
        delete root.toastHovered[key];
    }

    function sweep() {
        var now = Date.now();
        var expired = [];
        for (var key in root.toastDeadline) {
            if (root.toastDeadline[key] !== undefined && now >= root.toastDeadline[key])
                expired.push(key);
        }
        for (var i = 0; i < expired.length; i++)
            root.expire(expired[i]);
        root.refreshSweep();
    }

    /// Expiry hides only the toast popup. The notification and its action
    /// buttons stay live in the centre until the user dismisses them or the
    /// sender closes them; this deliberately does NOT call entry.dismiss().
    function expire(id) {
        var key = String(id);
        if (root.model && typeof root.model.removeToast === "function")
            root.model.removeToast(key);
        root.forgetToastState(key);
        root.refreshSweep();
    }

    /// Hovering a toast pauses its auto-hide deadline; leaving resumes it from
    /// the remaining time.
    function setToastHovered(id, hovered) {
        var key = String(id);
        if (hovered) {
            var due = root.toastDeadline[key];
            if (due !== undefined) {
                root.toastRemaining[key] = Math.max(0, due - Date.now());
                delete root.toastDeadline[key];
            }
            root.toastHovered[key] = true;
        } else {
            if (root.toastHovered[key]) {
                var remaining = root.toastRemaining[key];
                if (remaining !== undefined)
                    root.toastDeadline[key] = Date.now() + Math.max(100, remaining);
                delete root.toastRemaining[key];
            }
            delete root.toastHovered[key];
        }
        root.refreshSweep();
    }

    function upsert(entry) {
        if (!entry) return;
        var key = String(entry.id);
        // A replacement (same id arrives again) updates in place and must not
        // be presented as a new notification.
        var isNew = root.seen[key] === undefined;
        root.seen[key] = true;
        root.live[key] = entry;
        if (!root.arrivedAt[key]) {
            var arrival = new Date();
            root.arrivedAt[key] = {
                ms: arrival.getTime(),
                label: arrival.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
            };
        }
        root.notes[key] = root.toNote(entry);
        if (isNew) root.order = root.order.concat([key]);
        root.publish();

        var note = root.notes[key];
        if (isNew) {
            // Presentation (sound + bounded toast) is gated on DND and privacy
            // inside NotificationModel.notifyArrival().
            var shown = root.model && typeof root.model.notifyArrival === "function"
                ? root.model.notifyArrival(note) : false;
            if (shown) root.armToastDeadline(key, entry);
        } else {
            var toastActive = root.model && typeof root.model.updateToast === "function"
                ? root.model.updateToast(note) : false;
            if (toastActive) root.armToastDeadline(key, entry);
        }
        root.refreshSweep();
    }

    function remove(id) {
        var key = String(id);
        var had = root.live[key] !== undefined || root.notes[key] !== undefined;
        if (root.model && typeof root.model.removeToast === "function")
            root.model.removeToast(key);
        root.forgetToastState(key);
        if (!had) {
            root.refreshSweep();
            return;
        }
        delete root.live[key];
        delete root.notes[key];
        delete root.arrivedAt[key];
        root.order = root.order.filter(function (k) { return k !== key; });
        root.refreshSweep();
        root.publish();
    }

    function find(id) {
        var key = String(id);
        return root.live[key] !== undefined ? root.live[key] : null;
    }

    function clearAll() {
        root.live = {};
        root.notes = {};
        root.arrivedAt = {};
        root.order = [];
        root.toastDeadline = {};
        root.toastRemaining = {};
        root.toastHovered = {};
        if (root.model && typeof root.model.clearToasts === "function")
            root.model.clearToasts();
        root.refreshSweep();
        root.publish();
    }

    NotificationSurfaces.NotificationToastOverlay {
        id: toastOverlay
        model: root.model
        bridge: root
    }

    // ── Arrivals ──
    Connections {
        target: server
        function onNotification(n) {
            if (n) n.tracked = true;
            root.upsert(n);
        }
    }

    // ── Translation ──

    /// Push the live set into NotificationModel, newest first.
    function publish() {
        if (!root.model) return;
        var out = [];
        for (var i = root.order.length - 1; i >= 0; i--) {
            var key = root.order[i];
            var entry = root.live[key];
            var note = root.notes[key] || (entry ? root.toNote(entry) : null);
            if (note) out.push(note);
        }
        root.model.replaceAll(out, root.dnd);
    }

    /// `NotificationUrgency::Enum` is Low=0, Normal=1, Critical=2 — it is not
    /// the spec's 0/1/2 numeric field, so it must be mapped explicitly.
    function urgencyOf(entry) {
        if (!entry || entry.urgency === undefined || entry.urgency === null) return "normal";
        if (entry.urgency === 2) return "critical";
        if (entry.urgency === 0) return "low";
        return "normal";
    }

    function toNote(entry) {
        var actions = [];
        if (entry.actions) {
            for (var i = 0; i < entry.actions.length; i++) {
                var a = entry.actions[i];
                // NotificationAction exposes `identifier`/`text`; the views
                // want `id`/`label`.
                actions.push({
                    id: String(a.identifier),
                    label: String(a.text || "")
                });
            }
        }
        var key = String(entry.id);
        var stamp = root.arrivedAt[key];
        return {
            id: key,
            server_id: key,
            app_name: entry.appName || "",
            app_icon: entry.appIcon || "",
            summary: entry.summary || "",
            body: entry.body || "",
            urgency: root.urgencyOf(entry),
            time: stamp ? stamp.ms : Date.now(),
            timestamp: stamp ? stamp.label : new Date().toLocaleTimeString(Qt.locale(), Locale.ShortFormat),
            actions: actions,
            dismissable: true,
            timeout: root.toastTimeoutOf(entry)
        };
    }

    // ── Commands ──
    // Dismiss tells the server first, so the sending application learns its
    // notification went away rather than being left waiting, and only then
    // drops it locally. Nothing comes back to confirm it (see the header), so
    // the local removal is not conditional on a `closed` signal.
    function dismiss(id) {
        var key = String(id);
        var entry = root.find(key);
        var note = root.notes[key] || (entry ? root.toNote(entry) : null);
        if (note && root.model && typeof root.model.pushHistory === "function")
            root.model.pushHistory(note);
        if (entry && typeof entry.dismiss === "function") entry.dismiss();
        root.remove(key);
    }

    function invoke(id, actionId) {
        var entry = root.find(id);
        if (!entry || !entry.actions) return false;
        for (var i = 0; i < entry.actions.length; i++) {
            var a = entry.actions[i];
            if (String(a.identifier) === String(actionId) && typeof a.invoke === "function") {
                a.invoke();
                return true;
            }
        }
        return false;
    }

    /// The spec's default action is always the identifier "default". Used by
    /// toast clicks and centre card clicks.
    function invokeDefault(id) {
        return root.invoke(id, "default");
    }

    function closeAll() {
        var ids = root.order.slice();
        for (var i = 0; i < ids.length; i++) {
            var key = ids[i];
            var entry = root.live[key];
            var note = root.notes[key] || (entry ? root.toNote(entry) : null);
            if (note && root.model && typeof root.model.pushHistory === "function")
                root.model.pushHistory(note);
            if (entry && typeof entry.dismiss === "function") entry.dismiss();
        }
        root.clearAll();
    }
}