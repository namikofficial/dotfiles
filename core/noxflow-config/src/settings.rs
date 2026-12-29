//! Strongly typed runtime settings persisted by `noxd`.
//!
//! The daemon stores settings as a flat map of dotted keys
//! (`appearance.glass_mode`, `hypr.tuner`, ...). This module is the single
//! source of truth for the key names, enum variants, ranges, defaults and the
//! JSON Schema exported to clients.

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

use crate::ConfigError;

// ---------------------------------------------------------------------------
// Enumerations
// ---------------------------------------------------------------------------

macro_rules! string_enum {
    ($name:ident { $($variant:ident => $text:literal),+ $(,)? }) => {
        #[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
        pub enum $name {
            $(#[serde(rename = $text)] $variant),+
        }

        impl $name {
            pub const ALL: &'static [$name] = &[$($name::$variant),+];

            pub fn as_str(self) -> &'static str {
                match self {
                    $($name::$variant => $text),+
                }
            }
        }

        impl std::fmt::Display for $name {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                f.write_str(self.as_str())
            }
        }

        impl std::str::FromStr for $name {
            type Err = String;
            fn from_str(value: &str) -> Result<Self, Self::Err> {
                match value {
                    $($text => Ok($name::$variant),)+
                    other => Err(format!(
                        "expected one of [{}], got {other}",
                        $name::ALL
                            .iter()
                            .map(|variant| variant.as_str())
                            .collect::<Vec<_>>()
                            .join(", ")
                    )),
                }
            }
        }

        impl $name {
            pub fn parse(value: &str) -> Result<Self, String> {
                value.parse()
            }
        }
    };
}

string_enum!(Density {
    Compact => "compact",
    Comfortable => "comfortable",
    Spacious => "spacious",
});

string_enum!(BarMode {
    Normal => "normal",
    Compact => "compact",
    AutoHide => "auto-hide",
});

string_enum!(BarLayout {
    Pills => "pills",
    Edge => "edge",
    Rail => "rail",
});

string_enum!(GlassMode {
    Liquid => "liquid",
    Frosted => "frosted",
    Solid => "solid",
});

string_enum!(ThemeMode {
    Dark => "dark",
    Light => "light",
    Oled => "oled",
});

string_enum!(ThemeVariant {
    TonalSpot => "tonal-spot",
    Vibrant => "vibrant",
    Fidelity => "fidelity",
    Monochrome => "monochrome",
});

string_enum!(PowerProfileName {
    PowerSaver => "power-saver",
    Balanced => "balanced",
    Performance => "performance",
});

// ---------------------------------------------------------------------------
// Nested setting documents
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct HyprTuner {
    pub gaps_in: u32,
    pub gaps_out: u32,
    pub rounding: u32,
    pub border_size: u32,
    pub blur_size: u32,
    pub blur_passes: u32,
    pub blur_variant: u32,
    pub glow_enabled: bool,
    pub animation_speed: f64,
}

impl Default for HyprTuner {
    fn default() -> Self {
        Self {
            gaps_in: 6,
            gaps_out: 12,
            rounding: 14,
            border_size: 1,
            blur_size: 4,
            blur_passes: 2,
            blur_variant: 1,
            glow_enabled: true,
            animation_speed: 1.0,
        }
    }
}

impl HyprTuner {
    pub fn validate(&self) -> Result<(), String> {
        check_range("hypr.tuner.gaps_in", self.gaps_in as f64, 0.0, 40.0)?;
        check_range("hypr.tuner.gaps_out", self.gaps_out as f64, 0.0, 80.0)?;
        check_range("hypr.tuner.rounding", self.rounding as f64, 0.0, 40.0)?;
        check_range("hypr.tuner.border_size", self.border_size as f64, 0.0, 8.0)?;
        check_range("hypr.tuner.blur_size", self.blur_size as f64, 0.0, 16.0)?;
        check_range("hypr.tuner.blur_passes", self.blur_passes as f64, 0.0, 6.0)?;
        check_range(
            "hypr.tuner.blur_variant",
            self.blur_variant as f64,
            0.0,
            3.0,
        )?;
        check_range("hypr.tuner.animation_speed", self.animation_speed, 0.2, 2.0)?;
        Ok(())
    }

    pub fn from_setting_value(value: &Value) -> Result<Self, String> {
        let parsed = match value {
            Value::String(text) => serde_json::from_str::<Value>(text)
                .map_err(|error| format!("hypr.tuner must be JSON: {error}"))?,
            Value::Object(_) => value.clone(),
            _ => return Err("hypr.tuner must be an object or JSON string".into()),
        };
        let tuner: Self = serde_json::from_value(parsed)
            .map_err(|error| format!("invalid hypr.tuner payload: {error}"))?;
        tuner.validate()?;
        Ok(tuner)
    }
}

fn check_range(path: &str, value: f64, min: f64, max: f64) -> Result<(), String> {
    if !value.is_finite() || value < min || value > max {
        Err(format!("{path}: value {value} out of range {min}–{max}"))
    } else {
        Ok(())
    }
}

/// Complete strongly-typed runtime settings document.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub appearance: AppearanceSettings,
    pub shell: ShellSettings,
    pub bar: BarSettings,
    pub animation: AnimationSettings,
    pub island: IslandSettings,
    pub calendar: CalendarSettings,
    pub ai: AiSettings,
    pub hypr: HyprSettings,
    pub flow: FlowSettings,
    pub soundscape: SoundscapeSettings,
    pub night_light: NightLightSettings,
    pub power: PowerSettings,
    pub battery: BatterySettings,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct AppearanceSettings {
    pub profile: String,
    pub density: Density,
    pub radius: u32,
    pub glass_mode: GlassMode,
    pub theme_mode: ThemeMode,
    pub theme_variant: ThemeVariant,
    pub locked_palette: bool,
    pub motion: String,
    pub transparency: String,
}

impl Default for AppearanceSettings {
    fn default() -> Self {
        Self {
            profile: "material-expressive".into(),
            density: Density::Comfortable,
            radius: 14,
            glass_mode: GlassMode::Liquid,
            theme_mode: ThemeMode::Dark,
            theme_variant: ThemeVariant::TonalSpot,
            locked_palette: false,
            motion: "fluid".into(),
            transparency: "balanced".into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct ShellSettings {
    pub reduced_motion: bool,
    pub sound_enabled: bool,
}

impl Default for ShellSettings {
    fn default() -> Self {
        Self {
            reduced_motion: false,
            sound_enabled: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct BarSettings {
    pub mode: BarMode,
    pub layout: BarLayout,
}

impl Default for BarSettings {
    fn default() -> Self {
        Self {
            mode: BarMode::Normal,
            layout: BarLayout::Pills,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct AnimationSettings {
    pub speed: f64,
}

impl Default for AnimationSettings {
    fn default() -> Self {
        Self { speed: 1.0 }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct IslandSettings {
    pub enabled: bool,
}

impl Default for IslandSettings {
    fn default() -> Self {
        Self { enabled: true }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct CalendarSettings {
    pub sync_enabled: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct AiSettings {
    pub provider: String,
    pub endpoint: String,
    pub model: String,
}

impl Default for AiSettings {
    fn default() -> Self {
        Self {
            provider: "local".into(),
            endpoint: "http://127.0.0.1:8080/v1".into(),
            model: "qwen35-4b-224k".into(),
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct HyprSettings {
    pub tuner: HyprTuner,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct FlowSettings {
    pub active: bool,
    pub shader_enabled: bool,
    pub pomodoro_minutes: u32,
}

impl Default for FlowSettings {
    fn default() -> Self {
        Self {
            active: false,
            shader_enabled: true,
            pomodoro_minutes: 25,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct SoundscapeSettings {
    pub enabled: bool,
}

impl Default for SoundscapeSettings {
    fn default() -> Self {
        Self { enabled: true }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct NightLightSettings {
    pub enabled: bool,
    pub temperature: u32,
    pub schedule: bool,
    pub start_hour: u32,
    pub end_hour: u32,
}

impl Default for NightLightSettings {
    fn default() -> Self {
        Self {
            enabled: false,
            temperature: 4200,
            schedule: false,
            start_hour: 20,
            end_hour: 7,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct PowerSettings {
    pub auto_profile: bool,
    pub default_profile: PowerProfileName,
}

impl Default for PowerSettings {
    fn default() -> Self {
        Self {
            auto_profile: true,
            default_profile: PowerProfileName::Balanced,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct BatterySettings {
    pub conservation: bool,
}

impl Settings {
    pub fn validate(&self) -> Result<(), Vec<ConfigError>> {
        let mut errors = Vec::new();
        let mut record = |path: &str, result: Result<(), String>| {
            if let Err(message) = result {
                errors.push(ConfigError::validation(path, message));
            }
        };
        record(
            "appearance.profile",
            non_empty("appearance.profile", &self.appearance.profile),
        );
        record(
            "appearance.radius",
            check_range(
                "appearance.radius",
                self.appearance.radius as f64,
                0.0,
                36.0,
            ),
        );
        record(
            "appearance.motion",
            non_empty("appearance.motion", &self.appearance.motion),
        );
        record(
            "appearance.transparency",
            non_empty("appearance.transparency", &self.appearance.transparency),
        );
        record(
            "animation.speed",
            check_range("animation.speed", self.animation.speed, 0.0, 2.0),
        );
        record(
            "flow.pomodoro_minutes",
            check_range(
                "flow.pomodoro_minutes",
                self.flow.pomodoro_minutes as f64,
                0.0,
                180.0,
            ),
        );
        record(
            "night_light.temperature",
            check_range(
                "night_light.temperature",
                self.night_light.temperature as f64,
                2500.0,
                6500.0,
            ),
        );
        record(
            "night_light.start_hour",
            check_range(
                "night_light.start_hour",
                self.night_light.start_hour as f64,
                0.0,
                23.0,
            ),
        );
        record(
            "night_light.end_hour",
            check_range(
                "night_light.end_hour",
                self.night_light.end_hour as f64,
                0.0,
                23.0,
            ),
        );
        record("ai.provider", non_empty("ai.provider", &self.ai.provider));
        record("ai.endpoint", non_empty("ai.endpoint", &self.ai.endpoint));
        record("ai.model", non_empty("ai.model", &self.ai.model));
        record("hypr.tuner", self.hypr.tuner.validate());
        if errors.is_empty() {
            Ok(())
        } else {
            Err(errors)
        }
    }

    /// Flatten the typed document into the daemon's dotted key/value map.
    pub fn to_map(&self) -> BTreeMap<String, Value> {
        let mut map = BTreeMap::new();
        map.insert("appearance.profile".into(), json!(self.appearance.profile));
        map.insert("appearance.density".into(), json!(self.appearance.density));
        map.insert("appearance.radius".into(), json!(self.appearance.radius));
        map.insert(
            "appearance.glass_mode".into(),
            json!(self.appearance.glass_mode),
        );
        map.insert(
            "appearance.theme_mode".into(),
            json!(self.appearance.theme_mode),
        );
        map.insert(
            "appearance.theme_variant".into(),
            json!(self.appearance.theme_variant),
        );
        map.insert(
            "appearance.locked_palette".into(),
            json!(self.appearance.locked_palette),
        );
        map.insert("appearance.motion".into(), json!(self.appearance.motion));
        map.insert(
            "appearance.transparency".into(),
            json!(self.appearance.transparency),
        );
        map.insert(
            "shell.reduced_motion".into(),
            json!(self.shell.reduced_motion),
        );
        map.insert(
            "shell.sound_enabled".into(),
            json!(self.shell.sound_enabled),
        );
        map.insert("bar.mode".into(), json!(self.bar.mode));
        map.insert("bar.layout".into(), json!(self.bar.layout));
        map.insert("animation.speed".into(), json!(self.animation.speed));
        map.insert("island.enabled".into(), json!(self.island.enabled));
        map.insert(
            "calendar.sync_enabled".into(),
            json!(self.calendar.sync_enabled),
        );
        map.insert("ai.provider".into(), json!(self.ai.provider));
        map.insert("ai.endpoint".into(), json!(self.ai.endpoint));
        map.insert("ai.model".into(), json!(self.ai.model));
        map.insert("hypr.tuner".into(), json!(self.hypr.tuner));
        map.insert("hypr.tuner.gaps_in".into(), json!(self.hypr.tuner.gaps_in));
        map.insert(
            "hypr.tuner.gaps_out".into(),
            json!(self.hypr.tuner.gaps_out),
        );
        map.insert(
            "hypr.tuner.rounding".into(),
            json!(self.hypr.tuner.rounding),
        );
        map.insert(
            "hypr.tuner.border_size".into(),
            json!(self.hypr.tuner.border_size),
        );
        map.insert(
            "hypr.tuner.blur_size".into(),
            json!(self.hypr.tuner.blur_size),
        );
        map.insert(
            "hypr.tuner.blur_passes".into(),
            json!(self.hypr.tuner.blur_passes),
        );
        map.insert(
            "hypr.tuner.blur_variant".into(),
            json!(self.hypr.tuner.blur_variant),
        );
        map.insert(
            "hypr.tuner.glow_enabled".into(),
            json!(self.hypr.tuner.glow_enabled),
        );
        map.insert(
            "hypr.tuner.animation_speed".into(),
            json!(self.hypr.tuner.animation_speed),
        );
        map.insert("flow.active".into(), json!(self.flow.active));
        map.insert(
            "flow.shader_enabled".into(),
            json!(self.flow.shader_enabled),
        );
        map.insert(
            "flow.pomodoro_minutes".into(),
            json!(self.flow.pomodoro_minutes),
        );
        map.insert("soundscape.enabled".into(), json!(self.soundscape.enabled));
        map.insert(
            "night_light.enabled".into(),
            json!(self.night_light.enabled),
        );
        map.insert(
            "night_light.temperature".into(),
            json!(self.night_light.temperature),
        );
        map.insert(
            "night_light.schedule".into(),
            json!(self.night_light.schedule),
        );
        map.insert(
            "night_light.start_hour".into(),
            json!(self.night_light.start_hour),
        );
        map.insert(
            "night_light.end_hour".into(),
            json!(self.night_light.end_hour),
        );
        map.insert("power.auto_profile".into(), json!(self.power.auto_profile));
        map.insert(
            "power.default_profile".into(),
            json!(self.power.default_profile),
        );
        map.insert(
            "battery.conservation".into(),
            json!(self.battery.conservation),
        );
        map
    }
}

fn non_empty(path: &str, value: &str) -> Result<(), String> {
    if value.trim().is_empty() {
        Err(format!("{path}: value must be non-empty"))
    } else {
        Ok(())
    }
}

// ---------------------------------------------------------------------------
// Flat validation API used by noxd's SettingsStore
// ---------------------------------------------------------------------------

fn expect_string(key: &str, value: &Value) -> Result<String, String> {
    match value {
        Value::String(text) if !text.trim().is_empty() => Ok(text.clone()),
        Value::String(_) => Err(format!("{key}: value must be non-empty")),
        _ => Err(format!("{key}: value must be a string")),
    }
}

fn expect_bool(key: &str, value: &Value) -> Result<bool, String> {
    value
        .as_bool()
        .ok_or_else(|| format!("{key}: value must be a boolean"))
}

fn expect_number(key: &str, value: &Value, min: f64, max: f64) -> Result<f64, String> {
    let Some(number) = value.as_f64() else {
        return Err(format!("{key}: value must be a number"));
    };
    check_range(key, number, min, max)?;
    Ok(number)
}

fn expect_u32(key: &str, value: &Value, min: u32, max: u32) -> Result<u32, String> {
    let Some(number) = value.as_u64() else {
        return Err(format!("{key}: value must be an integer"));
    };
    if number > u32::MAX as u64 {
        return Err(format!("{key}: value out of range {min}–{max}"));
    }
    let number = number as u32;
    if number < min || number > max {
        return Err(format!("{key}: value {number} out of range {min}–{max}"));
    }
    Ok(number)
}

fn expect_enum<T: std::str::FromStr<Err = String> + Copy>(
    key: &str,
    value: &Value,
) -> Result<T, String> {
    let Value::String(text) = value else {
        return Err(format!("{key}: value must be a string"));
    };
    text.parse::<T>()
        .map_err(|message| format!("{key}: {message}"))
}

/// Validate one dotted setting key/value pair.
pub fn validate_setting(key: &str, value: &Value) -> Result<(), String> {
    match key {
        "appearance.profile" => expect_string(key, value).map(|_| ()),
        "appearance.density" => expect_enum::<Density>(key, value).map(|_| ()),
        "appearance.radius" => expect_u32(key, value, 0, 36).map(|_| ()),
        "appearance.glass_mode" => expect_enum::<GlassMode>(key, value).map(|_| ()),
        "appearance.theme_mode" => expect_enum::<ThemeMode>(key, value).map(|_| ()),
        "appearance.theme_variant" => expect_enum::<ThemeVariant>(key, value).map(|_| ()),
        "appearance.locked_palette" => expect_bool(key, value).map(|_| ()),
        "appearance.motion"
        | "appearance.transparency"
        | "ai.provider"
        | "ai.endpoint"
        | "ai.model" => expect_string(key, value).map(|_| ()),
        "shell.reduced_motion"
        | "shell.sound_enabled"
        | "island.enabled"
        | "calendar.sync_enabled"
        | "flow.active"
        | "flow.shader_enabled"
        | "soundscape.enabled"
        | "night_light.enabled"
        | "night_light.schedule"
        | "power.auto_profile"
        | "battery.conservation" => expect_bool(key, value).map(|_| ()),
        "power.default_profile" => expect_enum::<PowerProfileName>(key, value).map(|_| ()),
        "bar.mode" => expect_enum::<BarMode>(key, value).map(|_| ()),
        "bar.layout" => expect_enum::<BarLayout>(key, value).map(|_| ()),
        "animation.speed" => expect_number(key, value, 0.0, 2.0).map(|_| ()),
        "flow.pomodoro_minutes" => expect_u32(key, value, 0, 180).map(|_| ()),
        "night_light.temperature" => expect_u32(key, value, 2500, 6500).map(|_| ()),
        "night_light.start_hour" | "night_light.end_hour" => {
            expect_u32(key, value, 0, 23).map(|_| ())
        }
        "hypr.tuner" => HyprTuner::from_setting_value(value).map(|_| ()),
        key if key.starts_with("hypr.tuner.") => validate_tuner_field(key, value),
        other => Err(format!("unknown setting key: {other}")),
    }
}

fn validate_tuner_field(key: &str, value: &Value) -> Result<(), String> {
    match key {
        "hypr.tuner.gaps_in" => expect_u32(key, value, 0, 40).map(|_| ()),
        "hypr.tuner.gaps_out" => expect_u32(key, value, 0, 80).map(|_| ()),
        "hypr.tuner.rounding" => expect_u32(key, value, 0, 40).map(|_| ()),
        "hypr.tuner.border_size" => expect_u32(key, value, 0, 8).map(|_| ()),
        "hypr.tuner.blur_size" => expect_u32(key, value, 0, 16).map(|_| ()),
        "hypr.tuner.blur_passes" => expect_u32(key, value, 0, 6).map(|_| ()),
        "hypr.tuner.blur_variant" => expect_u32(key, value, 0, 3).map(|_| ()),
        "hypr.tuner.glow_enabled" => expect_bool(key, value).map(|_| ()),
        "hypr.tuner.animation_speed" => expect_number(key, value, 0.2, 2.0).map(|_| ()),
        other => Err(format!("unknown setting key: {other}")),
    }
}

/// True when `key` names a setting known to the schema.
pub fn is_known_setting(key: &str) -> bool {
    matches!(
        key,
        "appearance.profile"
            | "appearance.density"
            | "appearance.radius"
            | "appearance.glass_mode"
            | "appearance.theme_mode"
            | "appearance.theme_variant"
            | "appearance.locked_palette"
            | "appearance.motion"
            | "appearance.transparency"
            | "shell.reduced_motion"
            | "shell.sound_enabled"
            | "bar.mode"
            | "bar.layout"
            | "animation.speed"
            | "island.enabled"
            | "calendar.sync_enabled"
            | "ai.provider"
            | "ai.endpoint"
            | "ai.model"
            | "hypr.tuner"
            | "hypr.tuner.gaps_in"
            | "hypr.tuner.gaps_out"
            | "hypr.tuner.rounding"
            | "hypr.tuner.border_size"
            | "hypr.tuner.blur_size"
            | "hypr.tuner.blur_passes"
            | "hypr.tuner.blur_variant"
            | "hypr.tuner.glow_enabled"
            | "hypr.tuner.animation_speed"
            | "flow.active"
            | "flow.shader_enabled"
            | "flow.pomodoro_minutes"
            | "soundscape.enabled"
            | "night_light.enabled"
            | "night_light.temperature"
            | "night_light.schedule"
            | "night_light.start_hour"
            | "night_light.end_hour"
            | "power.auto_profile"
            | "power.default_profile"
            | "battery.conservation"
    )
}

/// Default value for one setting key.
pub fn default_setting(key: &str) -> Option<Value> {
    let defaults = Settings::default();
    let map = defaults.to_map();
    match key {
        "hypr.tuner.gaps_in"
        | "hypr.tuner.gaps_out"
        | "hypr.tuner.rounding"
        | "hypr.tuner.border_size"
        | "hypr.tuner.blur_size"
        | "hypr.tuner.blur_passes"
        | "hypr.tuner.blur_variant"
        | "hypr.tuner.glow_enabled"
        | "hypr.tuner.animation_speed" => {
            let field = key.strip_prefix("hypr.tuner.")?;
            map.get("hypr.tuner")?.get(field).cloned()
        }
        other => map.get(other).cloned(),
    }
}

/// Default flat settings map seeded into noxd on startup.
pub fn default_settings() -> BTreeMap<String, Value> {
    Settings::default().to_map()
}

/// Alias retained for callers that prefer the typed-document name.
pub fn default_settings_map() -> BTreeMap<String, Value> {
    default_settings()
}

/// JSON Schema (draft 2020-12) for the flat runtime settings map.
pub fn settings_schema() -> Value {
    let defaults = default_settings();
    let mut properties = Map::new();
    let string = |min_length: u32| json!({"type": "string", "minLength": min_length});
    let boolean = || json!({"type": "boolean"});
    let integer = |min: u32, max: u32| json!({"type": "integer", "minimum": min, "maximum": max});
    let number = |min: f64, max: f64| json!({"type": "number", "minimum": min, "maximum": max});
    let enumeration = |values: &[&str]| json!({"type": "string", "enum": values});

    let entries: Vec<(&str, Value)> = vec![
        ("appearance.profile", string(1)),
        (
            "appearance.density",
            enumeration(&Density::ALL.iter().map(|v| v.as_str()).collect::<Vec<_>>()),
        ),
        ("appearance.radius", integer(0, 36)),
        (
            "appearance.glass_mode",
            enumeration(
                &GlassMode::ALL
                    .iter()
                    .map(|v| v.as_str())
                    .collect::<Vec<_>>(),
            ),
        ),
        (
            "appearance.theme_mode",
            enumeration(
                &ThemeMode::ALL
                    .iter()
                    .map(|v| v.as_str())
                    .collect::<Vec<_>>(),
            ),
        ),
        (
            "appearance.theme_variant",
            enumeration(
                &ThemeVariant::ALL
                    .iter()
                    .map(|v| v.as_str())
                    .collect::<Vec<_>>(),
            ),
        ),
        ("appearance.locked_palette", boolean()),
        ("appearance.motion", string(1)),
        ("appearance.transparency", string(1)),
        ("shell.reduced_motion", boolean()),
        ("shell.sound_enabled", boolean()),
        (
            "bar.mode",
            enumeration(&BarMode::ALL.iter().map(|v| v.as_str()).collect::<Vec<_>>()),
        ),
        (
            "bar.layout",
            enumeration(
                &BarLayout::ALL
                    .iter()
                    .map(|v| v.as_str())
                    .collect::<Vec<_>>(),
            ),
        ),
        ("animation.speed", number(0.0, 2.0)),
        ("island.enabled", boolean()),
        ("calendar.sync_enabled", boolean()),
        ("ai.provider", string(1)),
        ("ai.endpoint", string(1)),
        ("ai.model", string(1)),
        (
            "hypr.tuner",
            json!({
                "type": ["object", "string"],
                "description": "Live Hyprland tuner snapshot (object, or JSON-encoded object from QML)",
                "properties": {
                    "gaps_in": integer(0, 40),
                    "gaps_out": integer(0, 80),
                    "rounding": integer(0, 40),
                    "border_size": integer(0, 8),
                    "blur_size": integer(0, 16),
                    "blur_passes": integer(0, 6),
                    "blur_variant": integer(0, 3),
                    "glow_enabled": boolean(),
                    "animation_speed": number(0.2, 2.0)
                },
                "additionalProperties": false,
                "default": defaults.get("hypr.tuner").cloned().unwrap_or(Value::Null)
            }),
        ),
        ("hypr.tuner.gaps_in", integer(0, 40)),
        ("hypr.tuner.gaps_out", integer(0, 80)),
        ("hypr.tuner.rounding", integer(0, 40)),
        ("hypr.tuner.border_size", integer(0, 8)),
        ("hypr.tuner.blur_size", integer(0, 16)),
        ("hypr.tuner.blur_passes", integer(0, 6)),
        ("hypr.tuner.blur_variant", integer(0, 3)),
        ("hypr.tuner.glow_enabled", boolean()),
        ("hypr.tuner.animation_speed", number(0.2, 2.0)),
        ("flow.active", boolean()),
        ("flow.shader_enabled", boolean()),
        ("flow.pomodoro_minutes", integer(0, 180)),
        ("soundscape.enabled", boolean()),
        ("night_light.enabled", boolean()),
        ("night_light.temperature", integer(2500, 6500)),
        ("night_light.schedule", boolean()),
        ("night_light.start_hour", integer(0, 23)),
        ("night_light.end_hour", integer(0, 23)),
        ("power.auto_profile", boolean()),
        (
            "power.default_profile",
            enumeration(
                &PowerProfileName::ALL
                    .iter()
                    .map(|v| v.as_str())
                    .collect::<Vec<_>>(),
            ),
        ),
        ("battery.conservation", boolean()),
    ];
    for (key, mut schema) in entries {
        if let (Some(default), Some(object)) = (defaults.get(key), schema.as_object_mut()) {
            object.insert("default".into(), default.clone());
        }
        properties.insert(key.into(), schema);
    }

    json!({
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "$id": "https://noxflow.local/schemas/settings.v1.json",
        "title": "NoxFlow Runtime Settings",
        "description": "Validated runtime settings persisted by noxd. Keys are dotted paths matching the flat settings map.",
        "type": "object",
        "additionalProperties": false,
        "properties": Value::Object(properties),
        "x-defaults": Value::Object(defaults.into_iter().collect()),
    })
}

pub fn settings_schema_json() -> String {
    serde_json::to_string_pretty(&settings_schema()).unwrap_or_else(|_| "{}".into())
}

/// Aliases used by different parts of the toolchain.
pub fn schema_for_settings() -> Value {
    settings_schema()
}

pub fn settings_json_schema() -> Value {
    settings_schema()
}

/// Validate an entire flat settings map, returning every failure.
pub fn validate_settings_map(map: &BTreeMap<String, Value>) -> Result<(), Vec<ConfigError>> {
    let mut errors = Vec::new();
    for (key, value) in map {
        if let Err(message) = validate_setting(key, value) {
            let path = key.clone();
            let message = message
                .strip_prefix(&format!("{key}: "))
                .unwrap_or(&message)
                .to_owned();
            errors.push(ConfigError::validation(path, message));
        }
    }
    if errors.is_empty() {
        Ok(())
    } else {
        Err(errors)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn defaults_validate_and_cover_every_schema_property() {
        let settings = Settings::default();
        settings.validate().expect("defaults must validate");
        let map = settings.to_map();
        for key in map.keys() {
            assert!(is_known_setting(key), "{key} must be known");
            validate_setting(key, &map[key]).unwrap_or_else(|e| panic!("{key}: {e}"));
        }
        let schema = settings_schema();
        let properties = schema["properties"].as_object().unwrap();
        for key in properties.keys() {
            assert!(map.contains_key(key), "schema key {key} has no default");
        }
    }

    #[test]
    fn rejects_invalid_enums_and_ranges() {
        assert!(validate_setting("appearance.glass_mode", &json!("plasma")).is_err());
        assert!(validate_setting("appearance.glass_mode", &json!("frosted")).is_ok());
        assert!(validate_setting("appearance.radius", &json!(37)).is_err());
        assert!(validate_setting("appearance.theme_variant", &json!("vibrant")).is_ok());
        assert!(validate_setting("bar.layout", &json!("rail")).is_ok());
        assert!(validate_setting("bar.mode", &json!("auto-hide")).is_ok());
        assert!(validate_setting("flow.pomodoro_minutes", &json!(25)).is_ok());
        assert!(validate_setting("flow.pomodoro_minutes", &json!(181)).is_err());
        assert!(validate_setting("night_light.temperature", &json!(2000)).is_err());
        assert!(validate_setting("power.auto_profile", &json!(true)).is_ok());
        assert!(validate_setting("power.auto_profile", &json!("yes")).is_err());
        assert!(validate_setting("power.default_profile", &json!("balanced")).is_ok());
        assert!(validate_setting("power.default_profile", &json!("power-saver")).is_ok());
        assert!(validate_setting("power.default_profile", &json!("turbo")).is_err());
        assert!(validate_setting("battery.conservation", &json!(true)).is_ok());
    }

    #[test]
    fn hypr_tuner_accepts_object_and_qml_json_string() {
        let object = json!({
            "gaps_in": 8,
            "gaps_out": 16,
            "rounding": 18,
            "border_size": 2,
            "blur_size": 5,
            "blur_passes": 3,
            "blur_variant": 2,
            "glow_enabled": true,
            "animation_speed": 1.25
        });
        validate_setting("hypr.tuner", &object).unwrap();
        validate_setting("hypr.tuner", &Value::String(object.to_string())).unwrap();
        validate_setting("hypr.tuner.rounding", &json!(20)).unwrap();
        assert!(validate_setting("hypr.tuner.rounding", &json!(99)).is_err());
        let mut bad = object;
        bad["animation_speed"] = json!(9.0);
        assert!(validate_setting("hypr.tuner", &bad).is_err());
    }

    #[test]
    fn schema_exposes_contract_sections() {
        let schema = settings_schema();
        let properties = schema["properties"].as_object().unwrap();
        for key in [
            "appearance.glass_mode",
            "appearance.theme_mode",
            "appearance.theme_variant",
            "appearance.locked_palette",
            "bar.layout",
            "hypr.tuner",
            "flow.active",
            "flow.shader_enabled",
            "flow.pomodoro_minutes",
            "soundscape.enabled",
            "shell.sound_enabled",
        ] {
            assert!(properties.contains_key(key), "missing schema key {key}");
        }
    }
}
