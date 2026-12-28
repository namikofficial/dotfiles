import QtQml

// SessionSecurityModel — fail-closed lock state for privacy-sensitive shell UI.
//
// Lock state is consumed from noxd snapshots (normally the session/lock
// provider). There is no QML subprocess probe or timer: while noxd is
// connecting, reconnecting, or has not yet delivered a lock record the model
// stays locked/redacted rather than guessing that the session is unlocked.
QtObject {
    id: root

    property var noxd: null
    property string connectionState: "connecting"

    // Hide private content until noxd confirms that the session is unlocked.
    property bool locked: true
    property bool privacyRedacted: true
    property bool stateAvailable: false

    function setConnectionState(state) {
        root.connectionState = state || "disconnected";
        if (root.connectionState !== "subscribed")
            root.resetFailClosed();
    }

    function resetFailClosed() {
        root.locked = true;
        root.privacyRedacted = true;
        root.stateAvailable = false;
    }

    function booleanValue(value) {
        if (typeof value === "boolean") return value;
        if (typeof value === "number") return value !== 0;
        if (typeof value === "string") {
            var lower = value.toLowerCase();
            if (lower === "yes" || lower === "true" || lower === "locked"
                    || lower === "active" || lower === "1")
                return true;
            if (lower === "no" || lower === "false" || lower === "unlocked"
                    || lower === "inactive" || lower === "0")
                return false;
        }
        if (value && typeof value === "object") {
            if (typeof value.locked === "boolean") return value.locked;
            if (typeof value.active === "boolean") return value.active;
            if (typeof value.held === "boolean") return value.held;
        }
        return undefined;
    }

    function firstValue(data, keys) {
        if (!data || typeof data !== "object") return undefined;
        for (var i = 0; i < keys.length; i++) {
            var value = data[keys[i]];
            if (value !== undefined && value !== null) return value;
        }
        return undefined;
    }

    function applyLockRecord(record) {
        if (!record || typeof record !== "object") return false;
        var source = record.session && typeof record.session === "object"
            ? record.session : record;
        var lockedValue = root.booleanValue(root.firstValue(source, [
            "locked", "session_locked", "session_lock_active", "lock_active",
            "is_locked", "screen_locked", "locked_hint", "lock_state",
            "session_lock_state"
        ]));
        if (lockedValue !== undefined) {
            root.locked = lockedValue;
            root.privacyRedacted = lockedValue;
            root.stateAvailable = true;
            return true;
        }
        var redacted = root.booleanValue(root.firstValue(source, ["privacy_redacted", "redacted"]));
        if (redacted !== undefined) {
            root.privacyRedacted = redacted;
            root.locked = redacted;
            root.stateAvailable = true;
            return true;
        }
        return false;
    }

    function applyNoxdSnapshot(provider, snapshot) {
        if (!snapshot || typeof snapshot !== "object") return false;
        if (provider !== "session" && provider !== "session_lock" && provider !== "lock"
                && provider !== "privacy" && provider !== "logind")
            return false;
        if (snapshot.status === "unavailable" || snapshot.status === "error") {
            root.resetFailClosed();
            return true;
        }
        var data = snapshot.data && typeof snapshot.data === "object" ? snapshot.data : null;
        if (!data) return false;
        return root.applyLockRecord(data);
    }
}
