pragma Singleton
import QtQml
import QtQuick
import Quickshell
import Quickshell.Io
import "../../theme" as Theme

// ShellMode — shared persisted switchboard for the W2.6 features that span
// the bar, island, settings, quick settings, media and dashboard surfaces.
//
// The shell's creation settings live in Config/Appearance; this singleton
// owns the W2.6 runtime state (bar layout, Flow State, shader, night-light,
// live Hyprland tuner values, battery conservation, Pomodoro) and applies the
// matching Hyprland changes live. Values persist under
// $XDG_STATE_HOME/noxflow/shell-w2.json so they survive shell restarts while
// the noxd settings schema is still growing; SettingsPanel also mirrors the
// keys noxd validates today (bar.mode, animation.speed).
QtObject {
    id: root

    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string stateHome: {
        var configured = Quickshell.env("XDG_STATE_HOME") || "";
        return configured !== "" ? configured : (root.home + "/.local/state");
    }
    readonly property string prefsPath: root.stateHome + "/noxflow/shell-w2.json"
    readonly property string dotfilesRoot: {
        var configured = Quickshell.env("NOXFLOW_DOTFILES_ROOT") || "";
        return configured !== "" ? configured : (root.home + "/Documents/code/dotfiles");
    }

    // ── Persisted state ──
    // Bar layout: "pills" (Top Floating Pills) | "edge" (Edge-to-Edge) |
    // "rail" (Caelestia Vertical Left Rail).
    property string barLayout: "pills"
    // Flow State (Super+Shift+F): Focus profile + DND + minimal dimmed bar +
    // optional Grayscale Focus shader + Island Pomodoro timer.
    property bool flowActive: false
    property bool flowPrevDnd: false
    property string flowPrevProfile: ""
    property string flowPrevShader: ""
    property bool flowShaderEnabled: true
    property int pomodoroMinutes: 25
    // Active full-screen GLSL shader: "" | "anti-flashbang" | "grayscale-focus" | "warm-reading"
    property string activeShader: ""
    property string previousShader: ""
    // hyprsunset night light + schedule.
    property bool nightLightEnabled: false
    property int nightLightTemperature: 4200
    property bool nightLightSchedule: false
    property int nightLightStartHour: 20
    property int nightLightEndHour: 7
    // 80% battery charge conservation.
    property bool batteryConservation: false
    // Live Hyprland tuner values.
    property bool tunerCustom: false
    property real hyprGapsIn: 6
    property real hyprGapsOut: 12
    property real hyprRounding: 14
    property real hyprBorderSize: 1
    property real hyprBlurSize: 4
    property real hyprBlurPasses: 2
    property int hyprBlurVariant: 1
    property bool hyprGlowEnabled: true
    property real hyprAnimationSpeed: 1.0
    property bool ready: false

    // Coalesces rapid slider movement into a single hyprctl burst.
    property var pendingHypr: ({})
    property Timer hyprDebounce: Timer {
        interval: 90
        repeat: false
        onTriggered: root.flushHypr()
    }
    property Timer scheduleTimer: Timer {
        interval: 60000
        repeat: true
        running: false
        onTriggered: root.evaluateNightSchedule()
    }
    property Timer restoreTimer: Timer {
        interval: 1600
        repeat: false
        onTriggered: root.applyPersistedRuntime()
    }

    property FileView prefsFile: FileView {
        path: root.prefsPath
        watchChanges: false
        printErrors: false
        onLoaded: root.loadPrefs()
        onLoadFailed: function(error) {
            // First run: no preferences file yet. Keep defaults.
            root.ready = true;
            root.restoreTimer.restart();
        }
    }

    Component.onCompleted: Qt.callLater(function() {
        if (root.nightLightSchedule) root.scheduleTimer.running = true;
    })

    // ── Persistence ──
    function loadPrefs() {
        try {
            var data = JSON.parse(root.prefsFile.text() || "{}");
            if (data && typeof data === "object" && !Array.isArray(data)) {
                if (data.barLayout !== undefined) root.barLayout = root.validBarLayout(String(data.barLayout));
                if (data.flowActive !== undefined) root.flowActive = !!data.flowActive;
                if (data.flowPrevDnd !== undefined) root.flowPrevDnd = !!data.flowPrevDnd;
                if (data.flowPrevProfile !== undefined) root.flowPrevProfile = String(data.flowPrevProfile);
                if (data.flowPrevShader !== undefined) root.flowPrevShader = String(data.flowPrevShader);
                if (data.flowShaderEnabled !== undefined) root.flowShaderEnabled = !!data.flowShaderEnabled;
                if (data.pomodoroMinutes !== undefined) root.pomodoroMinutes = root.clampInt(data.pomodoroMinutes, 0, 180);
                if (data.activeShader !== undefined) root.activeShader = root.validShader(String(data.activeShader));
                if (data.previousShader !== undefined) root.previousShader = String(data.previousShader);
                if (data.nightLightEnabled !== undefined) root.nightLightEnabled = !!data.nightLightEnabled;
                if (data.nightLightTemperature !== undefined) root.nightLightTemperature = root.clampInt(data.nightLightTemperature, 2500, 6500);
                if (data.nightLightSchedule !== undefined) root.nightLightSchedule = !!data.nightLightSchedule;
                if (data.nightLightStartHour !== undefined) root.nightLightStartHour = root.clampInt(data.nightLightStartHour, 0, 23);
                if (data.nightLightEndHour !== undefined) root.nightLightEndHour = root.clampInt(data.nightLightEndHour, 0, 23);
                if (data.batteryConservation !== undefined) root.batteryConservation = !!data.batteryConservation;
                if (data.tunerCustom !== undefined) root.tunerCustom = !!data.tunerCustom;
                if (data.hyprGapsIn !== undefined) root.hyprGapsIn = Number(data.hyprGapsIn);
                if (data.hyprGapsOut !== undefined) root.hyprGapsOut = Number(data.hyprGapsOut);
                if (data.hyprRounding !== undefined) root.hyprRounding = Number(data.hyprRounding);
                if (data.hyprBorderSize !== undefined) root.hyprBorderSize = Number(data.hyprBorderSize);
                if (data.hyprBlurSize !== undefined) root.hyprBlurSize = Number(data.hyprBlurSize);
                if (data.hyprBlurPasses !== undefined) root.hyprBlurPasses = Number(data.hyprBlurPasses);
                if (data.hyprBlurVariant !== undefined) root.hyprBlurVariant = root.clampInt(data.hyprBlurVariant, 0, 3);
                if (data.hyprGlowEnabled !== undefined) root.hyprGlowEnabled = !!data.hyprGlowEnabled;
                if (data.hyprAnimationSpeed !== undefined) root.hyprAnimationSpeed = root.clampFloat(data.hyprAnimationSpeed, 0.2, 2.0);
                if (root.nightLightSchedule) root.scheduleTimer.running = true;
            }
        } catch (error) {
            console.warn("shell-mode: ignoring invalid preferences file:", error);
        }
        root.ready = true;
        root.restoreTimer.restart();
    }

    function save() {
        var data = {
            barLayout: root.barLayout,
            flowActive: root.flowActive,
            flowPrevDnd: root.flowPrevDnd,
            flowPrevProfile: root.flowPrevProfile,
            flowPrevShader: root.flowPrevShader,
            flowShaderEnabled: root.flowShaderEnabled,
            pomodoroMinutes: root.pomodoroMinutes,
            activeShader: root.activeShader,
            previousShader: root.previousShader,
            nightLightEnabled: root.nightLightEnabled,
            nightLightTemperature: root.nightLightTemperature,
            nightLightSchedule: root.nightLightSchedule,
            nightLightStartHour: root.nightLightStartHour,
            nightLightEndHour: root.nightLightEndHour,
            batteryConservation: root.batteryConservation,
            tunerCustom: root.tunerCustom,
            hyprGapsIn: root.hyprGapsIn,
            hyprGapsOut: root.hyprGapsOut,
            hyprRounding: root.hyprRounding,
            hyprBorderSize: root.hyprBorderSize,
            hyprBlurSize: root.hyprBlurSize,
            hyprBlurPasses: root.hyprBlurPasses,
            hyprBlurVariant: root.hyprBlurVariant,
            hyprGlowEnabled: root.hyprGlowEnabled,
            hyprAnimationSpeed: root.hyprAnimationSpeed
        };
        try {
            root.prefsFile.setText(JSON.stringify(data, null, 2));
        } catch (error) {
            // Preference persistence is best-effort; the live state still applies.
        }
    }

    // ── Helpers ──
    function validBarLayout(value) {
        return ["pills", "edge", "rail"].indexOf(value) >= 0 ? value : "pills";
    }
    function validShader(value) {
        return ["", "anti-flashbang", "grayscale-focus", "warm-reading"].indexOf(value) >= 0 ? value : "";
    }
    function clampInt(value, min, max) {
        var n = Math.round(Number(value));
        if (!isFinite(n)) return min;
        return Math.max(min, Math.min(max, n));
    }
    function clampFloat(value, min, max) {
        var n = Number(value);
        if (!isFinite(n)) return min;
        return Math.max(min, Math.min(max, n));
    }
    function shaderPath(name) {
        var file = String(name || "") + ".glsl";
        return root.dotfilesRoot + "/hypr/shaders/" + file;
    }
    function applyShaderPath(path) {
        Quickshell.execDetached(["hyprctl", "keyword", "decoration:screen_shader", String(path || "")]);
    }

    // ── Bar layout ──
    function setBarLayout(value) {
        var next = root.validBarLayout(String(value || ""));
        if (root.barLayout === next) return;
        root.barLayout = next;
        root.save();
    }

    // ── Shaders ──
    function setShader(name) {
        var next = root.validShader(String(name || ""));
        if (root.activeShader === next) next = "";
        if (next === "") {
            root.activeShader = "";
            root.applyShaderPath(root.previousShader || "");
        } else {
            if (root.activeShader === "") root.previousShader = "";
            root.activeShader = next;
            root.applyShaderPath(root.shaderPath(next));
        }
        root.save();
    }
    function restoreShader(name) {
        var value = root.validShader(String(name || ""));
        root.activeShader = value;
        root.applyShaderPath(value === "" ? (root.previousShader || "") : root.shaderPath(value));
        root.save();
    }

    // ── Night light ──
    function applyNightLight() {
        if (root.nightLightEnabled) {
            Quickshell.execDetached(["sh", "-c",
                "command -v hyprsunset >/dev/null 2>&1 || exit 0; "
                + "if pgrep -x hyprsunset >/dev/null 2>&1; then "
                + "hyprctl hyprsunset temperature \"$1\" >/dev/null 2>&1 || true; "
                + "else hyprsunset -t \"$1\" >/dev/null 2>&1 & fi",
                "sh", String(root.nightLightTemperature)]);
        } else {
            Quickshell.execDetached(["sh", "-c",
                "hyprctl hyprsunset identity >/dev/null 2>&1 || true; "
                + "pkill -x hyprsunset >/dev/null 2>&1 || true"]);
        }
    }
    function setNightLight(enabled) {
        root.nightLightEnabled = !!enabled;
        root.applyNightLight();
        root.save();
    }
    function setNightLightTemperature(value) {
        root.nightLightTemperature = root.clampInt(value, 2500, 6500);
        if (root.nightLightEnabled) root.applyNightLight();
        root.save();
    }
    function setNightLightSchedule(enabled) {
        root.nightLightSchedule = !!enabled;
        root.scheduleTimer.running = root.nightLightSchedule;
        if (root.nightLightSchedule) root.evaluateNightSchedule();
        root.save();
    }
    function inNightWindow(hour) {
        var start = root.nightLightStartHour;
        var end = root.nightLightEndHour;
        if (start === end) return false;
        if (start < end) return hour >= start && hour < end;
        return hour >= start || hour < end;
    }
    function evaluateNightSchedule() {
        if (!root.nightLightSchedule) return;
        var shouldBeOn = root.inNightWindow(new Date().getHours());
        if (shouldBeOn !== root.nightLightEnabled) {
            root.nightLightEnabled = shouldBeOn;
            root.applyNightLight();
            root.save();
        }
    }

    // ── Battery conservation ──
    function setBatteryConservation(enabled) {
        root.batteryConservation = !!enabled;
        var target = root.batteryConservation ? "80" : "100";
        Quickshell.execDetached(["sh", "-c",
            "for f in /sys/class/power_supply/BAT*/charge_control_end_threshold; do "
            + "[ -e \"$f\" ] || continue; "
            + "if [ -w \"$f\" ]; then printf '%s\\n' \"$1\" > \"$f\" 2>/dev/null || true; fi; done",
            "sh", target]);
        root.save();
    }

    // ── Live Hyprland tuner ──
    function queueHypr(keyword, value) {
        var next = {};
        for (var key in root.pendingHypr) next[key] = root.pendingHypr[key];
        next[keyword] = String(value);
        root.pendingHypr = next;
        root.hyprDebounce.restart();
    }
    function flushHypr() {
        var pending = root.pendingHypr;
        root.pendingHypr = ({});
        for (var keyword in pending) {
            Quickshell.execDetached(["hyprctl", "keyword", String(keyword), String(pending[keyword])]);
        }
    }
    function applyHyprNow(keyword, value) {
        Quickshell.execDetached(["hyprctl", "keyword", String(keyword), String(value)]);
    }
    function applyAnimationSpeedEval(speed) {
        var s = Math.round((Number(speed) || 1) * 10) / 10;
        if (s <= 0) {
            Quickshell.execDetached(["hyprctl", "keyword", "animations:enabled", "false"]);
            return;
        }
        Quickshell.execDetached(["hyprctl", "keyword", "animations:enabled", "true"]);
        var leaves = [
            'hl.animation({ leaf = "windows", enabled = true, speed = ' + Math.round(8 * s) + ', spring = "windowIn" })',
            'hl.animation({ leaf = "windowsIn", enabled = true, speed = ' + Math.round(8 * s) + ', spring = "windowIn", style = "popin 84%" })',
            'hl.animation({ leaf = "windowsOut", enabled = true, speed = ' + Math.round(6 * s) + ', bezier = "windowOut", style = "popin 94%" })',
            'hl.animation({ leaf = "windowsMove", enabled = true, speed = ' + Math.round(8 * s) + ', spring = "windowMove" })',
            'hl.animation({ leaf = "layers", enabled = true, speed = ' + Math.round(9 * s) + ', spring = "layerIn", style = "popin 82%" })',
            'hl.animation({ leaf = "workspaces", enabled = true, speed = ' + Math.round(9 * s) + ', spring = "workspaceFlow", style = "slidefade 30%" })',
            'hl.animation({ leaf = "workspacesIn", enabled = true, speed = ' + Math.round(9 * s) + ', spring = "workspaceFlow", style = "slidefade 30%" })',
            'hl.animation({ leaf = "workspacesOut", enabled = true, speed = ' + Math.round(6 * s) + ', spring = "workspaceExit", style = "slidefade 30%" })',
            'hl.animation({ leaf = "fade", enabled = true, speed = ' + Math.round(6 * s) + ', bezier = "ui" })',
            'hl.animation({ leaf = "border", enabled = true, speed = ' + Math.round(14 * s) + ', bezier = "ui" })',
            'hl.animation({ leaf = "glowangle", enabled = true, speed = ' + Math.round(12 * s) + ', spring = "workspaceFlow" })'
        ];
        Quickshell.execDetached(["hyprctl", "eval", leaves.join("; ")]);
    }
    function tunerSnapshot() {
        return {
            gaps_in: root.hyprGapsIn,
            gaps_out: root.hyprGapsOut,
            rounding: root.hyprRounding,
            border_size: root.hyprBorderSize,
            blur_size: root.hyprBlurSize,
            blur_passes: root.hyprBlurPasses,
            blur_variant: root.hyprBlurVariant,
            glow_enabled: root.hyprGlowEnabled,
            animation_speed: root.hyprAnimationSpeed
        };
    }
    function markTunerCustom() {
        root.tunerCustom = true;
        root.save();
    }
    function setGapsIn(value) {
        root.hyprGapsIn = root.clampInt(value, 0, 40);
        root.queueHypr("general:gaps_in", Math.round(root.hyprGapsIn));
        root.markTunerCustom();
    }
    function setGapsOut(value) {
        root.hyprGapsOut = root.clampInt(value, 0, 80);
        root.queueHypr("general:gaps_out", Math.round(root.hyprGapsOut));
        root.markTunerCustom();
    }
    function setRounding(value) {
        root.hyprRounding = root.clampInt(value, 0, 40);
        root.queueHypr("decoration:rounding", Math.round(root.hyprRounding));
        root.markTunerCustom();
    }
    function setBorderSize(value) {
        root.hyprBorderSize = root.clampInt(value, 0, 8);
        root.queueHypr("decoration:border_size", Math.round(root.hyprBorderSize));
        root.markTunerCustom();
    }
    function setBlurSize(value) {
        root.hyprBlurSize = root.clampInt(value, 0, 16);
        root.queueHypr("decoration:blur:size", Math.round(root.hyprBlurSize));
        root.markTunerCustom();
    }
    function setBlurPasses(value) {
        root.hyprBlurPasses = root.clampInt(value, 0, 6);
        root.queueHypr("decoration:blur:passes", Math.round(root.hyprBlurPasses));
        root.markTunerCustom();
    }
    function setBlurVariant(value) {
        root.hyprBlurVariant = root.clampInt(value, 0, 3);
        root.queueHypr("decoration:blur:variant", Math.round(root.hyprBlurVariant));
        root.markTunerCustom();
    }
    function setGlowEnabled(enabled) {
        root.hyprGlowEnabled = !!enabled;
        root.applyHyprNow("decoration:glow:enabled", root.hyprGlowEnabled ? "true" : "false");
        root.markTunerCustom();
    }
    function setAnimationSpeed(value) {
        var n = Math.round(root.clampFloat(value, 0.2, 2.0) * 100) / 100;
        root.hyprAnimationSpeed = n;
        root.applyAnimationSpeedEval(n);
        root.markTunerCustom();
    }
    function applyAllTuner() {
        root.applyHyprNow("general:gaps_in", Math.round(root.hyprGapsIn));
        root.applyHyprNow("general:gaps_out", Math.round(root.hyprGapsOut));
        root.applyHyprNow("decoration:rounding", Math.round(root.hyprRounding));
        root.applyHyprNow("decoration:border_size", Math.round(root.hyprBorderSize));
        root.applyHyprNow("decoration:blur:size", Math.round(root.hyprBlurSize));
        root.applyHyprNow("decoration:blur:passes", Math.round(root.hyprBlurPasses));
        root.applyHyprNow("decoration:blur:variant", Math.round(root.hyprBlurVariant));
        root.applyHyprNow("decoration:glow:enabled", root.hyprGlowEnabled ? "true" : "false");
        root.applyAnimationSpeedEval(root.hyprAnimationSpeed);
    }
    function applyPersistedRuntime() {
        if (root.activeShader !== "") root.applyShaderPath(root.shaderPath(root.activeShader));
        if (root.tunerCustom) root.applyAllTuner();
        if (root.nightLightEnabled) root.applyNightLight();
    }

    // ── Flow State ──
    function setFlowActive(value) {
        var next = !!value;
        if (root.flowActive === next) return;
        root.flowActive = next;
        root.save();
    }
    function toggleFlow() {
        root.setFlowActive(!root.flowActive);
    }
    function setFlowShaderEnabled(value) {
        root.flowShaderEnabled = !!value;
        root.save();
    }
    function setPomodoroMinutes(value) {
        root.pomodoroMinutes = root.clampInt(value, 0, 180);
        root.save();
    }
}
