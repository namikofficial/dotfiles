//! Battery, AC, power-profile, and charge-limit provider.
//!
//! Battery state is read from UPower over the system D-Bus. Power profiles
//! use power-profiles-daemon's D-Bus interface when it is available, and the
//! provider owns the AC/battery profile automation that used to live in an
//! external 30-second watcher script. Charge limits use the standard sysfs
//! battery threshold attributes when the hardware exposes them. The provider
//! is deliberately observational about suspend/shutdown: it never requests
//! either.

use crate::{settings::SettingsStore, EventBus, ProviderEvent};
use noxflow_ipc::{ProviderState, ProviderStatus};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, HashMap},
    fs::{self, OpenOptions},
    io::{self, Write},
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc,
    },
    thread,
    time::{Duration, Instant},
};
use zbus::{
    blocking::{Connection, Proxy},
    zvariant::{OwnedObjectPath, OwnedValue},
};

pub const PROVIDER: &str = "power";
pub const CONSERVATION_PERCENT: u8 = 80;
const UPOWER_SERVICE: &str = "org.freedesktop.UPower";
const UPOWER_PATH: &str = "/org/freedesktop/UPower";
const UPOWER_INTERFACE: &str = "org.freedesktop.UPower";
const DEVICE_INTERFACE: &str = "org.freedesktop.UPower.Device";
const DISPLAY_DEVICE: &str = "/org/freedesktop/UPower/devices/DisplayDevice";
const AC_DEVICE: &str = "/org/freedesktop/UPower/devices/line_power_AC";
const PROFILE_SERVICE: &str = "org.freedesktop.UPower.PowerProfiles";
const PROFILE_PATH: &str = "/org/freedesktop/UPower/PowerProfiles";
const PROFILE_INTERFACE: &str = "org.freedesktop.UPower.PowerProfiles";
const BATTERY_TYPE: u32 = 2;
const LINE_POWER_TYPE: u32 = 1;
const CHARGE_LIMIT_FILES: [&str; 2] = ["charge_control_end_threshold", "charge_stop_threshold"];
const POLL_INTERVAL: Duration = Duration::from_secs(2);
const COMMAND_TIMEOUT: Duration = Duration::from_secs(10);

#[derive(Debug, Clone, PartialEq)]
pub struct PowerProfile {
    pub name: String,
    pub driver: Option<String>,
    pub degraded: Option<bool>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RawPowerSnapshot {
    pub battery_present: bool,
    pub percentage: Option<f64>,
    pub charging_state: String,
    pub time_to_empty_seconds: Option<u64>,
    pub time_to_full_seconds: Option<u64>,
    pub health_percentage: Option<f64>,
    pub ac_online: Option<bool>,
    pub warning_level: u32,
    pub active_profile: Option<String>,
    pub available_profiles: Vec<PowerProfile>,
    pub profiles_available: bool,
    pub charge_limit: Option<u8>,
    pub charge_limit_supported: bool,
    pub charge_limit_writable: bool,
}

impl Default for RawPowerSnapshot {
    fn default() -> Self {
        Self {
            battery_present: false,
            percentage: None,
            charging_state: "unknown".into(),
            time_to_empty_seconds: None,
            time_to_full_seconds: None,
            health_percentage: None,
            ac_online: None,
            warning_level: 0,
            active_profile: None,
            available_profiles: Vec::new(),
            profiles_available: false,
            charge_limit: None,
            charge_limit_supported: false,
            charge_limit_writable: false,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum WarningTransition {
    Low,
    Critical,
}

#[derive(Debug, Default)]
struct WarningTracker {
    last_level: u32,
}

impl WarningTracker {
    fn transition(&mut self, snapshot: &RawPowerSnapshot) -> Option<WarningTransition> {
        let previous = self.last_level;
        self.last_level = if snapshot.battery_present && snapshot.ac_online != Some(true) {
            snapshot.warning_level
        } else {
            1
        };
        if previous == self.last_level {
            return None;
        }
        match self.last_level {
            3 => Some(WarningTransition::Low),
            4 | 5 => Some(WarningTransition::Critical),
            _ => None,
        }
    }
}

impl RawPowerSnapshot {
    pub fn snapshot(&self, status: ProviderStatus) -> ProviderState {
        let warning_name = warning_name(self.warning_level);
        let critical = matches!(self.warning_level, 4 | 5);
        let data = BTreeMap::from([
            ("battery_present".into(), json!(self.battery_present)),
            ("percentage".into(), option_json(self.percentage)),
            ("charging_state".into(), json!(self.charging_state)),
            (
                "time_to_empty_seconds".into(),
                option_json(self.time_to_empty_seconds),
            ),
            (
                "time_to_full_seconds".into(),
                option_json(self.time_to_full_seconds),
            ),
            (
                "health_percentage".into(),
                option_json(self.health_percentage),
            ),
            ("ac_online".into(), option_json(self.ac_online)),
            ("warning_level".into(), json!(warning_name)),
            ("warning_level_code".into(), json!(self.warning_level)),
            ("critical".into(), json!(critical)),
            (
                "active_profile".into(),
                option_json(self.active_profile.as_deref()),
            ),
            (
                "available_profiles".into(),
                json!(self
                    .available_profiles
                    .iter()
                    .map(|profile| {
                        json!({
                            "name": profile.name,
                            "driver": profile.driver,
                            "degraded": profile.degraded,
                        })
                    })
                    .collect::<Vec<_>>()),
            ),
            ("profiles_available".into(), json!(self.profiles_available)),
            ("charge_limit".into(), option_json(self.charge_limit)),
            (
                "charge_limit_supported".into(),
                json!(self.charge_limit_supported),
            ),
            (
                "charge_limit_writable".into(),
                json!(self.charge_limit_writable),
            ),
        ]);
        ProviderState {
            provider: PROVIDER.into(),
            status,
            data,
        }
    }
}

fn option_json<T: serde::Serialize>(value: T) -> Value {
    serde_json::to_value(value).unwrap_or(Value::Null)
}

fn warning_name(level: u32) -> &'static str {
    match level {
        1 => "none",
        2 => "discharging",
        3 => "low",
        4 => "critical",
        5 => "action",
        _ => "unknown",
    }
}

#[derive(Debug, Clone)]
pub enum CommandRequest {
    SetProfile(String),
    SetChargeLimit(u8),
    Refresh,
    Reload,
}

#[derive(Clone)]
pub struct Control {
    sender: mpsc::Sender<(CommandRequest, mpsc::Sender<io::Result<()>>)>,
}

impl Control {
    fn send(&self, command: CommandRequest) -> io::Result<()> {
        let (reply, receiver) = mpsc::channel();
        self.sender
            .send((command, reply))
            .map_err(|_| io::Error::new(io::ErrorKind::BrokenPipe, "power provider stopped"))?;
        receiver
            .recv_timeout(COMMAND_TIMEOUT)
            .map_err(|_| io::Error::new(io::ErrorKind::TimedOut, "power action timed out"))?
    }

    pub fn set_profile(&self, profile: String) -> io::Result<()> {
        self.send(CommandRequest::SetProfile(profile))
    }

    pub fn set_charge_limit(&self, percent: u8) -> io::Result<()> {
        self.send(CommandRequest::SetChargeLimit(percent))
    }

    pub fn refresh(&self) -> io::Result<()> {
        self.send(CommandRequest::Refresh)
    }

    /// Re-evaluate profile automation after `power.*` settings change.
    pub fn reload(&self) -> io::Result<()> {
        self.send(CommandRequest::Reload)
    }
}

pub fn start(
    bus: EventBus,
    stop: Arc<AtomicBool>,
    settings: SettingsStore,
) -> (thread::JoinHandle<()>, Control) {
    let (sender, receiver) = mpsc::channel();
    let control = Control { sender };
    let thread = thread::spawn(move || run(bus, stop, settings, receiver));
    (thread, control)
}

fn run(
    bus: EventBus,
    stop: Arc<AtomicBool>,
    settings: SettingsStore,
    receiver: mpsc::Receiver<(CommandRequest, mpsc::Sender<io::Result<()>>)>,
) {
    let mut connection: Option<Connection> = Connection::system().ok();
    let mut previous: Option<RawPowerSnapshot> = None;
    let mut warnings = WarningTracker::default();
    let mut manual_override = false;
    let mut apply_default = true;
    let mut last_auto: Option<(bool, String)> = None;
    let mut last_ac: Option<Option<bool>> = None;
    let mut next_poll = Instant::now();

    while !stop.load(Ordering::Relaxed) {
        // Wait until the next poll deadline, waking immediately for a command.
        let wait = next_poll.saturating_duration_since(Instant::now());
        if !wait.is_zero() {
            match receiver.recv_timeout(wait) {
                Ok((command, reply)) => match command {
                    CommandRequest::SetProfile(profile) => {
                        if connection.is_none() {
                            connection = Connection::system().ok();
                        }
                        let result = match connection.as_ref() {
                            Some(connection) => set_profile(connection, &profile),
                            None => Err(io::Error::new(
                                io::ErrorKind::NotConnected,
                                "system D-Bus is unavailable",
                            )),
                        };
                        if result.is_ok() {
                            // An explicit choice sticks until the next AC transition.
                            manual_override = true;
                            apply_default = false;
                        } else if let Err(error) = &result {
                            publish_action_failure(&bus, "set_profile", error, previous.as_ref());
                        }
                        let _ = reply.send(result);
                    }
                    CommandRequest::SetChargeLimit(percent) => {
                        let result = write_charge_limit(percent);
                        if let Err(error) = &result {
                            publish_action_failure(
                                &bus,
                                "set_charge_limit",
                                error,
                                previous.as_ref(),
                            );
                        }
                        let _ = reply.send(result);
                    }
                    CommandRequest::Refresh => {
                        let _ = reply.send(Ok(()));
                    }
                    CommandRequest::Reload => {
                        manual_override = false;
                        apply_default = true;
                        let _ = reply.send(Ok(()));
                    }
                },
                Err(mpsc::RecvTimeoutError::Timeout) => {}
                Err(mpsc::RecvTimeoutError::Disconnected) => return,
            }
        }

        if stop.load(Ordering::Relaxed) {
            break;
        }
        if connection.is_none() {
            connection = Connection::system().ok();
        }
        let poll_result = match connection.as_ref() {
            Some(connection) => read_snapshot(connection),
            None => Err(io::Error::new(
                io::ErrorKind::NotConnected,
                "system D-Bus is unavailable",
            )),
        };

        match poll_result {
            Ok(mut snapshot) => {
                let auto_profile = settings
                    .get("power.auto_profile")
                    .ok()
                    .and_then(|value| value.as_bool())
                    .unwrap_or(true);
                let default_profile = settings
                    .get("power.default_profile")
                    .ok()
                    .and_then(|value| value.as_str().map(str::to_owned))
                    .unwrap_or_else(|| "balanced".into());
                let config = (auto_profile, default_profile.clone());
                if last_auto.as_ref() != Some(&config) {
                    last_auto = Some(config);
                    manual_override = false;
                    apply_default = true;
                }

                let ac = snapshot.ac_online;
                let ac_changed = last_ac.is_some_and(|previous| previous != ac);
                if ac_changed && auto_profile {
                    manual_override = false;
                }
                last_ac = Some(ac);

                if !manual_override && snapshot.profiles_available {
                    let desired = if auto_profile {
                        Some(if ac == Some(true) {
                            "performance"
                        } else {
                            "power-saver"
                        })
                    } else if apply_default {
                        Some(default_profile.as_str())
                    } else {
                        None
                    };
                    if let Some(desired) = desired {
                        let profile_available = snapshot.available_profiles.is_empty()
                            || snapshot
                                .available_profiles
                                .iter()
                                .any(|profile| profile.name == desired);
                        if profile_available && snapshot.active_profile.as_deref() != Some(desired)
                        {
                            if let Some(active_connection) = connection.as_ref() {
                                match set_profile(active_connection, desired) {
                                    Ok(()) => {
                                        if let Ok(updated) = read_snapshot(active_connection) {
                                            snapshot = updated;
                                        } else {
                                            snapshot.active_profile = Some(desired.to_string());
                                        }
                                    }
                                    Err(error) => {
                                        publish_action_failure(
                                            &bus,
                                            "set_profile",
                                            &error,
                                            Some(&snapshot),
                                        );
                                    }
                                }
                            }
                        }
                        if !auto_profile {
                            apply_default = false;
                        }
                    }
                }

                let changed = previous.as_ref() != Some(&snapshot);
                let status = if snapshot.profiles_available {
                    ProviderStatus::Available
                } else {
                    ProviderStatus::Degraded
                };
                if changed {
                    let _ = bus.publish(PowerEvent {
                        event_type: "state_changed".into(),
                        data: changed_data(&snapshot),
                        snapshot: snapshot.snapshot(status.clone()),
                    });
                } else {
                    let _ = bus.update_snapshot(snapshot.snapshot(status.clone()));
                }
                if let Some(transition) = warnings.transition(&snapshot) {
                    let event_type = match transition {
                        WarningTransition::Low => "battery_low",
                        WarningTransition::Critical => "battery_critical",
                    };
                    let _ = bus.publish(PowerEvent {
                        event_type: event_type.into(),
                        data: warning_data(&snapshot),
                        snapshot: snapshot.snapshot(status),
                    });
                }
                previous = Some(snapshot);
            }
            Err(_) => {
                connection = None;
                let snapshot = RawPowerSnapshot::default();
                let _ = bus.update_snapshot(snapshot.snapshot(ProviderStatus::Unavailable));
                previous = None;
                warnings = WarningTracker::default();
            }
        }
        next_poll = Instant::now() + POLL_INTERVAL;
    }
}

fn changed_data(snapshot: &RawPowerSnapshot) -> BTreeMap<String, Value> {
    // Send the complete state so profile availability, health, charge limits
    // and timers cannot go stale in the shell's merged snapshot cache.
    snapshot.snapshot(ProviderStatus::Available).data
}

fn warning_data(snapshot: &RawPowerSnapshot) -> BTreeMap<String, Value> {
    BTreeMap::from([
        (
            "warning_level".into(),
            json!(warning_name(snapshot.warning_level)),
        ),
        ("percentage".into(), option_json(snapshot.percentage)),
        (
            "critical".into(),
            json!(matches!(snapshot.warning_level, 4 | 5)),
        ),
    ])
}

#[derive(Debug, Clone)]
struct PowerEvent {
    event_type: String,
    data: BTreeMap<String, Value>,
    snapshot: ProviderState,
}

impl ProviderEvent for PowerEvent {
    fn provider(&self) -> &str {
        PROVIDER
    }
    fn event_type(&self) -> &str {
        &self.event_type
    }
    fn data(&self) -> BTreeMap<String, Value> {
        self.data.clone()
    }
    fn snapshot(&self) -> ProviderState {
        self.snapshot.clone()
    }
}

fn publish_action_failure(
    bus: &EventBus,
    action: &str,
    error: &io::Error,
    snapshot: Option<&RawPowerSnapshot>,
) {
    let fallback = RawPowerSnapshot::default();
    let snapshot = snapshot.unwrap_or(&fallback);
    let status = if snapshot.profiles_available {
        ProviderStatus::Available
    } else {
        ProviderStatus::Degraded
    };
    let data = BTreeMap::from([
        ("action".into(), json!(action)),
        ("message".into(), json!(error.to_string())),
    ]);
    let _ = bus.publish(PowerEvent {
        event_type: "action_failed".into(),
        data,
        snapshot: snapshot.snapshot(status),
    });
}

fn read_snapshot(connection: &Connection) -> io::Result<RawPowerSnapshot> {
    let display = Proxy::new(connection, UPOWER_SERVICE, DISPLAY_DEVICE, DEVICE_INTERFACE)
        .map_err(io::Error::other)?;
    let battery_present: u32 = display.get_property("Type").map_err(io::Error::other)?;
    let battery_present = battery_present == BATTERY_TYPE;

    let mut ac_online = None;
    let mut health_percentage = None;
    if let Ok(manager) = Proxy::new(connection, UPOWER_SERVICE, UPOWER_PATH, UPOWER_INTERFACE) {
        let devices: zbus::Result<Vec<OwnedObjectPath>> = manager.call("EnumerateDevices", &());
        if let Ok(devices) = devices {
            for path in devices {
                let Ok(device) =
                    Proxy::new(connection, UPOWER_SERVICE, path.as_str(), DEVICE_INTERFACE)
                else {
                    continue;
                };
                let Ok(device_type) = device.get_property::<u32>("Type") else {
                    continue;
                };
                if device_type == LINE_POWER_TYPE && ac_online.is_none() {
                    ac_online = device.get_property::<bool>("Online").ok();
                } else if device_type == BATTERY_TYPE && health_percentage.is_none() {
                    // DisplayDevice reports Capacity as 0; the real battery
                    // device carries the actual health percentage.
                    health_percentage = device.get_property::<f64>("Capacity").ok();
                }
            }
        }
    }
    if ac_online.is_none() {
        ac_online = Proxy::new(connection, UPOWER_SERVICE, AC_DEVICE, DEVICE_INTERFACE)
            .ok()
            .and_then(|proxy| proxy.get_property::<bool>("Online").ok());
    }

    let (charge_limit, charge_limit_supported, charge_limit_writable) = read_charge_limit();
    let mut snapshot = RawPowerSnapshot {
        battery_present,
        ac_online,
        health_percentage,
        charge_limit,
        charge_limit_supported,
        charge_limit_writable,
        ..Default::default()
    };
    if battery_present {
        snapshot.percentage = display.get_property("Percentage").ok();
        snapshot.charging_state = display
            .get_property::<u32>("State")
            .map(|state| charging_state(state).into())
            .unwrap_or_else(|_| "unknown".into());
        snapshot.time_to_empty_seconds = positive_seconds(display.get_property("TimeToEmpty").ok());
        snapshot.time_to_full_seconds = positive_seconds(display.get_property("TimeToFull").ok());
        snapshot.warning_level = display.get_property("WarningLevel").unwrap_or(0);
    }
    if let Ok(profile_proxy) =
        Proxy::new(connection, PROFILE_SERVICE, PROFILE_PATH, PROFILE_INTERFACE)
    {
        snapshot.active_profile = profile_proxy.get_property("ActiveProfile").ok();
        if let Ok(profiles) =
            profile_proxy.get_property::<Vec<HashMap<String, OwnedValue>>>("Profiles")
        {
            snapshot.available_profiles = profiles.into_iter().filter_map(profile).collect();
            snapshot.profiles_available = true;
        }
    }
    Ok(snapshot)
}

fn set_profile(connection: &Connection, profile: &str) -> io::Result<()> {
    let proxy = Proxy::new(connection, PROFILE_SERVICE, PROFILE_PATH, PROFILE_INTERFACE)
        .map_err(io::Error::other)?;
    proxy
        .set_property("ActiveProfile", profile)
        .map_err(|error| {
            io::Error::other(format!(
                "power-profiles-daemon rejected profile '{profile}': {error}"
            ))
        })
}

fn charge_limit_path() -> Option<PathBuf> {
    let entries = fs::read_dir("/sys/class/power_supply").ok()?;
    let mut directories: Vec<PathBuf> = entries.flatten().map(|entry| entry.path()).collect();
    directories.sort();
    for directory in directories {
        for file in CHARGE_LIMIT_FILES {
            let candidate = directory.join(file);
            if candidate.exists() {
                return Some(candidate);
            }
        }
    }
    None
}

fn read_charge_limit() -> (Option<u8>, bool, bool) {
    let Some(path) = charge_limit_path() else {
        return (None, false, false);
    };
    let percent = fs::read_to_string(&path)
        .ok()
        .and_then(|text| text.trim().parse::<u8>().ok());
    // Opening write-only checks permission without altering the threshold.
    let writable = OpenOptions::new().write(true).open(&path).is_ok();
    (percent, true, writable)
}

fn write_charge_limit(percent: u8) -> io::Result<()> {
    if !(1..=100).contains(&percent) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            format!("charge limit {percent} is out of range 1-100"),
        ));
    }
    let path = charge_limit_path().ok_or_else(|| {
        io::Error::new(
            io::ErrorKind::Unsupported,
            "this battery does not expose a charge limit control",
        )
    })?;
    let mut file = OpenOptions::new().write(true).open(&path).map_err(|error| {
        io::Error::new(
            error.kind(),
            format!(
                "cannot set charge limit on {}: {error}; run setup/install-charge-limit-udev.sh once so the desktop user can write it",
                path.display()
            ),
        )
    })?;
    file.write_all(format!("{percent}\n").as_bytes())?;
    file.flush()
}

fn profile(values: HashMap<String, OwnedValue>) -> Option<PowerProfile> {
    let name = values.get("Profile")?.downcast_ref::<String>().ok()?;
    let driver = values
        .get("Driver")
        .and_then(|value| value.downcast_ref::<String>().ok());
    let degraded = values
        .get("Degraded")
        .and_then(|value| value.downcast_ref::<bool>().ok());
    Some(PowerProfile {
        name,
        driver,
        degraded,
    })
}

fn positive_seconds(value: Option<u64>) -> Option<u64> {
    value.filter(|seconds| *seconds > 0)
}

fn charging_state(state: u32) -> &'static str {
    match state {
        1 => "charging",
        2 => "discharging",
        3 => "empty",
        4 => "fully_charged",
        5 => "pending_charge",
        6 => "pending_discharge",
        _ => "unknown",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn battery(level: u32, ac_online: Option<bool>) -> RawPowerSnapshot {
        RawPowerSnapshot {
            battery_present: true,
            percentage: Some(12.5),
            charging_state: "discharging".into(),
            time_to_empty_seconds: Some(3600),
            health_percentage: Some(91.0),
            warning_level: level,
            ac_online,
            ..Default::default()
        }
    }

    #[test]
    fn snapshot_exposes_battery_and_profile_capabilities() {
        let mut state = battery(3, Some(false));
        state.active_profile = Some("balanced".into());
        state.profiles_available = true;
        state.available_profiles.push(PowerProfile {
            name: "balanced".into(),
            driver: None,
            degraded: Some(false),
        });
        let snapshot = state.snapshot(ProviderStatus::Available);
        assert_eq!(snapshot.data["percentage"], json!(12.5));
        assert_eq!(snapshot.data["warning_level"], json!("low"));
        assert_eq!(snapshot.data["active_profile"], json!("balanced"));
        assert_eq!(snapshot.data["profiles_available"], json!(true));
    }

    #[test]
    fn snapshot_exposes_charge_limit_capability() {
        let mut state = battery(1, Some(true));
        state.charge_limit = Some(80);
        state.charge_limit_supported = true;
        state.charge_limit_writable = true;
        let snapshot = state.snapshot(ProviderStatus::Available);
        assert_eq!(snapshot.data["charge_limit"], json!(80));
        assert_eq!(snapshot.data["charge_limit_supported"], json!(true));
        assert_eq!(snapshot.data["charge_limit_writable"], json!(true));
    }

    #[test]
    fn state_changed_payload_carries_complete_snapshot_fields() {
        let mut state = battery(1, Some(true));
        state.profiles_available = true;
        state.health_percentage = Some(59.7);
        let data = changed_data(&state);
        assert_eq!(data["profiles_available"], json!(true));
        assert_eq!(data["health_percentage"], json!(59.7));
        assert_eq!(data["charge_limit_supported"], json!(false));
    }

    #[test]
    fn charge_limit_rejects_out_of_range_percentages() {
        assert_eq!(
            write_charge_limit(0).unwrap_err().kind(),
            io::ErrorKind::InvalidInput
        );
        assert_eq!(
            write_charge_limit(101).unwrap_err().kind(),
            io::ErrorKind::InvalidInput
        );
    }

    #[test]
    fn warning_tracker_emits_once_per_level_and_resets_when_charging() {
        let mut tracker = WarningTracker::default();
        assert_eq!(
            tracker.transition(&battery(3, Some(false))),
            Some(WarningTransition::Low)
        );
        assert_eq!(tracker.transition(&battery(3, Some(false))), None);
        assert_eq!(
            tracker.transition(&battery(4, Some(false))),
            Some(WarningTransition::Critical)
        );
        assert_eq!(tracker.transition(&battery(4, Some(true))), None);
        assert_eq!(
            tracker.transition(&battery(3, Some(false))),
            Some(WarningTransition::Low)
        );
    }

    #[test]
    fn no_battery_keeps_optional_fields_empty() {
        let state = RawPowerSnapshot {
            ac_online: Some(true),
            ..Default::default()
        };
        let snapshot = state.snapshot(ProviderStatus::Degraded);
        assert_eq!(snapshot.data["battery_present"], json!(false));
        assert_eq!(snapshot.data["percentage"], Value::Null);
        assert_eq!(snapshot.data["ac_online"], json!(true));
    }
}
