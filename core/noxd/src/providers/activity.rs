//! Live agent/build activity provider.
//!
//! Scans `/proc` directly (no `ps` or `tmux` subprocesses) for running
//! `omp` / `opencode` agents and `cargo` / `pnpm` builds. Each match carries
//! elapsed seconds and, when inherited from the process environment, the
//! `TMUX_PANE` target so the island can jump straight to that pane.

use crate::{EventBus, ProviderEvent};
use noxflow_ipc::{ProviderState, ProviderStatus};
use serde_json::{json, Value};
use std::{
    collections::BTreeMap,
    fs, io,
    path::Path,
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc,
    },
    thread,
    time::Duration,
};

pub const PROVIDER: &str = "activity";
pub const SCAN_INTERVAL: Duration = Duration::from_secs(2);

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ActivityItem {
    pub kind: String,
    pub command: String,
    pub process: String,
    pub pid: u32,
    pub elapsed_seconds: u64,
    pub tmux_pane: Option<String>,
}

impl ActivityItem {
    fn value(&self) -> Value {
        json!({
            "kind": self.kind,
            "command": self.command,
            "process": self.process,
            "pid": self.pid,
            "elapsed_seconds": self.elapsed_seconds,
            "tmux_pane": self.tmux_pane,
        })
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ActivitySnapshot {
    pub items: Vec<ActivityItem>,
}

impl ActivitySnapshot {
    pub fn snapshot(&self, status: ProviderStatus) -> ProviderState {
        let agents: Vec<Value> = self
            .items
            .iter()
            .filter(|item| item.kind == "agent")
            .map(ActivityItem::value)
            .collect();
        let builds: Vec<Value> = self
            .items
            .iter()
            .filter(|item| item.kind == "build")
            .map(ActivityItem::value)
            .collect();
        let dictation: Vec<Value> = self
            .items
            .iter()
            .filter(|item| item.kind == "dictation")
            .map(ActivityItem::value)
            .collect();
        let primary = self
            .items
            .iter()
            .find(|item| item.kind == "agent")
            .or_else(|| self.items.iter().find(|item| item.kind != "dictation"))
            .or_else(|| self.items.first());
        let kind = primary.map(|item| item.kind.clone()).unwrap_or_default();
        let mut data = BTreeMap::from([
            ("active".into(), json!(!self.items.is_empty())),
            (
                "agent_active".into(),
                json!(self.items.iter().any(|item| item.kind == "agent")),
            ),
            (
                "build_active".into(),
                json!(self.items.iter().any(|item| item.kind == "build")),
            ),
            (
                "dictation_active".into(),
                json!(self.items.iter().any(|item| item.kind == "dictation")),
            ),
            ("kind".into(), json!(kind)),
            ("count".into(), json!(self.items.len())),
            (
                "items".into(),
                json!(self
                    .items
                    .iter()
                    .map(ActivityItem::value)
                    .collect::<Vec<_>>()),
            ),
            ("agents".into(), json!(agents)),
            ("builds".into(), json!(builds)),
            ("dictation".into(), json!(dictation)),
            (
                "command".into(),
                json!(primary.map(|item| item.command.clone()).unwrap_or_default()),
            ),
            ("pid".into(), json!(primary.map(|item| item.pid))),
            (
                "elapsed_seconds".into(),
                json!(primary.map(|item| item.elapsed_seconds).unwrap_or(0)),
            ),
            (
                "tmux_pane".into(),
                json!(primary
                    .and_then(|item| item.tmux_pane.clone())
                    .unwrap_or_default()),
            ),
        ]);
        data.insert(
            "processes".into(),
            json!(self
                .items
                .iter()
                .map(ActivityItem::value)
                .collect::<Vec<_>>()),
        );
        ProviderState {
            provider: PROVIDER.into(),
            status,
            data,
        }
    }
}

#[derive(Debug, Clone)]
struct ActivityEvent {
    event_type: String,
    data: BTreeMap<String, Value>,
    snapshot: ProviderState,
}
impl ProviderEvent for ActivityEvent {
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
            .map_err(|_| io::Error::new(io::ErrorKind::BrokenPipe, "activity provider stopped"))
    }
}

pub fn start(bus: EventBus, stop: Arc<AtomicBool>) -> (thread::JoinHandle<()>, Control) {
    let (sender, receiver) = mpsc::channel();
    let control = Control { sender };
    let thread = thread::spawn(move || run(bus, stop, receiver));
    (thread, control)
}

fn run(bus: EventBus, stop: Arc<AtomicBool>, receiver: mpsc::Receiver<CommandRequest>) {
    let mut previous: Option<ActivitySnapshot> = None;
    let mut first = true;
    while !stop.load(Ordering::Relaxed) {
        let mut refresh = first;
        first = false;
        match receiver.recv_timeout(SCAN_INTERVAL) {
            Ok(CommandRequest::Refresh) => refresh = true,
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
        }
        while receiver.try_recv().is_ok() {
            refresh = true;
        }
        if !refresh {
            continue;
        }
        let snapshot = scan_activity();
        let provider = snapshot.snapshot(ProviderStatus::Available);
        let signature_changed = previous.as_ref() != Some(&snapshot);
        if signature_changed {
            let _ = bus.publish(ActivityEvent {
                event_type: "state_changed".into(),
                data: provider.data.clone(),
                snapshot: provider,
            });
        } else {
            let _ = bus.update_snapshot(provider);
        }
        previous = Some(snapshot);
    }
}

fn read_uptime_seconds() -> Option<f64> {
    let text = fs::read_to_string("/proc/uptime").ok()?;
    text.split_whitespace().next()?.parse().ok()
}

fn clock_ticks() -> u64 {
    let ticks = unsafe { libc::sysconf(libc::_SC_CLK_TCK) };
    if ticks > 0 {
        ticks as u64
    } else {
        100
    }
}

/// `/proc/<pid>/stat` starttime (field 22) converted to elapsed seconds.
pub fn elapsed_seconds(starttime_ticks: u64, uptime: f64, hz: u64) -> u64 {
    if hz == 0 || uptime <= 0.0 {
        return 0;
    }
    let started = starttime_ticks as f64 / hz as f64;
    (uptime - started).max(0.0).round() as u64
}

fn parse_stat(stat: &str) -> Option<(char, u64)> {
    // comm may contain spaces/parens; fields after the final ')' are stable.
    let close = stat.rfind(')')?;
    let rest = stat.get(close + 2..)?;
    let fields: Vec<&str> = rest.split_whitespace().collect();
    let state = fields.first()?.chars().next()?;
    // rest[0] is field 3 (state), so field 22 is at index 19.
    let starttime = fields.get(19)?.parse().ok()?;
    Some((state, starttime))
}

fn tmux_pane_from_environ(environ: &[u8]) -> Option<String> {
    for entry in environ.split(|byte| *byte == 0) {
        if let Some(value) = entry.strip_prefix(b"TMUX_PANE=") {
            let pane = String::from_utf8_lossy(value).trim().to_owned();
            if !pane.is_empty() {
                return Some(pane);
            }
        }
    }
    None
}

fn base_name(arg: &str) -> &str {
    arg.rsplit('/').next().unwrap_or(arg)
}

/// Classify a process using its comm and argv. Returns (kind, command label).
pub fn classify_process<'a>(comm: &'a str, args: &'a [String]) -> Option<(&'static str, &'a str)> {
    let comm = comm.trim();
    let first = args.first().map(|arg| base_name(arg)).unwrap_or(comm);
    let cmdline = args.join(" ").to_ascii_lowercase();
    if comm.contains("nox-whisper")
        || comm.contains("whisper-dictation")
        || cmdline.contains("nox-whisper")
        || cmdline.contains("whisper-dictation")
    {
        return Some(("dictation", "dictation"));
    }
    if comm == "omp" || first == "omp" || cmdline.contains("/omp ") {
        return Some(("agent", "omp"));
    }
    if comm == "opencode" || first == "opencode" || cmdline.contains("/opencode") {
        return Some(("agent", "opencode"));
    }
    if comm == "cargo" || first == "cargo" {
        return Some(("build", "cargo"));
    }
    if comm == "pnpm" || first == "pnpm" || cmdline.contains("/pnpm") {
        return Some(("build", "pnpm"));
    }
    None
}

pub fn scan_proc(root: &Path) -> ActivitySnapshot {
    let uptime = read_uptime_seconds().unwrap_or(0.0);
    let hz = clock_ticks();
    let mut items = Vec::new();
    let Ok(entries) = fs::read_dir(root) else {
        return ActivitySnapshot::default();
    };
    for entry in entries.flatten() {
        let Some(pid) = entry.file_name().to_string_lossy().parse::<u32>().ok() else {
            continue;
        };
        let base = entry.path();
        let Some(comm) = fs::read_to_string(base.join("comm")).ok() else {
            continue;
        };
        let Some(stat_text) = fs::read_to_string(base.join("stat")).ok() else {
            continue;
        };
        let Some((state, starttime)) = parse_stat(&stat_text) else {
            continue;
        };
        if state == 'Z' || state == 'X' {
            continue;
        }
        let Ok(cmdline) = fs::read(base.join("cmdline")) else {
            continue;
        };
        let args: Vec<String> = cmdline
            .split(|byte| *byte == 0)
            .filter(|part| !part.is_empty())
            .map(|part| String::from_utf8_lossy(part).into_owned())
            .collect();
        let Some((kind, command)) = classify_process(comm.trim(), &args) else {
            continue;
        };
        let tmux_pane = fs::read(base.join("environ"))
            .ok()
            .and_then(|environ| tmux_pane_from_environ(&environ));
        items.push(ActivityItem {
            kind: kind.into(),
            command: command.into(),
            process: comm.trim().into(),
            pid,
            elapsed_seconds: elapsed_seconds(starttime, uptime, hz),
            tmux_pane,
        });
    }
    items.sort_by_key(|item| (std::cmp::Reverse(item.elapsed_seconds), item.pid));
    ActivitySnapshot { items }
}

pub fn scan_activity() -> ActivitySnapshot {
    scan_proc(Path::new("/proc"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(values: &[&str]) -> Vec<String> {
        values.iter().map(|value| (*value).to_owned()).collect()
    }

    #[test]
    fn classifies_agents_builds_and_dictation() {
        assert_eq!(
            classify_process("omp", &args(&["/usr/bin/omp", "-p"])),
            Some(("agent", "omp"))
        );
        assert_eq!(
            classify_process("node", &args(&["/usr/local/bin/opencode", "run"])),
            Some(("agent", "opencode"))
        );
        assert_eq!(
            classify_process("cargo", &args(&["cargo", "build"])),
            Some(("build", "cargo"))
        );
        assert_eq!(
            classify_process("node", &args(&["/usr/bin/pnpm", "test"])),
            Some(("build", "pnpm"))
        );
        assert_eq!(
            classify_process("nox-whisper", &args(&["nox-whisper"])),
            Some(("dictation", "dictation"))
        );
        assert_eq!(classify_process("bash", &args(&["bash"])), None);
    }

    #[test]
    fn extracts_tmux_pane_from_environment() {
        let environ = b"HOME=/home/n\nTMUX=/tmp/tmux-1000/default,1,0\0TMUX_PANE=%3\0";
        assert_eq!(tmux_pane_from_environ(environ), Some("%3".into()));
        assert_eq!(tmux_pane_from_environ(b"PATH=/bin\0"), None);
    }

    #[test]
    fn parses_proc_stat_with_parentheses_in_command() {
        let stat = "1234 (weird ) name) S 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 500 20";
        let (state, starttime) = parse_stat(stat).unwrap();
        assert_eq!(state, 'S');
        assert_eq!(starttime, 500);
    }

    #[test]
    fn snapshot_exposes_primary_activity_and_arrays() {
        let snapshot = ActivitySnapshot {
            items: vec![ActivityItem {
                kind: "agent".into(),
                command: "omp".into(),
                process: "omp".into(),
                pid: 42,
                elapsed_seconds: 75,
                tmux_pane: Some("%3".into()),
            }],
        };
        let provider = snapshot.snapshot(ProviderStatus::Available);
        assert_eq!(provider.data["active"], json!(true));
        assert_eq!(provider.data["kind"], json!("agent"));
        assert_eq!(provider.data["command"], json!("omp"));
        assert_eq!(provider.data["tmux_pane"], json!("%3"));
        assert_eq!(provider.data["agents"].as_array().unwrap().len(), 1);
    }

    #[test]
    fn elapsed_is_clamped_and_integer_seconds() {
        assert_eq!(elapsed_seconds(100, 12.5, 100), 12);
        assert_eq!(elapsed_seconds(5000, 12.5, 100), 0);
    }
}
