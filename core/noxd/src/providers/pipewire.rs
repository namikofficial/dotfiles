//! PipeWire audio + privacy provider.
//!
//! Exposes the PipeWire master state, per-application mixer streams (Chrome,
//! Spotify, Discord, ...), and active microphone / camera / screen-share
//! privacy state as one daemon snapshot. `pactl subscribe` and `pw-mon`
//! provide event triggers so idle shells never poll PipeWire themselves.

use crate::{EventBus, ProviderEvent};
use noxflow_ipc::{ProviderState, ProviderStatus};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, HashSet},
    io::{self, BufRead, BufReader},
    process::{Child, Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc, Mutex,
    },
    thread,
    time::{Duration, Instant},
};

pub const PROVIDER: &str = "pipewire";
const MAX_VOLUME: u8 = 100;
const REFRESH_COOLDOWN: Duration = Duration::from_millis(750);
const REFRESH_SETTLE: Duration = Duration::from_millis(50);
const WAIT_INTERVAL: Duration = Duration::from_millis(250);

#[derive(Debug, Clone, Default)]
pub struct PipewireSnapshot {
    pub master: MasterState,
    pub streams: Vec<AppStream>,
    pub mic_active: bool,
    pub camera_active: bool,
    pub screen_share_active: bool,
    pub privacy_known: bool,
    pub capture_nodes: Vec<String>,
}

#[derive(Debug, Clone, Default)]
pub struct MasterState {
    pub output_volume: u8,
    pub input_volume: u8,
    pub output_muted: bool,
    pub input_muted: bool,
    pub default_output: Option<String>,
    pub default_input: Option<String>,
}

#[derive(Debug, Clone)]
pub struct AppStream {
    pub id: u32,
    pub application: String,
    pub app: String,
    pub name: String,
    pub media_name: String,
    pub volume: u8,
    pub muted: bool,
    pub direction: String,
}

impl PipewireSnapshot {
    pub fn snapshot(&self, status: ProviderStatus) -> ProviderState {
        let master = json!({
            "output_volume": self.master.output_volume,
            "input_volume": self.master.input_volume,
            "output_muted": self.master.output_muted,
            "input_muted": self.master.input_muted,
            "default_output": self.master.default_output,
            "default_input": self.master.default_input,
        });
        let streams: Vec<Value> = self.streams.iter().map(stream_json).collect();
        let apps: BTreeMap<&str, Vec<Value>> = {
            let mut map: BTreeMap<&str, Vec<Value>> = BTreeMap::new();
            for stream in &self.streams {
                if !stream.app.is_empty() {
                    map.entry(stream.app.as_str()).or_default().push(stream_json(stream));
                }
            }
            map
        };
        let screen_active = self.screen_share_active;
        let status_text = if !self.privacy_known {
            "unknown"
        } else if screen_active {
            "active"
        } else {
            "inactive"
        };
        let privacy = json!({
            "mic_active": self.mic_active,
            "camera_active": self.camera_active,
            "screen_share_active": screen_active,
            "screen_capture_active": screen_active,
            "known": self.privacy_known,
            "active": self.mic_active || self.camera_active || screen_active,
        });
        let data = BTreeMap::from([
            ("master".into(), master),
            ("output_volume".into(), json!(self.master.output_volume)),
            ("input_volume".into(), json!(self.master.input_volume)),
            ("output_muted".into(), json!(self.master.output_muted)),
            ("input_muted".into(), json!(self.master.input_muted)),
            (
                "default_output".into(),
                json!(self.master.default_output),
            ),
            ("default_input".into(), json!(self.master.default_input)),
            ("streams".into(), json!(streams)),
            ("apps".into(), json!(apps)),
            ("max_volume".into(), json!(MAX_VOLUME)),
            ("mic_active".into(), json!(self.mic_active)),
            ("camera_active".into(), json!(self.camera_active)),
            ("screen_share_active".into(), json!(screen_active)),
            ("screen_capture_active".into(), json!(screen_active)),
            ("privacy_known".into(), json!(self.privacy_known)),
            ("screen_capture_known".into(), json!(self.privacy_known)),
            (
                "screen_capture_status".into(),
                json!(status_text),
            ),
            ("privacy".into(), privacy),
            ("capture_nodes".into(), json!(self.capture_nodes)),
        ]);
        ProviderState {
            provider: PROVIDER.into(),
            status,
            data,
        }
    }
}

fn stream_json(stream: &AppStream) -> Value {
    json!({
        "id": stream.id,
        "application": stream.application,
        "app": stream.app,
        "name": stream.name,
        "media_name": stream.media_name,
        "volume": stream.volume,
        "muted": stream.muted,
        "direction": stream.direction,
    })
}

#[derive(Debug, Clone)]
struct PipewireEvent {
    event_type: String,
    data: BTreeMap<String, Value>,
    snapshot: ProviderState,
}
impl ProviderEvent for PipewireEvent {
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

#[derive(Debug, Clone)]
pub enum CommandRequest {
    Refresh,
}

#[derive(Clone)]
pub struct Control {
    sender: mpsc::Sender<CommandRequest>,
}

impl Control {
    pub fn refresh(&self) -> io::Result<()> {
        self.sender
            .send(CommandRequest::Refresh)
            .map_err(|_| io::Error::new(io::ErrorKind::BrokenPipe, "pipewire provider stopped"))
    }
}

pub fn start(bus: EventBus, stop: Arc<AtomicBool>) -> (thread::JoinHandle<()>, Control) {
    let (sender, receiver) = mpsc::channel();
    let control = Control { sender };
    let thread = thread::spawn(move || run(bus, stop, receiver));
    (thread, control)
}

/// Only real audio graph changes matter. `pactl` itself creates short-lived
/// clients for every invocation; forwarding those events would make each
/// snapshot spawn more `pactl` commands and loop forever.
fn pactl_line_relevant(line: &str) -> bool {
    const FACILITIES: [&str; 5] = [
        " on sink #",
        " on source #",
        " on sink-input #",
        " on source-output #",
        " on server #",
    ];
    FACILITIES.iter().any(|facility| line.contains(facility))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PwMonBlockKind {
    Added,
    Removed,
    Changed,
}

/// Stateful line filter for `pw-mon --no-colors`.
///
/// `pw-mon` emits blocks (`added:` / `changed:` / `removed:` followed by
/// indented fields). Only media-bearing `PipeWire:Interface:Node` objects are
/// relevant; client, metadata, port, link, module and other churn must never
/// wake the provider. Node ids are tracked so removals (which carry only an
/// id) still trigger a refresh.
#[derive(Default)]
struct PwMonFilter {
    kind: Option<PwMonBlockKind>,
    id: Option<u32>,
    is_node: bool,
    media_relevant: bool,
    emitted: bool,
    relevant_nodes: HashSet<u32>,
}

impl PwMonFilter {
    fn new() -> Self {
        Self::default()
    }

    fn start_block(&mut self, kind: PwMonBlockKind) {
        self.kind = Some(kind);
        self.id = None;
        self.is_node = false;
        self.media_relevant = false;
        self.emitted = false;
    }

    /// Returns true when this line completes a relevant event that should
    /// wake the provider. At most one signal is emitted per `pw-mon` block.
    fn push_line(&mut self, line: &str) -> bool {
        let trimmed = line.trim();
        if !line.starts_with(|c: char| c.is_whitespace()) {
            match trimmed {
                "added:" => {
                    self.start_block(PwMonBlockKind::Added);
                    return false;
                }
                "removed:" => {
                    self.start_block(PwMonBlockKind::Removed);
                    return false;
                }
                "changed:" => {
                    self.start_block(PwMonBlockKind::Changed);
                    return false;
                }
                _ => {}
            }
        }
        let Some(kind) = self.kind else {
            return false;
        };
        if let Some(rest) = trimmed.strip_prefix("id:") {
            if let Ok(id) = rest.trim().parse::<u32>() {
                self.id = Some(id);
            }
        }
        if let Some(rest) = trimmed.strip_prefix("type:") {
            self.is_node = rest.trim_start().starts_with("PipeWire:Interface:Node");
        }
        if is_pw_mon_media_property(trimmed) {
            self.media_relevant = true;
        }
        match kind {
            PwMonBlockKind::Removed => {
                let Some(id) = self.id else {
                    return false;
                };
                if !self.emitted && self.relevant_nodes.remove(&id) {
                    self.emitted = true;
                    true
                } else {
                    false
                }
            }
            PwMonBlockKind::Added | PwMonBlockKind::Changed => {
                if !self.is_node || !self.media_relevant {
                    return false;
                }
                if let Some(id) = self.id {
                    self.relevant_nodes.insert(id);
                }
                if self.emitted {
                    false
                } else {
                    self.emitted = true;
                    true
                }
            }
        }
    }
}

fn is_pw_mon_media_property(line: &str) -> bool {
    let Some((key, value)) = line.split_once('=') else {
        return false;
    };
    let value = value.trim().trim_matches('"');
    match key.trim() {
        "media.class" => {
            value.starts_with("Audio/")
                || value.starts_with("Video/")
                || value.starts_with("Stream/")
        }
        "media.role" => matches!(value, "Camera" | "Screen"),
        "node.name" => value.contains("xdg-desktop-portal"),
        "media.name" => value.contains("xdpw-stream"),
        _ => false,
    }
}

fn spawn_watcher<F>(
    program: &'static str,
    args: &'static [&'static str],
    signal: mpsc::Sender<()>,
    mut filter: F,
) -> Arc<Mutex<Option<Child>>>
where
    F: FnMut(&str) -> bool + Send + 'static,
{
    let child_slot: Arc<Mutex<Option<Child>>> = Arc::new(Mutex::new(None));
    let slot = Arc::clone(&child_slot);
    thread::spawn(move || {
        let Ok(mut child) = Command::new(program)
            .args(args)
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        else {
            return;
        };
        let stdout = child.stdout.take();
        *slot.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(child);
        if let Some(stdout) = stdout {
            for line in BufReader::new(stdout).lines() {
                let Ok(line) = line else {
                    break;
                };
                if filter(&line) && signal.send(()).is_err() {
                    break;
                }
            }
        }
        if let Some(mut child) = slot
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .take()
        {
            let _ = child.kill();
            let _ = child.wait();
        }
    });
    child_slot
}

fn drain_signals(signal_rx: &mpsc::Receiver<()>) -> bool {
    let mut drained = false;
    while signal_rx.try_recv().is_ok() {
        drained = true;
    }
    drained
}

fn run(
    bus: EventBus,
    stop: Arc<AtomicBool>,
    receiver: mpsc::Receiver<CommandRequest>,
) {
    let (signal_tx, signal_rx) = mpsc::channel();
    let pactl_child = spawn_watcher(
        "pactl",
        &["subscribe"],
        signal_tx.clone(),
        pactl_line_relevant,
    );
    let mut pw_filter = PwMonFilter::new();
    let pw_child = spawn_watcher("pw-mon", &["--no-colors"], signal_tx, move |line| {
        pw_filter.push_line(line)
    });
    let mut previous: Option<PipewireSnapshot> = None;
    let mut refresh = true;
    let mut last_refresh: Option<Instant> = None;
    while !stop.load(Ordering::Relaxed) {
        while let Ok(CommandRequest::Refresh) = receiver.try_recv() {
            refresh = true;
        }
        if drain_signals(&signal_rx) {
            refresh = true;
        }
        if refresh {
            if let Some(last) = last_refresh {
                let elapsed = last.elapsed();
                if elapsed < REFRESH_COOLDOWN {
                    let wait = (REFRESH_COOLDOWN - elapsed).min(WAIT_INTERVAL);
                    match signal_rx.recv_timeout(wait) {
                        Ok(()) => refresh = true,
                        Err(mpsc::RecvTimeoutError::Timeout) => {}
                        Err(mpsc::RecvTimeoutError::Disconnected) => thread::sleep(wait),
                    }
                    continue;
                }
            }
            let snapshot = read_snapshot();
            let status = ProviderStatus::Available;
            let provider = snapshot.snapshot(status);
            if previous.as_ref() == Some(&snapshot) {
                let _ = bus.update_snapshot(provider);
            } else {
                let event_type = match &previous {
                    Some(old) if old.privacy_known != snapshot.privacy_known
                        || old.mic_active != snapshot.mic_active
                        || old.camera_active != snapshot.camera_active
                        || old.screen_share_active != snapshot.screen_share_active =>
                    {
                        "privacy_changed"
                    }
                    Some(old) if old.streams.len() != snapshot.streams.len() => "streams_changed",
                    _ => "state_changed",
                };
                let _ = bus.publish(PipewireEvent {
                    event_type: event_type.into(),
                    data: provider.data.clone(),
                    snapshot: provider,
                });
            }
            previous = Some(snapshot);
            refresh = false;
            // Discard events queued while `read_snapshot` ran: its own
            // `pw-dump` and `pactl` calls generate client churn (already
            // filtered) and any delayed signal must not re-trigger us.
            thread::sleep(REFRESH_SETTLE);
            drain_signals(&signal_rx);
            last_refresh = Some(Instant::now());
            continue;
        }
        match signal_rx.recv_timeout(WAIT_INTERVAL) {
            Ok(()) => refresh = true,
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => thread::sleep(WAIT_INTERVAL),
        }
    }
    for slot in [pactl_child, pw_child] {
        if let Some(mut child) = slot
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .take()
        {
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

fn pactl_json(args: &[&str]) -> Option<Value> {
    let output = Command::new("pactl")
        .args(["-f", "json"])
        .args(args)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    serde_json::from_slice(&output.stdout).ok()
}

fn pactl_text(args: &[&str]) -> Option<String> {
    let output = Command::new("pactl")
        .args(args)
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    Some(String::from_utf8_lossy(&output.stdout).trim().to_owned())
}

fn number(value: &Value, key: &str) -> Option<u32> {
    value.get(key).and_then(Value::as_u64).map(|n| n as u32)
}

fn volume_percent(value: Option<&Value>) -> u8 {
    value
        .and_then(|volume| {
            volume
                .get("front-left")
                .or_else(|| volume.as_object().and_then(|object| object.values().next()))
        })
        .and_then(|channel| channel.get("value_percent"))
        .and_then(Value::as_str)
        .and_then(|text| text.trim_end_matches('%').parse::<f32>().ok())
        .map(|value| value.round().clamp(0.0, MAX_VOLUME as f32) as u8)
        .unwrap_or(0)
}

fn device_name(item: &Value) -> Option<String> {
    item.get("name").and_then(Value::as_str).map(str::to_owned)
}

pub fn app_slug(application: &str, binary: &str) -> String {
    let haystack = format!("{} {}", application, binary).to_ascii_lowercase();
    if haystack.contains("chrome") || haystack.contains("chromium") || haystack.contains("brave") {
        "chrome".into()
    } else if haystack.contains("spotify") {
        "spotify".into()
    } else if haystack.contains("discord") || haystack.contains("vesktop") {
        "discord".into()
    } else if haystack.contains("firefox") {
        "firefox".into()
    } else if haystack.contains("mpv") {
        "mpv".into()
    } else {
        String::new()
    }
}

pub fn parse_streams(sink_inputs: &Value, source_outputs: &Value) -> Vec<AppStream> {
    let parse = |value: &Value, direction: &str| -> Vec<AppStream> {
        value
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|item| {
                let properties = item.get("properties");
                let application = properties
                    .and_then(|props| props.get("application.name"))
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_owned();
                let binary = properties
                    .and_then(|props| props.get("application.process.binary"))
                    .and_then(Value::as_str)
                    .unwrap_or("");
                let name = item
                    .get("name")
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_owned();
                let media_name = properties
                    .and_then(|props| props.get("media.name"))
                    .and_then(Value::as_str)
                    .unwrap_or("")
                    .to_owned();
                let muted = item.get("mute").and_then(Value::as_bool).unwrap_or(false);
                Some(AppStream {
                    id: number(item, "index")?,
                    app: app_slug(&application, binary),
                    application,
                    name,
                    media_name,
                    volume: volume_percent(item.get("volume")),
                    muted,
                    direction: direction.into(),
                })
            })
            .collect()
    };
    [
        parse(sink_inputs, "output"),
        parse(source_outputs, "input"),
    ]
    .concat()
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct PrivacySignals {
    pub camera: bool,
    pub screen_share: bool,
    pub nodes: Vec<String>,
}

/// Parse the `pw-dump` node array using the same screen-capture rules as the
/// shell (`media.role = Screen`, or portal xdpw streams without a role) while
/// never mislabeling a Camera node as screen sharing.
pub fn parse_privacy_nodes(dump: &Value) -> Option<PrivacySignals> {
    let nodes = dump.as_array()?;
    let mut signals = PrivacySignals::default();
    for node in nodes {
        if node.get("type").and_then(Value::as_str) != Some("PipeWire:Interface:Node") {
            continue;
        }
        let Some(info) = node.get("info") else {
            continue;
        };
        if info.get("state").and_then(Value::as_str) != Some("running") {
            continue;
        }
        let Some(props) = info.get("props") else {
            continue;
        };
        if props.get("media.class").and_then(Value::as_str) != Some("Video/Source") {
            continue;
        }
        let role = props
            .get("media.role")
            .and_then(Value::as_str)
            .unwrap_or("");
        let node_name = props
            .get("node.name")
            .and_then(Value::as_str)
            .unwrap_or("");
        let media_name = props
            .get("media.name")
            .and_then(Value::as_str)
            .unwrap_or("");
        if role == "Camera" {
            signals.camera = true;
            signals.nodes.push("camera".into());
        } else if role == "Screen" {
            signals.screen_share = true;
            signals.nodes.push("screen".into());
        } else if role.is_empty()
            && node_name.starts_with("xdg-desktop-portal")
            && media_name.contains("xdpw-stream-")
        {
            signals.screen_share = true;
            signals.nodes.push("screen".into());
        }
    }
    Some(signals)
}

fn read_privacy() -> Option<PrivacySignals> {
    let output = Command::new("pw-dump")
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let dump: Value = serde_json::from_slice(&output.stdout).ok()?;
    parse_privacy_nodes(&dump)
}

pub fn read_snapshot() -> PipewireSnapshot {
    let sinks = pactl_json(&["list", "sinks"]);
    let sources = pactl_json(&["list", "sources"]);
    let sink_inputs = pactl_json(&["list", "sink-inputs"]);
    let source_outputs = pactl_json(&["list", "source-outputs"]);
    let default_output = pactl_text(&["get-default-sink"]).filter(|name| !name.is_empty());
    let default_input = pactl_text(&["get-default-source"]).filter(|name| !name.is_empty());

    let sink_item = sinks
        .as_ref()
        .and_then(|value| value.as_array())
        .and_then(|items| {
            default_output
                .as_deref()
                .and_then(|name| {
                    items
                        .iter()
                        .find(|item| device_name(item).as_deref() == Some(name))
                })
                .or_else(|| items.first())
        })
        .cloned()
        .unwrap_or(Value::Null);
    let source_item = sources
        .as_ref()
        .and_then(|value| value.as_array())
        .and_then(|items| {
            default_input
                .as_deref()
                .and_then(|name| {
                    items
                        .iter()
                        .find(|item| device_name(item).as_deref() == Some(name))
                })
                .or_else(|| items.first())
        })
        .cloned()
        .unwrap_or(Value::Null);

    let output_muted = sink_item
        .get("mute")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let input_muted = source_item
        .get("mute")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let master = MasterState {
        output_volume: volume_percent(sink_item.get("volume")),
        input_volume: volume_percent(source_item.get("volume")),
        output_muted,
        input_muted,
        default_output,
        default_input,
    };
    let streams = parse_streams(
        sink_inputs.as_ref().unwrap_or(&Value::Null),
        source_outputs.as_ref().unwrap_or(&Value::Null),
    );
    let mic_active = source_outputs
        .as_ref()
        .and_then(Value::as_array)
        .map(|items| !items.is_empty())
        .unwrap_or(false);
    let privacy = read_privacy();
    let (camera_active, screen_share_active, privacy_known, capture_nodes) = match privacy {
        Some(signals) => (
            signals.camera,
            signals.screen_share,
            true,
            signals.nodes,
        ),
        None => (false, false, false, Vec::new()),
    };
    PipewireSnapshot {
        master,
        streams,
        mic_active,
        camera_active,
        screen_share_active,
        privacy_known,
        capture_nodes,
    }
}

impl PartialEq for PipewireSnapshot {
    fn eq(&self, other: &Self) -> bool {
        self.master.output_volume == other.master.output_volume
            && self.master.input_volume == other.master.input_volume
            && self.master.output_muted == other.master.output_muted
            && self.master.input_muted == other.master.input_muted
            && self.master.default_output == other.master.default_output
            && self.master.default_input == other.master.default_input
            && self.mic_active == other.mic_active
            && self.camera_active == other.camera_active
            && self.screen_share_active == other.screen_share_active
            && self.privacy_known == other.privacy_known
            && self.streams.len() == other.streams.len()
            && self
                .streams
                .iter()
                .zip(&other.streams)
                .all(|(a, b)| {
                    a.id == b.id
                        && a.app == b.app
                        && a.application == b.application
                        && a.name == b.name
                        && a.media_name == b.media_name
                        && a.volume == b.volume
                        && a.muted == b.muted
                        && a.direction == b.direction
                })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_screen_share_portal_stream_but_not_camera() {
        let screen = json!([{
            "type": "PipeWire:Interface:Node",
            "info": {
                "state": "running",
                "props": {
                    "media.class": "Video/Source",
                    "media.name": "xdpw-stream-MBBPOO",
                    "node.name": "xdg-desktop-portal-wlr"
                }
            }
        }]);
        let signals = parse_privacy_nodes(&screen).unwrap();
        assert!(signals.screen_share);
        assert!(!signals.camera);

        let camera = json!([{
            "type": "PipeWire:Interface:Node",
            "info": {
                "state": "running",
                "props": {
                    "media.class": "Video/Source",
                    "media.role": "Camera",
                    "media.name": "xdpw-stream-camera",
                    "node.name": "xdg-desktop-portal-hyprland"
                }
            }
        }]);
        let signals = parse_privacy_nodes(&camera).unwrap();
        assert!(signals.camera);
        assert!(!signals.screen_share);
    }

    #[test]
    fn privacy_parse_fails_closed_on_non_array_dump() {
        assert!(parse_privacy_nodes(&json!({"not": "a dump"})).is_none());
    }

    #[test]
    fn pactl_subscription_ignores_client_churn_and_keeps_audio_graph_events() {
        for ignored in [
            "Event 'new' on client #365373",
            "Event 'change' on client #365373",
            "Event 'remove' on card #1",
            "Event 'new' on module #5",
            "Event 'change' on sample #3",
        ] {
            assert!(!pactl_line_relevant(ignored), "{ignored}");
        }
        for relevant in [
            "Event 'change' on sink #42",
            "Event 'new' on source #2",
            "Event 'new' on sink-input #60",
            "Event 'remove' on source-output #7",
            "Event 'change' on server #0",
        ] {
            assert!(pactl_line_relevant(relevant), "{relevant}");
        }
    }

    #[test]
    fn pw_mon_filter_ignores_clients_metadata_ports_and_links() {
        let mut filter = PwMonFilter::new();
        let client = "added:\n\tid: 99\n\tpermissions: rwxm-\n\ttype: PipeWire:Interface:Client (version 3)\n  \tproperties:\n  \t\tmedia.name = \"pw-dump\"\n";
        assert!(!client.lines().any(|line| filter.push_line(line)));

        let metadata = "changed:\n\tid: 31\n\tpermissions: rwxm-\n\ttype: PipeWire:Interface:Metadata (version 3)\n  \tproperties:\n  \t\tmetadata.name = \"settings\"\n";
        assert!(!metadata.lines().any(|line| filter.push_line(line)));

        let port = "added:\n\tid: 72\n\tpermissions: rwxm-\n\ttype: PipeWire:Interface:Port (version 3)\n  \tproperties:\n  \t\tport.name = \"monitor_FR\"\n";
        assert!(!port.lines().any(|line| filter.push_line(line)));

        let link = "added:\n\tid: 73\n\tpermissions: rwxm-\n\ttype: PipeWire:Interface:Link (version 3)\n";
        assert!(!link.lines().any(|line| filter.push_line(line)));
    }

    #[test]
    fn pw_mon_filter_signals_media_nodes_and_removals() {
        let mut filter = PwMonFilter::new();
        let portal = "added:\n\tid: 42\n\tpermissions: rwxm-\n\ttype: PipeWire:Interface:Node (version 3)\n  \tinfo:\n  \t\tstate: \"running\"\n  \tproperties:\n  \t\tmedia.class = \"Video/Source\"\n  \t\tnode.name = \"xdg-desktop-portal-hyprland\"\n";
        assert!(portal.lines().any(|line| filter.push_line(line)));

        // A changed node with media properties triggers again.
        let changed = "changed:\n\tid: 42\n\tpermissions: rwxm-\n\ttype: PipeWire:Interface:Node (version 3)\n  \tinfo:\n  \t\tstate: \"idle\"\n  \tproperties:\n  \t\tmedia.class = \"Video/Source\"\n";
        assert!(changed.lines().any(|line| filter.push_line(line)));

        let stream = "added:\n\tid: 43\n\tpermissions: rwxm-\n\ttype: PipeWire:Interface:Node (version 3)\n  \tproperties:\n  \t\tmedia.class = \"Stream/Output/Audio\"\n";
        assert!(stream.lines().any(|line| filter.push_line(line)));

        // Removals carry only an id; the filter still remembers relevant nodes.
        let removal = "removed:\n\tid: 42\n";
        assert!(removal.lines().any(|line| filter.push_line(line)));

        let unrelated_removal = "removed:\n\tid: 100\n";
        assert!(!unrelated_removal.lines().any(|line| filter.push_line(line)));
    }

    #[test]
    fn parses_per_app_streams_without_losing_volume() {
        let sink_inputs = json!([{
            "index": 42,
            "name": "Google Chrome",
            "mute": false,
            "volume": {"front-left": {"value_percent": "64%"}},
            "properties": {
                "application.name": "Google Chrome",
                "application.process.binary": "chrome",
                "media.name": "YouTube"
            }
        }]);
        let streams = parse_streams(&sink_inputs, &json!([]));
        assert_eq!(streams.len(), 1);
        assert_eq!(streams[0].app, "chrome");
        assert_eq!(streams[0].volume, 64);
        assert_eq!(streams[0].direction, "output");
    }

    #[test]
    fn snapshot_exposes_master_and_privacy_contract() {
        let snapshot = PipewireSnapshot {
            mic_active: true,
            camera_active: false,
            screen_share_active: true,
            privacy_known: true,
            ..Default::default()
        }
        .snapshot(ProviderStatus::Available);
        assert_eq!(snapshot.data["mic_active"], json!(true));
        assert_eq!(snapshot.data["screen_share_active"], json!(true));
        assert_eq!(snapshot.data["privacy"]["mic_active"], json!(true));
        assert_eq!(snapshot.data["screen_capture_status"], json!("active"));
        assert!(snapshot.data.contains_key("streams"));
        assert!(snapshot.data.contains_key("master"));
    }
}
