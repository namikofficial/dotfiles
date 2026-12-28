import QtQml
import Quickshell
import "../theme" as Theme

// NoxSound — subtle Linear/macOS micro-sounds, enabled by default.
//
// Sound ids are freedesktop sound-theme names resolved by canberra. The
// enabled state lives on Tokens.soundEnabled so the Settings toggle controls
// every call site through one switch. Failures are non-fatal: a machine without
// a sound server simply stays quiet.

QtObject {
    id: root

    property bool enabled: Theme.Tokens.soundEnabled

    readonly property var soundIds: ({
        "shutter": "camera-shutter",
        "copy": "dialog-information",
        "notification": "message-new-instant",
        "complete": "complete",
        "timer": "bell",
        "build": "complete",
        "error": "dialog-error"
    })

    function play(name) {
        if (!root.enabled || !Theme.Tokens.soundEnabled) return false;
        var key = String(name || "");
        var id = root.soundIds[key] !== undefined ? root.soundIds[key] : key;
        if (id === "") return false;
        try {
            Quickshell.execDetached(["canberra-gtk-play", "-i", id]);
            return true;
        } catch (error) {
            return false;
        }
    }
}
