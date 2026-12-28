pragma Singleton
import QtQml
import QtQuick
import Quickshell
import Quickshell.Io
import "ThemeProfiles.js" as Profiles

QtObject {
    id: root

    // ── Current active profile name ──
    property string currentProfile: "material-expressive"

    // Wallpaper themes are generated outside the shell. FileView watches the
    // canonical JSON so the bar, borders, and every semantic surface update
    // in place instead of requiring a shell restart.
    readonly property string runtimeThemePath: {
        var cache = Quickshell.env("XDG_CACHE_HOME");
        if (!cache) cache = Quickshell.env("HOME") + "/.cache";
        return cache + "/hypr/theme-palette.json";
    }
    property string runtimeThemeHash: ""
    property string runtimeThemeError: ""
    // Wallpaper runtime state is deliberately two flags:
    //   runtimeThemeActive — the wallpaper palette is currently applied
    //   lockedPalette      — Settings/reconnect hydration must not replace it
    // Keeping them separate is what lets the palette survive a daemon reconnect
    // while still allowing an explicit unlock + profile switch.
    property bool runtimeThemeActive: false
    property bool lockedPalette: false
    property bool paletteLockOverride: false
    property string runtimeSchemeMode: "dark"
    property string runtimeSchemeVariant: "tonal-spot"
    property FileView runtimeThemeFile: FileView {
        path: root.runtimeThemePath
        watchChanges: true
        onLoaded: root.loadRuntimeTheme()
        onLoadFailed: function(error) {
            // The static profile remains the safe fallback on first boot.
            root.runtimeThemeActive = false;
            root.runtimeThemeError = "Wallpaper theme unavailable: " + error;
        }
    }

    // appearance (config-level, not per-profile)
    // Matugen scheme mode + variant. The palette compiler consumes these when
    // it regenerates theme-palette.json; QML mirrors them for Settings and
    // hydration.
    property string appearanceMode: "dark"           // dark | light | oled
    property string appearanceVariant: "tonal-spot"  // tonal-spot | vibrant | fidelity | monochrome
    // Contract A: Liquid Glass / Frosted Glass / Clean Solid.
    // Frosted is the default: it uses the crisp glass rim and the compositor's
    // native blur, so no live ScreencopyView/ShaderEffect FBO runs by default.
    // Liquid remains an explicit opt-in from the Settings panel.
    property string glassMode: "frosted"            // liquid | frosted | solid
    readonly property bool glassLiquid: glassMode === "liquid"
    readonly property bool glassFrosted: glassMode === "frosted"
    readonly property bool glassSolid: glassMode === "solid"
    // Subtle micro-sounds (shutter, notifications, timers/build finish).
    property bool soundEnabled: true
    readonly property string appearanceDensity: "comfortable"
    // appearanceRadius is the canonical radius the user picked. Writable so
    // the settings panel and external hydration stay in sync — the label
    // ("14px", "20px", ...) must always reflect the radius actually applied
    // to radiusMd, radiusLg and radiusXl.
    property int appearanceRadius: 14
    readonly property string appearanceMotion: "fluid"
    readonly property string appearanceTransparency: "balanced"

    // ── Tonal (writable — switched by applyProfile) ──
    property color tonalBackground: "#151218"
    property color tonalPrimary: "#D6A083"
    property color tonalOnPrimary: "#2A1813"
    property color tonalPrimaryContainer: "#5A3931"
    property color tonalOnPrimaryContainer: "#F8DCCB"
    property color tonalSecondary: "#9DB9A6"
    property color tonalOnSecondary: "#152019"
    property color tonalSecondaryContainer: "#30483A"
    property color tonalOnSecondaryContainer: "#D1E8D4"
    property color tonalTertiary: "#B7A3C7"
    property color tonalOnTertiary: "#21172A"
    property color tonalTertiaryContainer: "#493A50"
    property color tonalOnTertiaryContainer: "#EBDCF0"
    // Neutral palette (new — from wallpaper-derived neutral hue).
    property color tonalNeutral: "#9B8FA0"
    property color tonalOnNeutral: "#2B2529"
    property color tonalNeutralContainer: "#383040"
    property color tonalOnNeutralContainer: "#EBDCF0"
    property color tonalNeutralVariant: "#8E8390"
    property color tonalOnNeutralVariant: "#2B2529"

    // ── Surface (writable) ──
    // Fine-grained surface ladder from wallpaper compiler.
    property color surfaceSurfaceCanvas: "#151218"
    property color surfaceSurfaceBase: "#1C1820"
    property color surfaceSurface1: "#201C22"
    property color surfaceSurface2: "#252029"
    property color surfaceSurface3: "#2C2630"
    property color surfaceSurfaceFloating: "#332C38"
    // Legacy aliases for existing components.
    property color surfaceSurface: "#1C1820"
    property color surfaceSurfaceContainerLow: "#17141A"
    property color surfaceSurfaceContainer: "#241F29"
    property color surfaceSurfaceContainerHigh: "#302A36"
    property color surfaceSurfaceContainerHighest: "#3D3442"
    readonly property color surfaceSurfaceHighest: surfaceSurfaceContainerHighest
    property color surfaceSurfaceVariant: "#463B49"
    property color surfaceInverseSurface: "#F0E8E0"
    property color surfaceInverseOnSurface: "#2B2529"

    // ── Semantic surface ladder (Contract A) ──
    // Every surface in the shell should name its elevation role here rather
    // than picking an ad-hoc legacy container token.
    property color surfaceBase: "#1C1820"
    property color surfaceCard: "#241F29"
    property color surfaceElevated: "#302A36"
    property color surfacePopover: "#3D3442"
    property color glassOverlay: "#D91C1820"
    property color glassRimTop: "#33FFFFFF"
    property color shadowAmbient: "#66000000"

    // ── Text (writable) ──
    property color textPrimary: "#F5EEE9"
    property color textSecondary: "#DED4D0"
    property color textMuted: "#AFA2A1"
    property color textDisabled: "#71666C"
    property color textOnPrimary: "#2A1813"
    property color textOnSecondary: "#152019"
    property color textOnSurfaceVariant: "#CBBEC0"

    // ── Outline (writable) ──
    property color outlineDefault: "#8A7A86"
    property color outlineSubtle: "#4A3D49"
    property color outlineStrong: "#B9A4A2"
    property color outlineFocus: "#E0B39A"

    // ── State (writable) ──
    property color stateSuccess: "#A9D3A7"
    property color stateOnSuccess: "#152016"
    property color stateSuccessContainer: "#30483A"
    property color stateOnSuccessContainer: "#D1E8D4"
    property color stateWarning: "#E5C184"
    property color stateOnWarning: "#2B2111"
    property color stateWarningContainer: "#4A3820"
    property color stateOnWarningContainer: "#F8E8C0"
    property color stateDanger: "#E79A9A"
    property color stateOnDanger: "#32191D"
    property color stateDangerContainer: "#5A3038"
    property color stateOnDangerContainer: "#F8D8D8"
    property color stateInfo: "#A8C4D0"
    property color stateOnInfo: "#17242A"
    property color stateInfoContainer: "#2A3A48"
    property color stateOnInfoContainer: "#C8E4F0"
    property color stateHoverOverlay: "#FFFFFF"
    property color statePressedOverlay: "#000000"
    property color stateFocusOverlay: "#E0B39A"
    property color stateDisabledOverlay: "#FFFFFF"

    // Accent interaction states (hover, pressed, focus).
    property color accentPrimary: "#D6A083"
    property color accentSecondary: "#9DB9A6"
    property color accentTertiary: "#B7A3C7"
    property color accentHover: "#E0B090"
    property color accentPressed: "#C09070"
    property color accentFocus: "#D8B093"

    // Wallpaper-derived personality classification.
    property string personalityClass: "material-expressive"

    // spacing
    readonly property int spacingNone: 0
    readonly property int spacingXs: 4
    readonly property int spacingSm: 8
    readonly property int spacingMd: 12
    readonly property int spacingLg: 16
    readonly property int spacingXl: 24
    readonly property int spacingXxl: 32
    readonly property int spacingSection: 40

    // radius (writable — can change with profile). Aligned to the 14/12/10
    // ladder (large/medium/small) so cards, controls and the compositor
    // rounding all share one visual rhythm.
    property int radiusNone: 0
    property int radiusXs: 4
    property int radiusSm: 10
    property int radiusMd: 12
    property int radiusLg: 14
    property int radiusXl: 24
    property int radiusPill: 999

    // elevation
    readonly property int elevationNone: 0
    readonly property int elevationLow: 1
    readonly property int elevationMedium: 3
    readonly property int elevationHigh: 6
    readonly property int elevationOverlay: 12

    // typography
    readonly property string typographyFontFamily: "Onest"
    // Headings and display numerals (greeting, panel titles, island clock).
    readonly property string typographyDisplayFamily: "Bricolage Grotesque"
    // Nerd Font carries the glyphs the shell's icons and labels rely on. It
    // was hardcoded as the literal "Symbols Nerd Font Mono" in 14 places, so
    // changing the icon font meant finding all of them by hand.
    //
    // The name must match an installed family. "Symbols Nerd Font Mono" is not
    // installed on this machine, so every icon silently fell back to Noto Sans
    // Mono, which has no Nerd Font codepoints — the island clock rendered as an
    // oversized stray glyph on top of its own label. The only Nerd Font family
    // installed here is JetBrainsMono Nerd Font.
    readonly property string iconFont: "JetBrainsMono Nerd Font"
    readonly property int typographyDisplayLarge: 28
    readonly property int typographyDisplayMedium: 28
    readonly property int typographyHeadlineLarge: 20
    readonly property int typographyHeadlineMedium: 20
    readonly property int typographyTitleLarge: 18
    readonly property int typographyTitleMedium: 16
    readonly property int typographyBodyLarge: 16
    readonly property int typographyBodyMedium: 14
    readonly property int typographyBodySmall: 12
    readonly property int typographyLabelLarge: 14
    readonly property int typographyLabelMedium: 12
    readonly property int typographyLabelSmall: 11

    // icon
    readonly property int iconXs: 16
    readonly property int iconSm: 20
    readonly property int iconMd: 24
    readonly property int iconLg: 32
    readonly property int iconXl: 48

    // duration
    readonly property int durationInstant: 0
    readonly property int durationShort: 100
    readonly property int durationMedium: 200
    readonly property int durationLong: 350
    readonly property int durationEmphasized: 500
    // ── The motion table ──
    // Every animation timing in the shell is defined here, once. Motion.qml
    // derives named durations from these; surfaces never hold literals.
    // Reduced motion and the speed setting are applied in exactly one place
    // (duration() below, plus Motion.qml's speed factor).
    readonly property int motionMicro: 90
    readonly property int motionHover: 120
    readonly property int motionSurface: 210
    readonly property int motionPanelOpen: 205
    readonly property int motionPanelSwitch: 210
    readonly property int motionPanelClose: 145
    readonly property int motionContentEnter: 180
    readonly property int motionContentExit: 130
    readonly property int motionOsdEnter: 145
    readonly property int motionOsdExit: 150
    readonly property int motionThemeTransition: 380
    // Contract A: uniform 250ms ColorAnimation across every colour token.
    readonly property int colorTransitionMs: 250

    // Island geometry and interaction timings are shared by the host,
    // controller, and extracted island presentation components.
    readonly property int islandIdleWidth: 150
    // Same height as every other bar pill (heightChip), so the bar shares one baseline.
    readonly property int islandIdleHeight: heightChip
    readonly property int islandCompactMinWidth: 180
    readonly property int islandCompactMaxWidth: 280
    readonly property int islandActivityMinWidth: 360
    readonly property int islandActivityMaxWidth: 450
    readonly property int islandDashboardMaxWidth: 460
    readonly property int islandLauncherWidth: 860
    readonly property int islandLauncherHeight: 600
    readonly property int islandCalendarWidth: 520
    readonly property int islandHoverDwell: 140
    readonly property int islandTransitGrace: 450
    // Island morphs share the panel timings, with a slightly longer expand
    // so the shape change settles cleanly at 144Hz.
    readonly property int islandExpandDuration: 220
    readonly property int islandSwitchDuration: motionPanelSwitch
    readonly property int islandCollapseDuration: motionPanelClose

    // easing
    readonly property string easingStandard: "cubic-bezier(0.2, 0.0, 0.0, 1.0)"
    readonly property string easingEmphasized: "cubic-bezier(0.2, 0.0, 0.0, 1.0)"
    readonly property string easingDecelerated: "cubic-bezier(0.0, 0.0, 0.2, 1.0)"
    readonly property string easingAccelerated: "cubic-bezier(0.3, 0.0, 1.0, 1.0)"

    // opacity
    readonly property real opacityDisabled: 0.38
    readonly property real opacityScrim: 0.6
    readonly property real opacityMedium: 0.72
    readonly property real opacitySubtle: 0.8
    readonly property real opacityFull: 1.0

    // Moderate glass: surfaces remain legible while the wallpaper contributes
    // atmosphere. Keep these centralized so every surface can be tuned together.
    // Keep the chrome calm and legible over busy wallpapers. The old values
    // let terminal text and wallpaper compete with controls, which made the
    // sheet feel like a translucent debug overlay instead of a system panel.
    property real glassPanelAlpha: 0.92
    property real glassCardAlpha: 0.76
    property real glassOverlayAlpha: 0.60
    property real glassBorderAlpha: 0.64
    property real glassScrimAlpha: 0.18
    // Runtime effects are kept separately so switching glass mode never loses
    // the wallpaper's own opacity calibration.
    property real runtimeSurfaceOpacity: 0.92
    property real runtimeScrimOpacity: 0.18

    // blur
    readonly property int blurNone: 0
    readonly property int blurSubtle: 8
    readonly property int blurMedium: 16
    readonly property int blurStrong: 28

    property int glassBlur: 16

    // height
    readonly property int heightIconButton: 40
    readonly property int heightButton: 40
    readonly property int heightControl: 44
    readonly property int heightField: 48
    readonly property int heightChip: 32
    // Switch metrics. The track is deliberately shorter than heightControl:
    // heightControl is the touch target, the track is the painted pill.
    readonly property int heightSwitchTrack: 32
    readonly property int widthSwitchTrack: 56
    readonly property int sizeSwitchKnob: 24
    // Horizontal slider metrics (QuickTab brightness/volume, MediaPanel, …).
    readonly property int heightSliderTrack: 6
    readonly property int sizeSliderKnob: 18
    // Keep the persistent bar thin; panels use their own control metrics.
    readonly property int heightToolbar: 44

    // reduced_motion
    readonly property bool reducedMotionEnabled: false
    readonly property real reducedMotionDurationScale: 0.0
    readonly property bool reducedMotionDisableBlur: true
    readonly property bool reducedMotionDisableScale: true

    property string activeDensity: appearanceDensity
    property bool reducedMotion: reducedMotionEnabled

    // ── Public API ──
    function scale(value, density) { return value * (density === "compact" ? 0.9 : density === "spacious" ? 1.1 : 1.0); }
    function scaled(value) { return scale(value, activeDensity); }
    function duration(value) { return reducedMotion ? reducedMotionDurationScale * value : value; }
    function withAlpha(value, alpha) {
        if (value === undefined || value === null) return Qt.rgba(0, 0, 0, alpha);
        return Qt.rgba(value.r || 0, value.g || 0, value.b || 0, alpha);
    }
    function glass(value, alpha) {
        // Solid mode is genuinely opaque: no wallpaper bleed-through.
        var base = Qt.tint(value, "transparent");
        if (glassMode === "solid") return Qt.rgba(base.r, base.g, base.b, 1.0);
        return withAlpha(base, alpha === undefined ? glassPanelAlpha : alpha);
    }

    function normalizeVariant(value) {
        var s = String(value || "").toLowerCase();
        if (["tonal-spot", "vibrant", "fidelity", "monochrome"].indexOf(s) >= 0) return s;
        if (s === "neon" || s === "bright" || s === "pastel") return "vibrant";
        if (s === "minimal" || s === "muted" || s === "calm" || s === "balanced") return "fidelity";
        return "tonal-spot";
    }

    function applyGlassMode() {
        if (glassMode === "solid") {
            glassPanelAlpha = 1.0;
            glassCardAlpha = 1.0;
            glassBorderAlpha = 1.0;
            glassOverlayAlpha = 0.0;
            glassBlur = blurNone;
        } else if (glassMode === "frosted") {
            glassPanelAlpha = Math.min(0.98, Math.max(0.86, runtimeSurfaceOpacity));
            glassCardAlpha = 0.84;
            glassBorderAlpha = Math.max(0.55, glassBorderAlpha);
            glassOverlayAlpha = 0.72;
            glassBlur = blurStrong;
        } else {
            glassPanelAlpha = runtimeSurfaceOpacity;
            glassCardAlpha = 0.76;
            glassBorderAlpha = 0.64;
            glassOverlayAlpha = 0.60;
            glassBlur = blurMedium;
        }
    }

    function setGlassMode(mode) {
        var next = ["liquid", "frosted", "solid"].indexOf(String(mode)) >= 0 ? String(mode) : "frosted";
        if (glassMode === next) return;
        glassMode = next;
        applyGlassMode();
    }

    Component.onCompleted: applyGlassMode()

    function setAppearanceMode(mode) {
        var next = String(mode || "").toLowerCase();
        appearanceMode = (next === "light" || next === "oled") ? next : "dark";
    }

    function setAppearanceVariant(variant) {
        appearanceVariant = normalizeVariant(variant);
    }

    function setLockedPalette(locked) {
        paletteLockOverride = true;
        lockedPalette = !!locked;
    }

    function setSoundEnabled(enabled) {
        soundEnabled = !!enabled;
    }

    // WCAG relative luminance / contrast, used to keep control borders
    // visible whatever the wallpaper produces.
    function luminance(c) {
        function ch(v) { return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
        return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
    }
    function contrastRatio(a, b) {
        var la = luminance(a), lb = luminance(b);
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }
    // Move `fg` toward `toward` until it reaches `ratio` on `bg`. The hue
    // stays the palette's; only lightness is lifted.
    function ensureContrast(fg, bg, ratio, toward) {
        // Qt.tint with transparent converts a string or color to a color on
        // every Qt 6 release (Qt.color() is newer).
        fg = Qt.tint(fg, "transparent"); bg = Qt.tint(bg, "transparent"); toward = Qt.tint(toward, "transparent");
        for (var t = 0; t <= 1.0001; t += 0.05) {
            var c = Qt.rgba(fg.r + (toward.r - fg.r) * t, fg.g + (toward.g - fg.g) * t, fg.b + (toward.b - fg.b) * t, 1);
            if (contrastRatio(c, bg) >= ratio) return c;
        }
        return toward;
    }

    function runtimeColor(colors, name, fallback) {
        var value = colors && colors[name] ? colors[name] : fallback;
        return value || fallback;
    }

    function loadRuntimeTheme() {
        try {
            var data = JSON.parse(runtimeThemeFile.text());
            if (data.schema !== "nox-theme-schema-v1" || !data.validation || data.validation.passed !== true) {
                runtimeThemeActive = false;
                runtimeThemeError = "Rejected invalid wallpaper theme";
                return;
            }
            var colors = data.colors || {};

            // Matugen Dark / Light (or OLED) + scheme variant.
            if (data.scheme) {
                var schemeMode = String(data.scheme.mode || "dark").toLowerCase();
                runtimeSchemeMode = schemeMode;
                appearanceMode = schemeMode === "light" ? "light" : schemeMode === "oled" ? "oled" : "dark";
                if (data.scheme.variant !== undefined) {
                    runtimeSchemeVariant = normalizeVariant(data.scheme.variant);
                    appearanceVariant = runtimeSchemeVariant;
                }
            }

            // Tonal palette
            tonalBackground = runtimeColor(colors, "background", tonalBackground);
            tonalPrimary = runtimeColor(colors, "primary", tonalPrimary);
            tonalOnPrimary = runtimeColor(colors, "onPrimary", tonalOnPrimary);
            tonalPrimaryContainer = runtimeColor(colors, "primaryContainer", tonalPrimaryContainer);
            tonalOnPrimaryContainer = runtimeColor(colors, "onPrimaryContainer", tonalOnPrimaryContainer);
            tonalSecondary = runtimeColor(colors, "secondary", tonalSecondary);
            tonalOnSecondary = runtimeColor(colors, "onSecondary", tonalOnSecondary);
            tonalSecondaryContainer = runtimeColor(colors, "secondaryContainer", tonalSecondaryContainer);
            tonalOnSecondaryContainer = runtimeColor(colors, "onSecondaryContainer", tonalOnSecondaryContainer);
            tonalTertiary = runtimeColor(colors, "tertiary", tonalTertiary);
            tonalOnTertiary = runtimeColor(colors, "onTertiary", tonalOnTertiary);
            tonalTertiaryContainer = runtimeColor(colors, "tertiaryContainer", tonalTertiaryContainer);
            tonalOnTertiaryContainer = runtimeColor(colors, "onTertiaryContainer", tonalOnTertiaryContainer);
            tonalNeutral = runtimeColor(colors, "neutral", tonalNeutral);
            tonalOnNeutral = runtimeColor(colors, "onNeutral", tonalOnNeutral);
            tonalNeutralContainer = runtimeColor(colors, "neutralContainer", tonalNeutralContainer);
            tonalOnNeutralContainer = runtimeColor(colors, "onNeutralContainer", tonalOnNeutralContainer);
            tonalNeutralVariant = runtimeColor(colors, "neutralVariant", tonalNeutralVariant);
            tonalOnNeutralVariant = runtimeColor(colors, "onNeutralVariant", tonalOnNeutralVariant);

            // Surface ladder
            surfaceSurfaceCanvas = runtimeColor(colors, "surfaceCanvas", surfaceSurfaceCanvas);
            surfaceSurfaceBase = runtimeColor(colors, "surfaceBase", surfaceSurfaceBase);
            surfaceSurface1 = runtimeColor(colors, "surface1", surfaceSurface1);
            surfaceSurface2 = runtimeColor(colors, "surface2", surfaceSurface2);
            surfaceSurface3 = runtimeColor(colors, "surface3", surfaceSurface3);
            surfaceSurfaceFloating = runtimeColor(colors, "surfaceFloating", surfaceSurfaceFloating);
            // Legacy surface aliases
            surfaceSurface = runtimeColor(colors, "surfaceBase", surfaceSurface);
            surfaceSurfaceContainerLow = runtimeColor(colors, "surfaceCanvas", surfaceSurfaceContainerLow);
            surfaceSurfaceContainer = runtimeColor(colors, "surface1", surfaceSurfaceContainer);
            surfaceSurfaceContainerHigh = runtimeColor(colors, "surface2", surfaceSurfaceContainerHigh);
            surfaceSurfaceContainerHighest = runtimeColor(colors, "surface3", surfaceSurfaceContainerHighest);
            surfaceSurfaceVariant = runtimeColor(colors, "surface1", surfaceSurfaceVariant);

            // Semantic surface ladder (Contract A). Prefer explicit keys, then
            // derive from the legacy ladder so every surface role is always
            // populated.
            surfaceBase = runtimeColor(colors, "surfaceBase", surfaceSurfaceBase);
            surfaceCard = runtimeColor(colors, "surfaceCard", runtimeColor(colors, "surface1", surfaceSurfaceBase));
            surfaceElevated = runtimeColor(colors, "surfaceElevated", runtimeColor(colors, "surface2", surfaceSurface1));
            surfacePopover = runtimeColor(colors, "surfacePopover", runtimeColor(colors, "surfaceFloating", surfaceSurfaceFloating));

            // Text
            textPrimary = runtimeColor(colors, "onBackground", textPrimary);
            textSecondary = runtimeColor(colors, "onSurface", textSecondary);
            textMuted = runtimeColor(colors, "onSurfaceVariant", textMuted);
            textDisabled = runtimeColor(colors, "textDisabled", runtimeColor(colors, "disabled", textDisabled));
            textOnPrimary = runtimeColor(colors, "onPrimary", textOnPrimary);
            textOnSurfaceVariant = runtimeColor(colors, "onSurfaceVariant", textOnSurfaceVariant);

            // Outline / border
            // The wallpaper "outline" is a surface tone (near-invisible as a
            // control border); lift it to the 3:1 non-text contrast floor.
            outlineDefault = ensureContrast(runtimeColor(colors, "outline", outlineDefault), surfaceSurfaceContainerHigh, 3.0, textPrimary);
            outlineSubtle = runtimeColor(colors, "outlineSubtle", outlineSubtle);
            outlineStrong = runtimeColor(colors, "outlineStrong", outlineStrong);
            outlineFocus = runtimeColor(colors, "primary", outlineFocus);

            // State semantic
            stateSuccess = runtimeColor(colors, "success", stateSuccess);
            stateOnSuccess = runtimeColor(colors, "onSuccess", stateOnSuccess);
            stateSuccessContainer = runtimeColor(colors, "successContainer", stateSuccessContainer);
            stateOnSuccessContainer = runtimeColor(colors, "onSuccessContainer", stateOnSuccessContainer);
            stateWarning = runtimeColor(colors, "warning", stateWarning);
            stateOnWarning = runtimeColor(colors, "onWarning", stateOnWarning);
            stateWarningContainer = runtimeColor(colors, "warningContainer", stateWarningContainer);
            stateOnWarningContainer = runtimeColor(colors, "onWarningContainer", stateOnWarningContainer);
            stateDanger = runtimeColor(colors, "error", stateDanger);
            stateOnDanger = runtimeColor(colors, "onError", stateOnDanger);
            stateDangerContainer = runtimeColor(colors, "errorContainer", stateDangerContainer);
            stateOnDangerContainer = runtimeColor(colors, "onErrorContainer", stateOnDangerContainer);
            stateInfo = runtimeColor(colors, "info", stateInfo);
            stateOnInfo = runtimeColor(colors, "onInfo", stateOnInfo);
            stateInfoContainer = runtimeColor(colors, "infoContainer", stateInfoContainer);
            stateOnInfoContainer = runtimeColor(colors, "onInfoContainer", stateOnInfoContainer);

            // Accent interaction states
            if (colors.accent) {
                accentPrimary = runtimeColor(colors.accent, "primary", accentPrimary);
                accentSecondary = runtimeColor(colors.accent, "secondary", accentSecondary);
                accentTertiary = runtimeColor(colors.accent, "tertiary", accentTertiary);
                accentHover = runtimeColor(colors.accent, "hover", accentHover);
                accentPressed = runtimeColor(colors.accent, "pressed", accentPressed);
                accentFocus = runtimeColor(colors.accent, "focus", accentFocus);
            }

            // Glass overlay / rim / ambient shadow roles.
            glassOverlay = runtimeColor(colors, "glassOverlay", withAlpha(surfaceBase, 0.85));
            glassRimTop = runtimeColor(colors, "glassRimTop", withAlpha(textPrimary, 0.20));
            shadowAmbient = runtimeColor(colors, "shadowAmbient", "#66000000");

            // Effects
            if (data.effects) {
                root.runtimeSurfaceOpacity = Number(data.effects.surfaceOpacity) || root.runtimeSurfaceOpacity;
                root.runtimeScrimOpacity = Number(data.effects.scrimOpacity) || root.runtimeScrimOpacity;
                glassScrimAlpha = root.runtimeScrimOpacity;
                applyGlassMode();
            }

            // Personality classification
            if (data.selection && data.selection.personality) {
                personalityClass = data.selection.personality.class || personalityClass;
            }

            runtimeThemeHash = data.source && data.source.sha256 ? String(data.source.sha256) : "";
            runtimeThemeError = "";
            runtimeThemeActive = true;
            if (!root.paletteLockOverride) lockedPalette = data.lockedPalette !== false;
            currentProfile = "wallpaper-runtime";
        } catch (error) {
            runtimeThemeActive = false;
            runtimeThemeError = "Wallpaper theme parse error: " + error;
        }
    }

    // Contract A: every colour token transitions uniformly over 250ms, so a
    // wallpaper or profile change never fades some surfaces faster than others.
    Behavior on tonalBackground { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalPrimary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnPrimary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalPrimaryContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnPrimaryContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalSecondary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnSecondary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalSecondaryContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnSecondaryContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalTertiary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnTertiary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalTertiaryContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnTertiaryContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalNeutral { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnNeutral { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalNeutralContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnNeutralContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalNeutralVariant { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on tonalOnNeutralVariant { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceCanvas { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceBase { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurface1 { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurface2 { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurface3 { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceFloating { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurface { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceContainerLow { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceContainerHigh { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceContainerHighest { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceSurfaceVariant { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceInverseSurface { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceInverseOnSurface { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceBase { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceCard { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfaceElevated { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on surfacePopover { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on glassOverlay { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on glassRimTop { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on shadowAmbient { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on textPrimary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on textSecondary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on textMuted { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on textDisabled { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on textOnPrimary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on textOnSecondary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on textOnSurfaceVariant { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on outlineDefault { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on outlineSubtle { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on outlineStrong { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on outlineFocus { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateSuccess { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnSuccess { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateSuccessContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnSuccessContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateWarning { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnWarning { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateWarningContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnWarningContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateDanger { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnDanger { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateDangerContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnDangerContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateInfo { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnInfo { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateInfoContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateOnInfoContainer { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateHoverOverlay { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on statePressedOverlay { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateFocusOverlay { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on stateDisabledOverlay { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on accentPrimary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on accentSecondary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on accentTertiary { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on accentHover { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on accentPressed { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }
    Behavior on accentFocus { ColorAnimation { duration: root.colorTransitionMs; easing.type: Easing.InOutCubic } }

    /// Apply a named theme profile, updating all color properties.
    function applyProfile(name) {
        // A locked wallpaper palette is the source of truth: Settings and
        // daemon reconnect hydration must never clobber it. The user unlocks
        // the palette explicitly when they want a static profile back.
        if (runtimeThemeActive && lockedPalette && name !== "wallpaper-runtime") return false;
        if (name === "wallpaper-runtime") return false;
        var p = Profiles.getProfile(name);
        if (!p) return false;

        // tonals
        tonalBackground             = p.tonals.background;
        tonalPrimary                = p.tonals.primary;
        tonalOnPrimary              = p.tonals.onPrimary;
        tonalPrimaryContainer       = p.tonals.primaryContainer;
        tonalOnPrimaryContainer     = p.tonals.onPrimaryContainer;
        tonalSecondary              = p.tonals.secondary;
        tonalOnSecondary            = p.tonals.onSecondary;
        tonalSecondaryContainer     = p.tonals.secondaryContainer;
        tonalOnSecondaryContainer   = p.tonals.onSecondaryContainer;
        tonalTertiary               = p.tonals.tertiary;
        tonalOnTertiary             = p.tonals.onTertiary;
        tonalTertiaryContainer      = p.tonals.tertiaryContainer;
        tonalOnTertiaryContainer    = p.tonals.onTertiaryContainer;

        // surfaces — fine-grained ladder
        surfaceSurfaceCanvas       = p.surfaces.canvas      || p.surfaces.surface || surfaceSurfaceCanvas;
        surfaceSurfaceBase        = p.surfaces.base       || p.surfaces.surface || surfaceSurfaceBase;
        surfaceSurface1           = p.surfaces.surface     || surfaceSurface1;
        surfaceSurface2           = p.surfaces.surfaceAlt  || surfaceSurface2;
        surfaceSurface3           = p.surfaces.surfaceAlt2 || surfaceSurface3;
        surfaceSurfaceFloating    = p.surfaces.floating   || surfaceSurfaceFloating;
        // legacy aliases
        surfaceSurface              = p.surfaces.surface;
        surfaceSurfaceContainerLow  = p.surfaces.surfaceContainerLow;
        surfaceSurfaceContainer     = p.surfaces.surfaceContainer;
        surfaceSurfaceContainerHigh = p.surfaces.surfaceContainerHigh;
        surfaceSurfaceContainerHighest = p.surfaces.surfaceContainerHighest;
        surfaceSurfaceVariant       = p.surfaces.surfaceVariant;
        surfaceInverseSurface       = p.surfaces.inverseSurface || surfaceInverseSurface;
        surfaceInverseOnSurface     = p.surfaces.inverseOnSurface || surfaceInverseOnSurface;

        // Semantic surface ladder derived from the profile's legacy ladder.
        surfaceBase                 = surfaceSurfaceBase;
        surfaceCard                 = surfaceSurfaceContainer;
        surfaceElevated             = surfaceSurfaceContainerHigh;
        surfacePopover              = surfaceSurfaceContainerHighest;
        shadowAmbient               = "#66000000";

        // text
        textPrimary                 = p.text.primary;
        textSecondary               = p.text.secondary;
        textMuted                   = p.text.muted;
        textDisabled               = p.text.disabled;
        textOnPrimary              = p.text.onPrimary;
        textOnSecondary            = p.text.onSecondary;
        textOnSurfaceVariant       = p.text.onSurfaceVariant;

        // outline
        outlineDefault             = ensureContrast(p.outline.default, surfaceSurfaceContainerHigh, 3.0, textPrimary);
        outlineSubtle              = p.outline.subtle;
        outlineStrong              = p.outline.strong;
        outlineFocus               = p.outline.focus;

        // state
        stateSuccess               = p.state.success;
        stateOnSuccess             = p.state.onSuccess;
        stateSuccessContainer      = p.state.successContainer || stateSuccessContainer;
        stateOnSuccessContainer    = p.state.onSuccessContainer || stateOnSuccessContainer;
        stateWarning               = p.state.warning;
        stateOnWarning             = p.state.onWarning;
        stateWarningContainer      = p.state.warningContainer || stateWarningContainer;
        stateOnWarningContainer    = p.state.onWarningContainer || stateOnWarningContainer;
        stateDanger                = p.state.danger;
        stateOnDanger              = p.state.onDanger;
        stateDangerContainer       = p.state.dangerContainer || stateDangerContainer;
        stateOnDangerContainer     = p.state.onDangerContainer || stateOnDangerContainer;
        stateInfo                  = p.state.info;
        stateOnInfo                = p.state.onInfo;
        stateInfoContainer         = p.state.infoContainer || stateInfoContainer;
        stateOnInfoContainer       = p.state.onInfoContainer || stateOnInfoContainer;
        stateHoverOverlay          = p.state.hoverOverlay;
        statePressedOverlay        = p.state.pressedOverlay;
        stateFocusOverlay          = p.state.focusOverlay;
        stateDisabledOverlay       = p.state.disabledOverlay;

        // accent interaction states
        accentPrimary              = p.accent ? (p.accent.primary || accentPrimary) : accentPrimary;
        accentSecondary            = p.accent ? (p.accent.secondary || accentSecondary) : accentSecondary;
        accentTertiary             = p.accent ? (p.accent.tertiary || accentTertiary) : accentTertiary;
        accentHover                = p.accent ? (p.accent.hover || accentHover) : accentHover;
        accentPressed              = p.accent ? (p.accent.pressed || accentPressed) : accentPressed;
        accentFocus                = p.accent ? (p.accent.focus || accentFocus) : accentFocus;

        glassOverlay = withAlpha(surfaceBase, glassOverlayAlpha);
        glassRimTop = withAlpha(textPrimary, 0.20);
        runtimeThemeActive = false;
        currentProfile = name;
        return true;
    }

    /// Apply a corner radius (in scaled pixels) atomically. Updates every
    /// radius step that depends on the base radius (14/12/10 ladder) so the
    /// visual output and the displayed appearanceRadius label never diverge.
    function applyRadius(px) {
        var clamped = Math.max(0, Math.min(36, Math.round(Number(px) || 0)));
        radiusNone = 0;
        radiusXs = 4;
        radiusSm = Math.max(0, clamped - 4);
        radiusMd = Math.max(0, clamped - 2);
        radiusLg = clamped;
        radiusXl = Math.min(clamped + 10, 36);
        appearanceRadius = clamped;
    }
}
