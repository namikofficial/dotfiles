//! Persisted runtime settings with atomic writes and schema validation.
//!
//! Settings are stored as JSON at `$XDG_STATE_HOME/noxflow/settings.json`.
//! The schema and defaults live in `noxflow-config::settings`; this store
//! seeds every default key on startup and atomically replaces the file with
//! `0600` permissions on every write.

use noxflow_config::settings::{self, validate_setting};
use noxflow_ipc::{ErrorCode, IpcError};
use serde_json::Value;
use std::{
    collections::BTreeMap,
    fs,
    io::{self, Write},
    os::unix::fs::{OpenOptionsExt, PermissionsExt},
    path::{Path, PathBuf},
    sync::{Arc, Mutex, MutexGuard},
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Clone)]
pub struct SettingsStore {
    path: PathBuf,
    #[allow(dead_code)]
    secrets_path: PathBuf,
    settings: Arc<Mutex<BTreeMap<String, Value>>>,
}

impl SettingsStore {
    pub fn new(state_dir: &Path) -> Self {
        Self {
            path: state_dir.join("settings.json"),
            secrets_path: state_dir.join("secrets.json"),
            settings: Arc::new(Mutex::new(BTreeMap::new())),
        }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    fn lock(&self) -> MutexGuard<'_, BTreeMap<String, Value>> {
        self.settings
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    /// Load settings from disk and seed every missing default. The seeded
    /// file is persisted atomically so subscribers and restarts observe the
    /// same canonical map.
    pub fn load(&self) -> BTreeMap<String, Value> {
        let defaults = settings::default_settings();
        let mut loaded = BTreeMap::new();
        let mut changed = false;
        match fs::read_to_string(&self.path) {
            Ok(content) => match serde_json::from_str::<BTreeMap<String, Value>>(&content) {
                Ok(map) => loaded = map,
                Err(_) => changed = true,
            },
            Err(error) if error.kind() == io::ErrorKind::NotFound => changed = true,
            Err(_) => changed = true,
        }
        let mut settings = defaults;
        for (key, value) in loaded {
            // Preserve persisted values that still satisfy the schema; drop
            // stale keys so a removed setting cannot be re-served forever.
            if settings::is_known_setting(&key) && validate_setting(&key, &value).is_ok() {
                settings.insert(key, value);
            } else {
                changed = true;
            }
        }
        if settings.len() != settings::default_settings().len() {
            changed = true;
        }
        *self.lock() = settings.clone();
        if changed || !self.path.exists() {
            if let Err(error) = self.save() {
                eprintln!("noxd: failed to seed settings: {error}");
            }
        }
        settings
    }

    /// Get a single setting value.
    pub fn get(&self, key: &str) -> Result<Value, IpcError> {
        if !settings::is_known_setting(key) {
            return Err(IpcError {
                code: ErrorCode::UnknownSetting,
                message: format!("unknown setting key: {key}"),
                details: BTreeMap::new(),
            });
        }
        self.lock().get(key).cloned().ok_or_else(|| IpcError {
            code: ErrorCode::UnknownSetting,
            message: format!("unknown setting: {key}"),
            details: BTreeMap::new(),
        })
    }

    /// Get all settings.
    pub fn get_all(&self) -> BTreeMap<String, Value> {
        self.lock().clone()
    }

    /// Set a setting value with validation.
    /// Returns (old_value, new_value) on success.
    pub fn set(&self, key: &str, value: Value) -> Result<(Option<Value>, Value), IpcError> {
        if !settings::is_known_setting(key) {
            return Err(IpcError {
                code: ErrorCode::UnknownSetting,
                message: format!("unknown setting key: {key}"),
                details: BTreeMap::new(),
            });
        }
        validate_setting(key, &value).map_err(|msg| IpcError {
            code: ErrorCode::InvalidParams,
            message: format!("invalid value for {key}: {msg}"),
            details: BTreeMap::new(),
        })?;

        let old = self.lock().insert(key.to_owned(), value.clone());
        if let Err(error) = self.save() {
            eprintln!("noxd: failed to persist settings: {error}");
        }
        Ok((old, value))
    }

    /// Atomically write settings to disk with private permissions.
    pub fn save(&self) -> io::Result<()> {
        let content = {
            let settings = self.lock();
            serde_json::to_string_pretty(&*settings)?
        };
        let parent = self
            .path
            .parent()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "settings path has no parent"))?;
        fs::create_dir_all(parent)?;
        let _ = fs::set_permissions(parent, fs::Permissions::from_mode(0o700));
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|duration| duration.as_nanos())
            .unwrap_or(0);
        let tmp_path = self.path.with_file_name(format!(
            ".{}.tmp-{}-{}",
            self.path
                .file_name()
                .map(|name| name.to_string_lossy().into_owned())
                .unwrap_or_else(|| "settings.json".into()),
            std::process::id(),
            nonce
        ));
        let result = (|| -> io::Result<()> {
            let mut tmp = fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(&tmp_path)?;
            tmp.set_permissions(fs::Permissions::from_mode(0o600))?;
            tmp.write_all(content.as_bytes())?;
            tmp.sync_all()?;
            fs::rename(&tmp_path, &self.path)?;
            fs::set_permissions(&self.path, fs::Permissions::from_mode(0o600))?;
            fs::File::open(parent)?.sync_all()?;
            Ok(())
        })();
        if result.is_err() {
            let _ = fs::remove_file(&tmp_path);
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use tempfile::tempdir;

    #[test]
    fn load_missing_settings_seeds_defaults() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        let settings = store.load();
        assert_eq!(
            settings.get("appearance.profile"),
            Some(&json!("material-expressive"))
        );
        assert_eq!(settings.get("appearance.glass_mode"), Some(&json!("liquid")));
        assert_eq!(settings.get("bar.layout"), Some(&json!("pills")));
        assert!(settings.contains_key("hypr.tuner"));
        assert!(settings.contains_key("flow.active"));
        assert_eq!(settings.get("soundscape.enabled"), Some(&json!(true)));
        assert!(store.path().exists());
        assert_eq!(
            fs::metadata(store.path()).unwrap().permissions().mode() & 0o777,
            0o600
        );
    }

    #[test]
    fn set_and_get_round_trip() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();

        store
            .set("appearance.profile", Value::String("material-oled".into()))
            .unwrap();
        assert_eq!(
            store.get("appearance.profile").unwrap(),
            Value::String("material-oled".into())
        );
    }

    #[test]
    fn invalid_setting_key_is_rejected() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();

        let err = store
            .set("nonexistent", Value::String("x".into()))
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::UnknownSetting);
    }

    #[test]
    fn invalid_density_is_rejected() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();

        let err = store
            .set("appearance.density", Value::String("ultra".into()))
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::InvalidParams);
    }

    #[test]
    fn invalid_radius_is_rejected() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();

        let err = store
            .set("appearance.radius", serde_json::json!(99))
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::InvalidParams);
    }

    #[test]
    fn glass_mode_and_theme_variant_are_validated() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();

        store
            .set("appearance.glass_mode", json!("frosted"))
            .unwrap();
        assert!(store
            .set("appearance.glass_mode", json!("plasma"))
            .is_err());
        store
            .set("appearance.theme_variant", json!("vibrant"))
            .unwrap();
        assert!(store
            .set("appearance.theme_variant", json!("neon"))
            .is_err());
        store.set("appearance.theme_mode", json!("light")).unwrap();
        store
            .set("appearance.locked_palette", Value::Bool(true))
            .unwrap();
        store.set("bar.layout", json!("rail")).unwrap();
        store.set("flow.active", Value::Bool(true)).unwrap();
        store.set("flow.pomodoro_minutes", json!(50)).unwrap();
        assert!(store.set("flow.pomodoro_minutes", json!(999)).is_err());
        store.set("soundscape.enabled", Value::Bool(false)).unwrap();
    }

    #[test]
    fn hypr_tuner_accepts_qml_json_string_and_rejects_out_of_range() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();

        let snapshot = json!({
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
        store
            .set("hypr.tuner", Value::String(snapshot.to_string()))
            .unwrap();
        assert!(store.set("hypr.tuner", json!({"rounding": 400})).is_err());
        store.set("hypr.tuner.rounding", json!(22)).unwrap();
    }

    #[test]
    fn settings_survive_reload() {
        let dir = tempdir().unwrap();
        {
            let store = SettingsStore::new(dir.path());
            store.load();
            store
                .set("bar.mode", Value::String("compact".into()))
                .unwrap();
        }
        {
            let store = SettingsStore::new(dir.path());
            let loaded = store.load();
            assert_eq!(loaded.get("bar.mode").unwrap(), "compact");
            // Unmodified defaults remain present after a partial write.
            assert!(loaded.contains_key("appearance.radius"));
        }
    }

    #[test]
    fn get_all_returns_all_settings() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();
        store
            .set("shell.reduced_motion", Value::Bool(true))
            .unwrap();
        store.set("island.enabled", Value::Bool(false)).unwrap();
        let all = store.get_all();
        assert_eq!(all.get("shell.reduced_motion").unwrap(), true);
        assert_eq!(all.get("island.enabled").unwrap(), false);
    }

    #[test]
    fn stale_unknown_keys_are_dropped_on_load() {
        let dir = tempdir().unwrap();
        fs::write(
            dir.path().join("settings.json"),
            r#"{"appearance.radius": 20, "legacy.gone": true}"#,
        )
        .unwrap();
        let store = SettingsStore::new(dir.path());
        let loaded = store.load();
        assert_eq!(loaded.get("appearance.radius"), Some(&json!(20)));
        assert!(!loaded.contains_key("legacy.gone"));
    }

    #[test]
    fn poisoned_mutex_is_recovered() {
        let dir = tempdir().unwrap();
        let store = SettingsStore::new(dir.path());
        store.load();
        let map = Arc::clone(&store.settings);
        let _ = std::thread::spawn(move || {
            let _guard = map.lock().unwrap();
            panic!("poison settings mutex");
        })
        .join();
        assert!(store.get("appearance.profile").is_ok());
        store.set("appearance.radius", json!(16)).unwrap();
    }
}
