// LockScreen — native Quickshell PAM lockscreen (replaces hyprlock).
//
// WlSessionLock acquires the compositor session lock and creates one
// WlSessionLockSurface per output; every surface renders LockSurface.qml.
// Authentication runs through Quickshell.Services.Pam (config "login") and
// unlocks the session only on PamResult.Success. The lockscreen also carries
// the live cava spectrum, weather/calendar/battery/caps-lock state and
// media-aware idle inhibition: while media is playing the shell holds a
// systemd-logind idle inhibitor so hypridle cannot blank the display mid-track.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import "../../theme" as Theme
import "../../components" as Components

Item {
    id: root

    // Optional models supplied by shell.qml; each widget has a self-contained
    // fallback (state cache, sysfs, playerctl) so the lockscreen works even
    // before the shell wires every model.
    property var noxd: null
    property var mediaModel: null
    property var weatherModel: null
    property var powerModel: null
    property var calendarModel: null
    // Additional surfaces wired by shell.qml's configureExternalSurface.
    property var media: null
    property var audio: null
    property var cava: null
    property var sessionSecurity: null
    property var coordinator: null
    property var screen: null
    property bool surfaceOpen: false
    visible: root.surfaceOpen
    readonly property var activeMedia: root.mediaModel ? root.mediaModel : root.media

    // ── Session lock ──
    WlSessionLock {
        id: sessionLock
        locked: false

        onLockedChanged: {
            if (locked) {
                root.surfaceOpen = true;
                root.startLockSession();
            } else {
                root.stopLockSession();
            }
        }

        surface: Component {
            WlSessionLockSurface {
                id: lockSurface
                color: Theme.Tokens.surfaceSurfaceCanvas

                LockSurface {
                    anchors.fill: parent
                    lockScreen: root
                    screenInfo: lockSurface.screen
                }
            }
        }
    }

    property alias locked: sessionLock.locked
    readonly property bool secure: sessionLock.secure
    property bool authenticated: false
    property bool busy: false
    property string errorText: ""
    property int failedAttempts: 0
    // Incremented on failure so every surface clears its password field; the
    // token bump also triggers the spring-shake animation in LockSurface.
    property int clearInputToken: 0
    property int shakeToken: 0
    property string pendingPassword: ""

    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string stateDir: {
        var state = Quickshell.env("XDG_STATE_HOME") || "";
        if (state === "") state = root.homeDir + "/.local/state";
        return state + "/noxflow";
    }
    readonly property string wallpaperPath: "file://" + root.homeDir + "/.cache/lock-wallpaper"

    // ── Clock / date ──
    property date now: new Date()
    property Timer clockTimer: Timer {
        interval: 1000
        repeat: true
        running: root.locked
        onTriggered: {
            root.now = new Date();
            root.tickSecondCounter++;
            if (root.tickSecondCounter % 30 === 0) root.refreshNextEvent();
        }
    }
    property int tickSecondCounter: 0

    // ── PAM ──
    PamContext {
        id: pam
        config: "login"
        user: Quickshell.env("USER") || ""

        onResponseRequiredChanged: {
            if (responseRequired && root.pendingPassword !== "") {
                var pw = root.pendingPassword;
                root.pendingPassword = "";
                pam.respond(pw);
            }
        }
        onCompleted: function(result) {
            if (result === PamResult.Success) {
                root.finishUnlock();
                return;
            }
            root.busy = false;
            root.pendingPassword = "";
            root.failedAttempts++;
            root.errorText = result === PamResult.MaxTries
                ? "Too many attempts · try again"
                : "Incorrect password";
            root.shakeToken++;
            root.clearInputToken++;
            // PAM conversation ended; arm a fresh one for the next attempt.
            Qt.callLater(function() {
                if (root.locked && !pam.active) root.startPam();
            });
        }
        onError: function(error) {
            root.busy = false;
            root.pendingPassword = "";
            root.errorText = "PAM error: " + PamError.toString(error);
            root.shakeToken++;
            root.clearInputToken++;
            Qt.callLater(function() {
                if (root.locked && !pam.active) root.startPam();
            });
        }
    }

    function startPam() {
        if (!root.locked) return;
        if (!pam.active) {
            if (!pam.start()) {
                root.errorText = "PAM could not start";
                return;
            }
        }
        // If the prompt is already waiting, a queued password can go out now.
        if (pam.responseRequired && root.pendingPassword !== "") {
            var pw = root.pendingPassword;
            root.pendingPassword = "";
            pam.respond(pw);
        }
    }

    function submitPassword(password) {
        if (!root.locked || root.busy) return;
        var value = String(password || "");
        if (value === "") return;
        root.errorText = "";
        root.busy = true;
        if (!pam.active) {
            // PAM may not have emitted its first prompt yet. Hold the value
            // until responseRequired arrives.
            root.pendingPassword = value;
            if (!pam.start()) {
                root.busy = false;
                root.pendingPassword = "";
                root.errorText = "PAM could not start";
            }
            return;
        }
        if (pam.responseRequired) {
            pam.respond(value);
        } else {
            root.pendingPassword = value;
            Qt.callLater(function() {
                if (root.pendingPassword !== "" && pam.responseRequired && pam.active) {
                    var queued = root.pendingPassword;
                    root.pendingPassword = "";
                    pam.respond(queued);
                }
            });
        }
    }

    function finishUnlock() {
        root.authenticated = true;
        root.busy = false;
        root.pendingPassword = "";
        root.errorText = "";
        root.stopLockSession();
        if (pam.active) pam.abort();
        sessionLock.unlock();
        sessionLock.locked = false;
        root.surfaceOpen = false;
    }

    function lock() {
        root.surfaceOpen = true;
        if (!root.locked) root.locked = true;
    }
    function unlock() {
        if (!root.authenticated) return;
        root.finishUnlock();
    }
    // Shell modal surface contract (open/close/toggle/visible).
    function open() {
        root.authenticated = false;
        root.errorText = "";
        root.surfaceOpen = true;
        if (!root.locked) root.locked = true;
    }
    function close() {
        // A locked session must never be dismissible by an IPC/escape close.
        if (root.locked && !root.authenticated) return;
        if (root.authenticated) {
            root.finishUnlock();
            return;
        }
        root.surfaceOpen = false;
    }
    function toggle() {
        if (root.surfaceOpen) root.close();
        else root.open();
    }

    function startLockSession() {
        root.authenticated = false;
        root.busy = false;
        root.errorText = "";
        root.failedAttempts = 0;
        root.pendingPassword = "";
        root.now = new Date();
        root.refreshNextEvent();
        root.startPam();
        root.startCava();
        root.probeBattery();
        root.probeCapsLock();
        root.probePlayerctl();
        if (!root.activeMedia && root.playerctlAvailable) root.playerctlTimer.start();
        Qt.callLater(root.syncIdleInhibitor);
    }

    function stopLockSession() {
        if (pam.active) pam.abort();
        root.busy = false;
        root.pendingPassword = "";
        root.stopCava();
        if (idleInhibitor.running) idleInhibitor.running = false;
        root.idleInhibited = false;
        root.playerctlTimer.stop();
        root.surfaceOpen = false;
    }

    // ── Cava spectrum ──
    property var spectrum: []
    property bool spectrumAvailable: true

    function cavaCommand() {
        return ["sh", "-c",
            'conf="${XDG_RUNTIME_DIR:-/tmp}/noxflow-lock-cava.conf"; '
            + 'printf "[general]\\nframerate = 30\\nbars = 32\\n[output]\\nmethod = raw\\n'
            + 'raw_target = /dev/stdout\\ndata_format = ascii\\nascii_max_range = 100\\n'
            + 'bar_delimiter = 59\\nframe_delimiter = 10\\n" > "$conf" || exit 1; '
            + 'exec cava -p "$conf"'];
    }

    function startCava() {
        root.spectrum = [];
        root.spectrumAvailable = true;
        cavaProcess.command = root.cavaCommand();
        cavaProcess.running = true;
    }
    function stopCava() {
        if (cavaProcess.running) cavaProcess.running = false;
    }
    function parseCavaLine(line) {
        if (!line) return;
        var parts = String(line).split(";");
        if (parts.length < 2) return;
        var values = [];
        for (var i = 0; i < parts.length && i < 32; i++) {
            var n = Number(parts[i]);
            if (!isFinite(n)) n = 0;
            values.push(Math.max(0, Math.min(1, n / 100)));
        }
        root.spectrum = values;
    }

    Process {
        id: cavaProcess
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(data) { root.parseCavaLine(data); }
        }
        onExited: function(exitCode) {
            if (exitCode !== 0) root.spectrumAvailable = false;
        }
    }

    // ── Weather (fallback cache when no model is wired) ──
    property string localWeatherTemp: ""
    property string localWeatherCondition: ""

    readonly property string weatherTemp: root.weatherModel && root.weatherModel.available
        ? Math.round(Number(root.weatherModel.temperature) || 0) + "°"
        : root.localWeatherTemp
    readonly property string weatherCondition: root.weatherModel && root.weatherModel.available
        ? String(root.weatherModel.condition || "")
        : root.localWeatherCondition
    function weatherGlyph(condition) {
        var c = String(condition || "").toLowerCase();
        if (c.indexOf("thunder") >= 0 || c.indexOf("storm") >= 0) return "\uF0E7";
        if (c.indexOf("snow") >= 0 || c.indexOf("sleet") >= 0 || c.indexOf("blizzard") >= 0) return "\uF2DC";
        if (c.indexOf("rain") >= 0 || c.indexOf("drizzle") >= 0 || c.indexOf("shower") >= 0) return "\uF043";
        if (c.indexOf("cloud") >= 0 || c.indexOf("overcast") >= 0 || c.indexOf("mist") >= 0
            || c.indexOf("fog") >= 0 || c.indexOf("haze") >= 0) return "\uF0C2";
        return "\uF185";
    }

    property FileView weatherCache: FileView {
        id: weatherCache
        path: root.stateDir + "/weather.json"
        watchChanges: true
        printErrors: false
        onLoaded: root.parseWeatherCache()
        onLoadFailed: function(error) { /* no cache yet */ }
    }
    function parseWeatherCache() {
        try {
            var payload = JSON.parse(weatherCache.text() || "{}");
            // WeatherModel wraps the wttr.in payload with fetchedAt; accept a
            // bare payload too for older caches.
            var data = payload && payload.data && typeof payload.fetchedAt === "number"
                ? payload.data : payload;
            var current = data.current_condition && data.current_condition[0];
            if (!current) return;
            root.localWeatherTemp = Math.round(Number(current.temp_C) || 0) + "°";
            root.localWeatherCondition = current.weatherDesc && current.weatherDesc[0]
                ? String(current.weatherDesc[0].value || "")
                : "";
        } catch (e) { /* ignore malformed cache */ }
    }

    // ── Calendar ──
    property var localEvents: []
    property string nextEvent: ""

    property FileView calendarCache: FileView {
        id: calendarCache
        path: root.stateDir + "/calendar.json"
        watchChanges: true
        printErrors: false
        onLoaded: root.parseCalendarCache()
        onLoadFailed: function(error) { /* no cache yet */ }
    }
    function parseCalendarCache() {
        try {
            var data = JSON.parse(calendarCache.text() || "{}");
            root.localEvents = Array.isArray(data.events) ? data.events : [];
            root.refreshNextEvent();
        } catch (e) { /* ignore malformed cache */ }
    }
    function refreshNextEvent() {
        var events = root.calendarModel && Array.isArray(root.calendarModel.events)
            ? root.calendarModel.events
            : root.localEvents;
        var d = root.now;
        var today = d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0")
            + "-" + String(d.getDate()).padStart(2, "0");
        var hhmm = String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0");
        var candidates = [];
        for (var i = 0; i < events.length; i++) {
            var ev = events[i];
            if (!ev || ev.date !== today) continue;
            var time = String(ev.time || "");
            if (time !== "" && time < hhmm) continue;
            candidates.push(ev);
        }
        candidates.sort(function(a, b) {
            return String(a.time || "").localeCompare(String(b.time || ""));
        });
        if (candidates.length === 0) {
            root.nextEvent = "";
            return;
        }
        var next = candidates[0];
        var label = String(next.title || "Event");
        if (next.time) label = String(next.time) + " · " + label;
        root.nextEvent = label;
    }

    // ── Battery ──
    property int localBatteryPercent: -1
    property string localBatteryStatus: ""
    readonly property bool modelBatteryValid: !!root.powerModel
        && root.powerModel.percentage !== null && root.powerModel.percentage !== undefined
        && Number.isFinite(Number(root.powerModel.percentage))
        && Number(root.powerModel.percentage) >= 0
    readonly property int modelBatteryPercent: root.modelBatteryValid
        ? Math.round(Number(root.powerModel.percentage)) : -1
    readonly property int batteryPercent: root.modelBatteryPercent >= 0
        ? root.modelBatteryPercent : root.localBatteryPercent
    readonly property string batteryStatus: root.powerModel && root.powerModel.chargingState
        && root.powerModel.chargingState !== "unknown"
        ? String(root.powerModel.chargingState)
        : root.localBatteryStatus
    readonly property bool batteryAvailable: root.batteryPercent >= 0
    readonly property bool batteryCharging: String(root.batteryStatus).toLowerCase() === "charging"
    readonly property string batteryGlyph: {
        var pct = root.batteryPercent;
        var glyph = pct >= 85 ? "\uF240"
            : pct >= 60 ? "\uF241"
            : pct >= 35 ? "\uF242"
            : pct >= 15 ? "\uF243" : "\uF244";
        return root.batteryCharging ? glyph + " \uF0E7" : glyph;
    }

    property Timer batteryTimer: Timer {
        interval: 30000
        repeat: true
        running: root.locked
        onTriggered: root.probeBattery()
    }
    property Components.Command batteryProbe: Components.Command {
        label: "Battery state"
        onExited: function(code) {
            if (code !== 0) return;
            var lines = root.batteryProbe.output.trim().split("\n");
            if (lines.length === 0 || lines[0] === "") return;
            var pct = parseInt(lines[0], 10);
            if (!isNaN(pct)) root.localBatteryPercent = Math.max(0, Math.min(100, pct));
            root.localBatteryStatus = lines.length > 1 ? lines[1].trim() : "";
        }
    }
    function probeBattery() {
        if (root.modelBatteryValid) return;
        if (batteryProbe.running) return;
        batteryProbe.run(["sh", "-c",
            'for d in /sys/class/power_supply/BAT*; do '
            + '[ -r "$d/capacity" ] || continue; cat "$d/capacity"; '
            + '[ -r "$d/status" ] && cat "$d/status"; exit 0; done; exit 0']);
    }

    // ── Caps Lock (Hyprland device state) ──
    property bool capsLock: false
    property Timer capsTimer: Timer {
        interval: 1200
        repeat: true
        running: root.locked
        onTriggered: root.probeCapsLock()
    }
    property Components.Command capsProbe: Components.Command {
        label: "Keyboard state"
        onExited: function(code) {
            if (code !== 0) return;
            try {
                var data = JSON.parse(root.capsProbe.output || "{}");
                var keyboards = data.keyboards || [];
                var on = false;
                for (var i = 0; i < keyboards.length; i++) {
                    if (keyboards[i] && keyboards[i].capsLock === true) { on = true; break; }
                }
                root.capsLock = on;
            } catch (e) { /* keep previous state */ }
        }
    }
    function probeCapsLock() {
        if (capsProbe.running) return;
        capsProbe.run(["hyprctl", "-j", "devices"]);
    }

    // ── Media + media-aware idle inhibition ──
    property bool playerctlAvailable: true
    property bool playerctlPlaying: false
    property string playerctlTitle: ""
    property string playerctlArtist: ""

    readonly property bool mediaPlaying: {
        if (root.activeMedia) return String(root.activeMedia.playbackStatus || "") === "playing";
        return root.playerctlPlaying;
    }
    readonly property string mediaTitle: {
        if (root.activeMedia) {
            var title = String(root.activeMedia.title || "");
            var artists = Array.isArray(root.activeMedia.artists) ? root.activeMedia.artists.join(", ") : "";
            if (title === "") return "";
            return artists !== "" ? title + " — " + artists : title;
        }
        return root.playerctlTitle !== ""
            ? root.playerctlTitle + (root.playerctlArtist !== "" ? " — " + root.playerctlArtist : "")
            : "";
    }
    readonly property bool idleInhibited: idleInhibitor.running
    onMediaPlayingChanged: root.syncIdleInhibitor()

    property Timer playerctlTimer: Timer {
        interval: 2000
        repeat: true
        running: false
        onTriggered: root.probePlayerctl()
    }
    property Components.Command playerctlProbe: Components.Command {
        label: "Media state"
        onExited: function(code) {
            if (code !== 0) {
                // No player (or playerctl missing): stop polling for this lock.
                root.playerctlAvailable = false;
                root.playerctlPlaying = false;
                root.playerctlTitle = "";
                root.playerctlArtist = "";
                root.playerctlTimer.stop();
                root.syncIdleInhibitor();
                return;
            }
            var line = root.playerctlProbe.output.trim().split("\n")[0] || "";
            var parts = line.split("\t");
            root.playerctlPlaying = String(parts[0] || "") === "Playing";
            root.playerctlTitle = String(parts[1] || "");
            root.playerctlArtist = String(parts[2] || "");
            root.syncIdleInhibitor();
        }
    }
    function probePlayerctl() {
        if (root.activeMedia) return;
        if (!root.playerctlAvailable) return;
        if (playerctlProbe.running) return;
        playerctlProbe.run(["playerctl", "metadata", "--format",
            "{{status}}\t{{title}}\t{{artist}}"]);
    }

    Process {
        id: idleInhibitor
        running: false
        command: ["systemd-inhibit", "--what=idle:sleep", "--who=NoxFlow Lock",
            "--why=Media playback while locked", "sleep", "infinity"]
    }
    function syncIdleInhibitor() {
        var want = root.locked && root.mediaPlaying;
        if (want && !idleInhibitor.running) idleInhibitor.running = true;
        else if (!want && idleInhibitor.running) idleInhibitor.running = false;
    }

    Component.onCompleted: {
        // Prime the cached data even before the first lock so the first frame
        // is already populated.
        parseWeatherCache();
        parseCalendarCache();
    }
}
