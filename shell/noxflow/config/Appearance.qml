// Appearance.qml — the single place that applies a settings map to Tokens.
//
// Both the Settings panel (after hydration) and shell.qml (at boot, so a
// theme survives a restart) call this. Previously the panel owned the mapping,
// so a persisted theme only appeared once the panel had been opened.

pragma Singleton
import QtQml
import Quickshell
import Quickshell.Io
import "../theme" as Theme

QtObject {
    id: root

    // Shell-local appearance preferences that noxd's current setting schema
    // does not carry yet (glass mode, Matugen mode/variant, palette lock,
    // soundscape). Persisted as JSON under the state directory so they survive
    // shell restarts without sending keys the daemon would reject.
    readonly property string prefsPath: {
        var stateHome = Quickshell.env("XDG_STATE_HOME") || ""
        if (stateHome === "") stateHome = (Quickshell.env("HOME") || "") + "/.local/state"
        return stateHome + "/noxflow/shell-appearance.json"
    }
    property var prefs: ({})
    property FileView prefsFile: FileView {
        path: root.prefsPath
        watchChanges: false
        printErrors: false
        onLoaded: root.loadPrefs()
        onLoadFailed: function(error) { /* first run: no prefs file yet */ }
    }

    /// Shell-local appearance keys live in the prefs file written by
    /// savePreference. The daemon schema also carries defaults for these keys,
    /// so daemon hydration must not overwrite a local choice (or the Tokens
    /// default, frosted) with the daemon's default.
    function isLocalPreferenceKey(key) {
        return key === "appearance.glass_mode"
            || key === "appearance.theme_mode"
            || key === "appearance.theme_variant"
            || key === "appearance.locked_palette"
            || key === "shell.sound_enabled";
    }

    function valueFor(map, key) {
        if (!isLocalPreferenceKey(key)) return map[key];
        return root.prefs && root.prefs[key] !== undefined ? root.prefs[key] : undefined;
    }

    function loadPrefs() {
        try {
            var data = JSON.parse(root.prefsFile.text() || "{}");
            if (data && typeof data === "object" && !Array.isArray(data)) {
                root.prefs = data;
                root.applyFromMap(data);
            }
        } catch (error) {
            console.warn("appearance: ignoring invalid preferences file:", error);
        }
    }

    /// Persist a local preference and apply it immediately.
    function savePreference(key, value) {
        var next = {};
        for (var k in root.prefs) next[k] = root.prefs[k];
        next[key] = value;
        root.prefs = next;
        var map = {};
        map[key] = value;
        root.applyFromMap(map);
        root.prefsFile.setText(JSON.stringify(next, null, 2));
    }

    /// Apply every appearance key present in `map` to the live tokens.
    /// Returns the list of keys that were actually applied.
    function applyFromMap(map) {
        var applied = [];
        if (!map) return applied;

        // Lock the palette before the profile is considered, so a prefs file
        // carrying both a lock and a profile cannot clobber the wallpaper
        // palette while still allowing an explicit unlock.
        var lockedValue = root.valueFor(map, "appearance.locked_palette");
        if (lockedValue !== undefined) {
            var locked = !!lockedValue;
            if (Theme.Tokens.lockedPalette !== locked || !Theme.Tokens.paletteLockOverride) {
                Theme.Tokens.setLockedPalette(locked);
                applied.push("appearance.locked_palette");
            }
        }
        var glassValue = root.valueFor(map, "appearance.glass_mode");
        if (glassValue !== undefined) {
            var glass = String(glassValue);
            if (Theme.Tokens.glassMode !== glass) {
                Theme.Tokens.setGlassMode(glass);
                applied.push("appearance.glass_mode");
            }
        }
        var modeValue = root.valueFor(map, "appearance.theme_mode");
        if (modeValue !== undefined) {
            var mode = String(modeValue);
            if (Theme.Tokens.appearanceMode !== mode) {
                Theme.Tokens.setAppearanceMode(mode);
                applied.push("appearance.theme_mode");
            }
        }
        var variantValue = root.valueFor(map, "appearance.theme_variant");
        if (variantValue !== undefined) {
            var variant = String(variantValue);
            if (Theme.Tokens.appearanceVariant !== variant) {
                Theme.Tokens.setAppearanceVariant(variant);
                applied.push("appearance.theme_variant");
            }
        }
        var soundValue = root.valueFor(map, "shell.sound_enabled");
        if (soundValue !== undefined) {
            var sound = !!soundValue;
            if (Theme.Tokens.soundEnabled !== sound) {
                Theme.Tokens.setSoundEnabled(sound);
                applied.push("shell.sound_enabled");
            }
        }
        if (map["appearance.profile"] !== undefined) {
            var profile = String(map["appearance.profile"]);
            // Reconnect/Settings hydration must never replace a locked
            // wallpaper-derived palette.
            if (!(Theme.Tokens.runtimeThemeActive && Theme.Tokens.lockedPalette)) {
                if (Theme.Tokens.currentProfile !== profile) {
                    if (Theme.Tokens.applyProfile(profile) !== false)
                        applied.push("appearance.profile");
                }
            }
        }
        if (map["appearance.density"] !== undefined) {
            var density = String(map["appearance.density"]);
            if (Theme.Tokens.activeDensity !== density) {
                Theme.Tokens.activeDensity = density;
                applied.push("appearance.density");
            }
        }
        if (map["shell.reduced_motion"] !== undefined) {
            var reduced = !!map["shell.reduced_motion"];
            if (Theme.Tokens.reducedMotion !== reduced) {
                Theme.Tokens.reducedMotion = reduced;
                applied.push("shell.reduced_motion");
            }
        }
        if (map["appearance.radius"] !== undefined) {
            var radius = Number(map["appearance.radius"]);
            if (!isNaN(radius)) {
                Theme.Tokens.applyRadius(radius);
                applied.push("appearance.radius");
            }
        }
        return applied;
    }

    /// Current live values, used as the revert baseline when a daemon write is
    /// rejected.
    function currentValue(key) {
        switch (key) {
            case "appearance.profile": return String(Theme.Tokens.currentProfile);
            case "appearance.density": return String(Theme.Tokens.activeDensity);
            case "shell.reduced_motion": return !!Theme.Tokens.reducedMotion;
            case "appearance.radius": return Number(Theme.Tokens.appearanceRadius);
            case "appearance.glass_mode": return String(Theme.Tokens.glassMode);
            case "appearance.theme_mode": return String(Theme.Tokens.appearanceMode);
            case "appearance.theme_variant": return String(Theme.Tokens.appearanceVariant);
            case "appearance.locked_palette": return !!Theme.Tokens.lockedPalette;
            case "shell.sound_enabled": return !!Theme.Tokens.soundEnabled;
            default: return undefined;
        }
    }

    /// Restore a previously captured value after a rejected write.
    function revert(key, value) {
        switch (key) {
            case "appearance.profile":
                if (Theme.Tokens.currentProfile !== value) Theme.Tokens.applyProfile(String(value));
                break;
            case "appearance.density":
                if (Theme.Tokens.activeDensity !== value) Theme.Tokens.activeDensity = String(value);
                break;
            case "shell.reduced_motion":
                if (Theme.Tokens.reducedMotion !== value) Theme.Tokens.reducedMotion = !!value;
                break;
            case "appearance.radius":
                Theme.Tokens.applyRadius(Number(value));
                break;
            case "appearance.glass_mode":
                Theme.Tokens.setGlassMode(String(value));
                break;
            case "appearance.theme_mode":
                Theme.Tokens.setAppearanceMode(String(value));
                break;
            case "appearance.theme_variant":
                Theme.Tokens.setAppearanceVariant(String(value));
                break;
            case "appearance.locked_palette":
                Theme.Tokens.setLockedPalette(!!value);
                break;
            case "shell.sound_enabled":
                Theme.Tokens.setSoundEnabled(!!value);
                break;
        }
    }
}
