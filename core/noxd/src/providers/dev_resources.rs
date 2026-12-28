//! On-demand developer resources provider.
//!
//! Exposes the active dev ports from `ai/system/PORTS.md`, running Docker
//! containers, and lightweight CPU/memory/network/load sparklines. Docker and
//! the markdown file are read only on startup or explicit refresh; sparklines
//! sample `/proc` with no subprocesses.

use crate::{EventBus, ProviderEvent};
use noxflow_ipc::{ProviderState, ProviderStatus};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, BTreeSet, VecDeque},
    env, fs, io,
    path::{Path, PathBuf},
    process::Command,
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc,
    },
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

pub const PROVIDER: &str = "dev_resources";
const SPARKLINE_LEN: usize = 32;
const SAMPLE_INTERVAL: Duration = Duration::from_secs(5);

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DevPort {
    pub service: String,
    pub host: String,
    pub port: u16,
    pub url: String,
}

impl DevPort {
    fn value(&self) -> Value {
        json!({
            "service": self.service,
            "host": self.host,
            "port": self.port,
            "url": self.url,
        })
    }
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct DevResourcesState {
    pub ports: Vec<DevPort>,
    pub ports_source: String,
    pub containers: Vec<Value>,
    pub docker_available: bool,
    pub docker_error: Option<String>,
    pub sparklines: Sparklines,
    pub generated_at: u64,
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Sparklines {
    pub cpu: Vec<f64>,
    pub memory: Vec<f64>,
    pub network: Vec<f64>,
    pub load: Vec<f64>,
}

impl Sparklines {
    fn value(&self) -> Value {
        json!({
            "cpu": self.cpu,
            "memory": self.memory,
            "network": self.network,
            "load": self.load,
        })
    }
}

impl DevResourcesState {
    pub fn snapshot(&self, status: ProviderStatus) -> ProviderState {
        let ports: Vec<Value> = self.ports.iter().map(DevPort::value).collect();
        let sparklines = self.sparklines.value();
        let mut data = BTreeMap::from([
            ("generated_at".into(), json!(self.generated_at)),
            ("ports".into(), json!(ports)),
            ("ports_source".into(), json!(self.ports_source)),
            ("listening_ports".into(), json!(self.ports.iter().map(DevPort::value).collect::<Vec<_>>())),
            ("containers".into(), json!(self.containers)),
            (
                "docker".into(),
                json!({
                    "available": self.docker_available,
                    "containers": self.containers,
                    "error": self.docker_error,
                }),
            ),
            ("docker_available".into(), json!(self.docker_available)),
            ("sparklines".into(), sparklines.clone()),
            ("resources".into(), sparklines.clone()),
            (
                "cpu_sparkline".into(),
                json!(self.sparklines.cpu),
            ),
            (
                "memory_sparkline".into(),
                json!(self.sparklines.memory),
            ),
            (
                "network_sparkline".into(),
                json!(self.sparklines.network),
            ),
        ]);
        if let Some(error) = &self.docker_error {
            data.insert("docker_error".into(), json!(error));
        }
        ProviderState {
            provider: PROVIDER.into(),
            status,
            data,
        }
    }
}

#[derive(Debug, Clone)]
struct DevResourcesEvent {
    event_type: String,
    data: BTreeMap<String, Value>,
    snapshot: ProviderState,
}
impl ProviderEvent for DevResourcesEvent {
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
        self.sender.send(CommandRequest::Refresh).map_err(|_| {
            io::Error::new(
                io::ErrorKind::BrokenPipe,
                "dev_resources provider stopped",
            )
        })
    }
}

pub fn start(bus: EventBus, stop: Arc<AtomicBool>) -> (thread::JoinHandle<()>, Control) {
    let (sender, receiver) = mpsc::channel();
    let control = Control { sender };
    let thread = thread::spawn(move || run(bus, stop, receiver));
    (thread, control)
}

struct SparklineSampler {
    previous_cpu: Option<(u64, u64)>,
    previous_network: Option<(u64, Instant)>,
    cpu: VecDeque<f64>,
    memory: VecDeque<f64>,
    network: VecDeque<f64>,
    load: VecDeque<f64>,
}

impl SparklineSampler {
    fn new() -> Self {
        Self {
            previous_cpu: None,
            previous_network: None,
            cpu: VecDeque::new(),
            memory: VecDeque::new(),
            network: VecDeque::new(),
            load: VecDeque::new(),
        }
    }

    fn sample(&mut self) {
        if let Some(cpu) = self.sample_cpu() {
            push_bounded(&mut self.cpu, cpu);
        }
        if let Some(memory) = sample_memory_percent() {
            push_bounded(&mut self.memory, memory);
        }
        if let Some(network) = self.sample_network() {
            push_bounded(&mut self.network, network);
        }
        if let Some(load) = sample_load() {
            push_bounded(&mut self.load, load);
        }
    }

    fn sample_cpu(&mut self) -> Option<f64> {
        let text = fs::read_to_string("/proc/stat").ok()?;
        let line = text.lines().next()?;
        let values: Vec<u64> = line
            .split_whitespace()
            .skip(1)
            .filter_map(|value| value.parse().ok())
            .collect();
        if values.len() < 4 {
            return None;
        }
        let idle = values[3] + values.get(4).copied().unwrap_or(0);
        let total: u64 = values.iter().sum();
        let percent = match self.previous_cpu {
            Some((previous_total, previous_idle)) => {
                let delta_total = total.saturating_sub(previous_total);
                let delta_idle = idle.saturating_sub(previous_idle);
                if delta_total == 0 {
                    0.0
                } else {
                    (100.0 * (delta_total.saturating_sub(delta_idle)) as f64
                        / delta_total as f64)
                        .round()
                }
            }
            None => 0.0,
        };
        self.previous_cpu = Some((total, idle));
        Some((percent * 10.0).round() / 10.0)
    }

    fn sample_network(&mut self) -> Option<f64> {
        let text = fs::read_to_string("/proc/net/dev").ok()?;
        let mut total_bytes = 0u64;
        for line in text.lines().skip(2) {
            let Some((interface, rest)) = line.split_once(':') else {
                continue;
            };
            if interface.trim() == "lo" {
                continue;
            }
            let fields: Vec<&str> = rest.split_whitespace().collect();
            if fields.len() >= 9 {
                let rx: u64 = fields[0].parse().unwrap_or(0);
                let tx: u64 = fields[8].parse().unwrap_or(0);
                total_bytes = total_bytes.saturating_add(rx).saturating_add(tx);
            }
        }
        let now = Instant::now();
        let rate = match self.previous_network {
            Some((previous_bytes, previous_at)) => {
                let elapsed = now.duration_since(previous_at).as_secs_f64();
                if elapsed > 0.0 {
                    total_bytes.saturating_sub(previous_bytes) as f64 / elapsed
                } else {
                    0.0
                }
            }
            None => 0.0,
        };
        self.previous_network = Some((total_bytes, now));
        Some(rate.round())
    }

    fn snapshot(&self) -> Sparklines {
        Sparklines {
            cpu: self.cpu.iter().copied().collect(),
            memory: self.memory.iter().copied().collect(),
            network: self.network.iter().copied().collect(),
            load: self.load.iter().copied().collect(),
        }
    }
}

fn push_bounded(queue: &mut VecDeque<f64>, value: f64) {
    if queue.len() >= SPARKLINE_LEN {
        queue.pop_front();
    }
    queue.push_back(value);
}

fn sample_memory_percent() -> Option<f64> {
    let text = fs::read_to_string("/proc/meminfo").ok()?;
    let mut total = None;
    let mut available = None;
    for line in text.lines() {
        let mut parts = line.split_whitespace();
        let key = parts.next()?;
        let value: f64 = parts.next()?.parse().ok()?;
        match key {
            "MemTotal:" => total = Some(value),
            "MemAvailable:" => available = Some(value),
            _ => {}
        }
    }
    let total = total?;
    let available = available?;
    if total <= 0.0 {
        return None;
    }
    Some((((total - available) / total) * 100.0 * 10.0).round() / 10.0)
}

fn sample_load() -> Option<f64> {
    let text = fs::read_to_string("/proc/loadavg").ok()?;
    text.split_whitespace().next()?.parse().ok()
}

fn run(
    bus: EventBus,
    stop: Arc<AtomicBool>,
    receiver: mpsc::Receiver<CommandRequest>,
) {
    let mut sampler = SparklineSampler::new();
    let mut state = DevResourcesState::default();
    let mut previous: Option<DevResourcesState> = None;
    let mut first = true;
    while !stop.load(Ordering::Relaxed) {
        let mut full_refresh = first;
        first = false;
        match receiver.recv_timeout(SAMPLE_INTERVAL) {
            Ok(CommandRequest::Refresh) => full_refresh = true,
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
        }
        while receiver.try_recv().is_ok() {
            full_refresh = true;
        }
        sampler.sample();
        state.sparklines = sampler.snapshot();
        if full_refresh {
            let path = ports_path();
            state.ports = read_ports(&path);
            state.ports_source = path.display().to_string();
            let (available, containers, error) = read_docker();
            state.docker_available = available;
            state.containers = containers;
            state.docker_error = error;
        }
        state.generated_at = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|duration| duration.as_secs())
            .unwrap_or(0);
        let provider = state.snapshot(ProviderStatus::Available);
        let changed = full_refresh || previous.as_ref() != Some(&state);
        if changed {
            let _ = bus.publish(DevResourcesEvent {
                event_type: if full_refresh {
                    "state_changed".into()
                } else {
                    "sparkline_changed".into()
                },
                data: provider.data.clone(),
                snapshot: provider,
            });
        } else {
            let _ = bus.update_snapshot(provider);
        }
        previous = Some(state.clone());
    }
}

fn ports_path() -> PathBuf {
    if let Some(path) = env::var_os("NOXFLOW_PORTS_FILE") {
        return PathBuf::from(path);
    }
    let root = env::var_os("NOXFLOW_DOTFILES_ROOT")
        .map(PathBuf::from)
        .or_else(|| {
            env::var_os("HOME").map(|home| PathBuf::from(home).join("Documents/code/dotfiles"))
        });
    root.map(|root| root.join("ai/system/PORTS.md"))
        .unwrap_or_else(|| PathBuf::from("ai/system/PORTS.md"))
}

fn read_ports(path: &Path) -> Vec<DevPort> {
    fs::read_to_string(path)
        .map(|text| parse_ports_markdown(&text))
        .unwrap_or_default()
}

fn extract_ports(cell: &str) -> Vec<(String, u16)> {
    let mut ports = Vec::new();
    let bytes = cell.as_bytes();
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b':' {
            let start = index + 1;
            let mut end = start;
            while end < bytes.len() && bytes[end].is_ascii_digit() && end - start < 5 {
                end += 1;
            }
            if end > start {
                if let Ok(port) = cell[start..end].parse::<u16>() {
                    if port > 0 {
                        // Only treat colon-prefixed numbers inside markdown
                        // code spans or after an IP/localhost as ports.
                        let prefix = &cell[..index];
                        let host = if prefix.contains("127.0.0.1") || prefix.contains("localhost") {
                            if prefix.contains("127.0.0.1") {
                                "127.0.0.1"
                            } else {
                                "localhost"
                            }
                        } else if prefix.ends_with('`') || prefix.trim_end().ends_with('/') {
                            "127.0.0.1"
                        } else {
                            index = end;
                            continue;
                        };
                        ports.push((host.into(), port));
                    }
                }
                index = end;
                continue;
            }
        }
        index += 1;
    }
    ports
}

/// Parse the reserved-port markdown table into structured entries.
pub fn parse_ports_markdown(markdown: &str) -> Vec<DevPort> {
    let mut ports = Vec::new();
    let mut seen = BTreeSet::new();
    for line in markdown.lines() {
        let line = line.trim();
        if !line.starts_with('|') || !line.ends_with('|') {
            continue;
        }
        let cells: Vec<&str> = line
            .trim_matches('|')
            .split('|')
            .map(str::trim)
            .collect();
        if cells.len() < 2 {
            continue;
        }
        let service = cells[0].trim_matches('`').trim().to_owned();
        if service.is_empty() || service.eq_ignore_ascii_case("service") {
            continue;
        }
        let mut found = Vec::new();
        for cell in cells.iter().skip(1) {
            found.extend(extract_ports(cell));
        }
        for (host, port) in found {
            if !seen.insert((service.clone(), host.clone(), port)) {
                continue;
            }
            ports.push(DevPort {
                service: service.clone(),
                url: format!("http://{host}:{port}"),
                host,
                port,
            });
        }
    }
    ports
}

fn read_docker() -> (bool, Vec<Value>, Option<String>) {
    let output = Command::new("docker")
        .args(["ps", "--format", "{{json .}}"])
        .output();
    let output = match output {
        Ok(output) => output,
        Err(error) => return (false, Vec::new(), Some(error.to_string())),
    };
    if !output.status.success() {
        let message = String::from_utf8_lossy(&output.stderr).trim().to_owned();
        return (
            false,
            Vec::new(),
            Some(if message.is_empty() {
                "docker daemon unavailable".into()
            } else {
                message
            }),
        );
    }
    let text = String::from_utf8_lossy(&output.stdout);
    let containers: Vec<Value> = text
        .lines()
        .filter(|line| !line.trim().is_empty())
        .filter_map(|line| serde_json::from_str::<Value>(line).ok())
        .map(normalize_container)
        .collect();
    (true, containers, None)
}

fn normalize_container(raw: Value) -> Value {
    let field = |key: &str| raw.get(key).cloned().unwrap_or(Value::Null);
    json!({
        "id": field("ID"),
        "name": field("Names"),
        "image": field("Image"),
        "status": field("Status"),
        "state": field("State"),
        "ports": field("Ports"),
        "health": field("HealthStatus"),
        "running_for": field("RunningFor"),
        "raw": raw,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_ports_markdown_rows_and_multiple_ports() {
        let markdown = "# Ports\n\n| Service | Local Bind | Staging |\n|---|---|---|\n| `noxorigin` Core API | `127.0.0.1:3001` | auth.example |\n| `nox-tickets` API / Web | `127.0.0.1:3011` / `:3012` | tickets.example |\n| `llama-router.service` | `127.0.0.1:8080` | local |\n";
        let ports = parse_ports_markdown(markdown);
        let summary: Vec<(u16, &str)> = ports
            .iter()
            .map(|port| (port.port, port.url.as_str()))
            .collect();
        assert!(summary.contains(&(3001, "http://127.0.0.1:3001")));
        assert!(summary.contains(&(3011, "http://127.0.0.1:3011")));
        assert!(summary.contains(&(3012, "http://127.0.0.1:3012")));
        assert!(summary.contains(&(8080, "http://127.0.0.1:8080")));
        assert_eq!(ports.len(), 4);
    }

    #[test]
    fn normalizes_docker_ps_json_lines() {
        let raw = json!({
            "ID": "abc123",
            "Names": "redis",
            "Image": "redis:7-alpine",
            "Status": "Up 2 hours",
            "State": "running",
            "Ports": "127.0.0.1:6379->6379/tcp",
            "HealthStatus": "healthy"
        });
        let container = normalize_container(raw);
        assert_eq!(container["name"], json!("redis"));
        assert_eq!(container["state"], json!("running"));
        assert_eq!(container["health"], json!("healthy"));
    }

    #[test]
    fn snapshot_exposes_ports_containers_and_sparklines() {
        let state = DevResourcesState {
            ports: vec![DevPort {
                service: "api".into(),
                host: "127.0.0.1".into(),
                port: 3001,
                url: "http://127.0.0.1:3001".into(),
            }],
            docker_available: true,
            containers: vec![json!({"name": "redis"})],
            sparklines: Sparklines {
                cpu: vec![12.5],
                memory: vec![40.0],
                network: vec![100.0],
                load: vec![0.5],
            },
            ..Default::default()
        };
        let provider = state.snapshot(ProviderStatus::Available);
        assert_eq!(provider.data["ports"][0]["port"], json!(3001));
        assert_eq!(provider.data["docker_available"], json!(true));
        assert_eq!(provider.data["docker"]["containers"][0]["name"], json!("redis"));
        assert_eq!(provider.data["sparklines"]["cpu"][0], json!(12.5));
        assert_eq!(provider.data["memory_sparkline"][0], json!(40.0));
    }

    #[test]
    fn sparklines_are_bounded() {
        let mut queue = VecDeque::new();
        for value in 0..(SPARKLINE_LEN + 10) {
            push_bounded(&mut queue, value as f64);
        }
        assert_eq!(queue.len(), SPARKLINE_LEN);
        assert_eq!(*queue.front().unwrap(), 10.0);
    }

    #[test]
    fn missing_ports_file_yields_empty_list() {
        assert!(read_ports(Path::new("/does/not/exist/PORTS.md")).is_empty());
    }
}
