use crate::{cache_home, command_exists, print_json, state_home, validate_name, CliError, Client};
use clap::{Args, Subcommand};
use noxflow_ipc::{ProviderStatus, Request, Response};
use serde_json::{json, Value};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::os::unix::fs::OpenOptionsExt;
use std::path::PathBuf;
use std::process::{Command, Output, Stdio};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

#[derive(Args, Debug)]
pub(crate) struct WatchArgs {
    /// Provider to subscribe to (defaults to every provider).
    provider: Option<String>,
    /// Additional provider filter (repeatable).
    #[arg(long = "provider", value_name = "NAME")]
    providers: Vec<String>,
    /// Event type filter (repeatable).
    #[arg(long = "event-type", value_name = "TYPE")]
    event_types: Vec<String>,
    /// Stop after receiving this many events.
    #[arg(long)]
    count: Option<usize>,
    /// Stop after this many milliseconds (default: until disconnected).
    #[arg(long)]
    duration_ms: Option<u64>,
}

pub(crate) fn run_watch(cli: &Client, json: bool, args: WatchArgs) -> Result<(), CliError> {
    let mut providers = args.providers;
    if let Some(provider) = args.provider {
        providers.push(provider);
    }
    for provider in &providers {
        validate_name(provider)?;
    }
    let read_timeout = args.duration_ms.map(Duration::from_millis).or(None);
    let mut stream = cli.subscribe(providers, args.event_types, read_timeout)?;
    let mut received = 0usize;
    if args.count == Some(0) {
        return Ok(());
    }
    loop {
        match stream.read_line() {
            Ok(Some(line)) => {
                let line = line.trim();
                if line.is_empty() {
                    continue;
                }
                let value: Value = serde_json::from_str(line).map_err(|error| {
                    CliError::Protocol(format!("invalid event from noxd: {error}"))
                })?;
                if json {
                    println!("{}", serde_json::to_string(&value).unwrap_or_default());
                } else {
                    print_event(&value);
                }
                io::stdout()
                    .flush()
                    .map_err(|error| CliError::Local(error.to_string()))?;
                received += 1;
                if args.count.is_some_and(|count| received >= count) {
                    break;
                }
            }
            Ok(None) => break,
            Err(error)
                if matches!(
                    error.kind(),
                    io::ErrorKind::TimedOut | io::ErrorKind::WouldBlock
                ) =>
            {
                break
            }
            Err(error) => return Err(CliError::Local(format!("watch stream failed: {error}"))),
        }
    }
    Ok(())
}

fn print_event(value: &Value) {
    let provider = value["provider"].as_str().unwrap_or("?");
    let event_type = value["event_type"].as_str().unwrap_or("?");
    let data = value.get("data").cloned().unwrap_or(Value::Null);
    println!(
        "{provider} {event_type} {}",
        serde_json::to_string(&data).unwrap_or_default()
    );
}

fn hostname() -> String {
    fs::read_to_string("/etc/hostname")
        .ok()
        .map(|value| value.trim().to_owned())
        .filter(|value| !value.is_empty())
        .or_else(|| env::var("HOSTNAME").ok())
        .unwrap_or_else(|| "unknown".into())
}

fn kernel_release() -> String {
    fs::read_to_string("/proc/sys/kernel/osrelease")
        .map(|value| value.trim().to_owned())
        .unwrap_or_else(|_| "unknown".into())
}

fn uptime_seconds() -> Option<f64> {
    fs::read_to_string("/proc/uptime")
        .ok()?
        .split_whitespace()
        .next()?
        .parse()
        .ok()
}

fn load_average() -> [Option<f64>; 3] {
    let text = fs::read_to_string("/proc/loadavg").unwrap_or_default();
    let mut fields = text.split_whitespace();
    let mut next = || fields.next().and_then(|value| value.parse::<f64>().ok());
    [next(), next(), next()]
}

fn memory_summary() -> (Option<f64>, Option<f64>) {
    let text = fs::read_to_string("/proc/meminfo").unwrap_or_default();
    let field = |name: &str| {
        text.lines()
            .find(|line| line.starts_with(name))
            .and_then(|line| line.split_whitespace().nth(1))
            .and_then(|value| value.parse::<f64>().ok())
            .map(|kib| kib / 1024.0)
    };
    (field("MemTotal:"), field("MemAvailable:"))
}

fn format_duration(seconds: f64) -> String {
    let total = seconds.max(0.0) as u64;
    let hours = total / 3600;
    let minutes = (total % 3600) / 60;
    if hours > 0 {
        format!("{hours}h {minutes}m")
    } else {
        format!("{minutes}m")
    }
}

fn snapshot_data() -> Value {
    let (total, available) = memory_summary();
    let used = match (total, available) {
        (Some(total), Some(available)) => Some(total - available),
        _ => None,
    };
    json!({
        "created_at": SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|duration| duration.as_secs())
            .unwrap_or(0),
        "hostname": hostname(),
        "kernel": kernel_release(),
        "uptime_seconds": uptime_seconds(),
        "load_average": load_average(),
        "memory_mib": {
            "total": total,
            "used": used,
            "available": available,
        },
    })
}

fn safe_label(label: &str) -> Result<String, CliError> {
    if !label.is_empty()
        && label.chars().all(|character| {
            character.is_ascii_alphanumeric() || matches!(character, '-' | '_' | '.')
        })
    {
        Ok(label.to_owned())
    } else {
        Err(CliError::Usage(
            "snapshot label may only contain letters, digits, dot, dash and underscore".into(),
        ))
    }
}

pub(crate) fn run_snapshot(json: bool, label: Option<String>) -> Result<(), CliError> {
    let mut snapshot = snapshot_data();
    let created = snapshot["created_at"].as_u64().unwrap_or(0);
    let suffix = match label {
        Some(label) => format!("-{}", safe_label(&label)?),
        None => String::new(),
    };
    let directory = state_home().join("noxctl/snapshots");
    fs::create_dir_all(&directory).map_err(|error| {
        CliError::Local(format!("unable to create {}: {error}", directory.display()))
    })?;
    let path = directory.join(format!("snapshot-{created}{suffix}.json"));
    let body = serde_json::to_string_pretty(&snapshot)
        .map_err(|error| CliError::Local(error.to_string()))?;
    let mut file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .mode(0o600)
        .open(&path)
        .map_err(|error| CliError::Local(format!("unable to write {}: {error}", path.display())))?;
    file.write_all(body.as_bytes())
        .and_then(|_| file.write_all(b"\n"))
        .map_err(|error| CliError::Local(format!("unable to write {}: {error}", path.display())))?;
    if json {
        snapshot["path"] = json!(path);
        print_json(&snapshot);
    } else {
        println!("snapshot: {}", path.display());
    }
    Ok(())
}

pub(crate) fn run_brief(client: &Client, json: bool) -> Result<(), CliError> {
    let mut data = snapshot_data();
    if let Ok(Response::State(state)) = client.request(Request::GetState, "brief-state") {
        let total = state.providers.len();
        let available = state
            .providers
            .values()
            .filter(|provider| provider.status == ProviderStatus::Available)
            .count();
        data["daemon"] = json!({
            "available": true,
            "providers_total": total,
            "providers_available": available,
        });
    } else {
        data["daemon"] = json!({"available": false});
    }

    if json {
        print_json(&data);
        return Ok(());
    }

    let uptime = data["uptime_seconds"]
        .as_f64()
        .map(format_duration)
        .unwrap_or_else(|| "unknown".into());
    println!(
        "{} · {} · up {}",
        data["hostname"].as_str().unwrap_or("unknown"),
        data["kernel"].as_str().unwrap_or("unknown"),
        uptime
    );
    let load = data["load_average"].as_array().cloned().unwrap_or_default();
    let load_text = load
        .iter()
        .map(|value| {
            value
                .as_f64()
                .map(|number| format!("{number:.2}"))
                .unwrap_or_else(|| "-".into())
        })
        .collect::<Vec<_>>()
        .join(" ");
    let total = data["memory_mib"]["total"].as_f64();
    let used = data["memory_mib"]["used"].as_f64();
    if let (Some(total), Some(used)) = (total, used) {
        println!(
            "load {load_text} · mem {:.1}/{:.1} GiB",
            used / 1024.0,
            total / 1024.0
        );
    } else {
        println!("load {load_text}");
    }
    if data["daemon"]["available"] == true {
        println!(
            "noxd: {}/{} providers available",
            data["daemon"]["providers_available"]
                .as_u64()
                .unwrap_or_default(),
            data["daemon"]["providers_total"]
                .as_u64()
                .unwrap_or_default()
        );
    } else {
        println!("noxd: unavailable");
    }
    Ok(())
}

pub(crate) fn run_demo(json: bool) -> Result<(), CliError> {
    let output = Command::new("hyprctl")
        .args(["eval", "_G.NOX_HYPR_DEMO()"])
        .stdin(Stdio::null())
        .output()
        .map_err(|error| CliError::Local(format!("unable to run hyprctl: {error}")))?;
    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_owned();
        return Err(CliError::Local(if stderr.is_empty() {
            format!("hyprctl failed with {}", output.status)
        } else {
            format!("hyprctl failed: {stderr}")
        }));
    }
    let stdout = String::from_utf8_lossy(&output.stdout).trim().to_owned();
    if json {
        print_json(&json!({"ok": true, "preset": "demo", "output": stdout}));
    } else if stdout.is_empty() {
        println!("demo workspace applied");
    } else {
        println!("{stdout}");
    }
    Ok(())
}

#[derive(Subcommand, Debug)]
pub(crate) enum AiCommand {
    /// Show the configured provider, endpoint, model and reachability.
    Status,
    /// List models exposed by the configured endpoint.
    Models,
    /// Send one prompt to the configured chat-completions endpoint.
    Ask { prompt: String },
}

fn ai_config(client: &Client) -> Result<(String, String, String), CliError> {
    let response = client.request(Request::GetSettings, "ai-settings")?;
    let Response::Settings(map) = response else {
        return Err(CliError::Protocol(
            "daemon returned an unexpected response to get_settings".into(),
        ));
    };
    let text = |key: &str| {
        map.settings
            .get(key)
            .and_then(Value::as_str)
            .map(str::to_owned)
            .or_else(|| {
                noxflow_config::default_setting(key)
                    .and_then(|value| value.as_str().map(str::to_owned))
            })
            .unwrap_or_default()
    };
    Ok((text("ai.provider"), text("ai.endpoint"), text("ai.model")))
}

fn endpoint_host_port(url: &str) -> Option<(String, u16)> {
    let rest = url
        .strip_prefix("http://")
        .or_else(|| url.strip_prefix("https://"))?;
    let authority = rest.split('/').next()?;
    if authority.is_empty() {
        return None;
    }
    let (host, port) = if let Some((host, port)) = authority.rsplit_once(':') {
        (host.to_owned(), port.parse::<u16>().ok()?)
    } else {
        (
            authority.to_owned(),
            if url.starts_with("https://") { 443 } else { 80 },
        )
    };
    Some((host, port))
}

fn reachable(url: &str) -> bool {
    let Some((host, port)) = endpoint_host_port(url) else {
        return false;
    };
    let Ok(mut addresses) = (host.as_str(), port).to_socket_addrs() else {
        return false;
    };
    let Some(address) = addresses.next() else {
        return false;
    };
    TcpStream::connect_timeout(&address, Duration::from_millis(300)).is_ok()
}

fn api_root(endpoint: &str) -> String {
    let trimmed = endpoint.trim_end_matches('/');
    if let Some(base) = trimmed.strip_suffix("/chat/completions") {
        base.to_owned()
    } else if trimmed.ends_with("/v1") {
        trimmed.to_owned()
    } else {
        format!("{trimmed}/v1")
    }
}

fn chat_url(endpoint: &str) -> String {
    if endpoint
        .trim_end_matches('/')
        .ends_with("/chat/completions")
    {
        endpoint.trim_end_matches('/').to_owned()
    } else {
        format!("{}/chat/completions", api_root(endpoint))
    }
}

fn run_curl(args: &[&str]) -> Result<Output, CliError> {
    if !command_exists("curl") {
        return Err(CliError::Local("curl is required for AI requests".into()));
    }
    let output = Command::new("curl")
        .args(["--noproxy", "*", "-fsS"])
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| CliError::Local(format!("unable to run curl: {error}")))?;
    if output.status.success() {
        Ok(output)
    } else {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_owned();
        Err(CliError::Local(if stderr.is_empty() {
            format!("curl failed with {}", output.status)
        } else {
            format!("curl failed: {stderr}")
        }))
    }
}

pub(crate) fn run_ai(client: &Client, json: bool, command: AiCommand) -> Result<(), CliError> {
    let (provider, endpoint, model) = ai_config(client)?;
    match command {
        AiCommand::Status => {
            let reachable = reachable(&endpoint);
            if json {
                print_json(&json!({
                    "provider": provider,
                    "endpoint": endpoint,
                    "model": model,
                    "reachable": reachable,
                }));
            } else {
                println!("provider: {provider}");
                println!("endpoint: {endpoint}");
                println!("model: {model}");
                println!("reachable: {}", if reachable { "yes" } else { "no" });
            }
            Ok(())
        }
        AiCommand::Models => {
            let url = format!("{}/models", api_root(&endpoint));
            let output = run_curl(&["--max-time", "5", &url])?;
            let parsed: Value = serde_json::from_slice(&output.stdout)
                .map_err(|error| CliError::Protocol(format!("invalid model list: {error}")))?;
            if json {
                print_json(&parsed);
            } else if let Some(models) = parsed["data"].as_array() {
                for model in models {
                    if let Some(id) = model["id"].as_str() {
                        println!("{id}");
                    }
                }
            } else {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&parsed).unwrap_or_default()
                );
            }
            Ok(())
        }
        AiCommand::Ask { prompt } => {
            let body = json!({
                "model": model,
                "messages": [{"role": "user", "content": prompt}],
                "stream": false,
            })
            .to_string();
            let url = chat_url(&endpoint);
            let output = run_curl(&[
                "--max-time",
                "120",
                "-H",
                "Content-Type: application/json",
                "--data-binary",
                &body,
                &url,
            ])?;
            let parsed: Value = serde_json::from_slice(&output.stdout)
                .map_err(|error| CliError::Protocol(format!("invalid chat response: {error}")))?;
            let content = parsed["choices"][0]["message"]["content"]
                .as_str()
                .unwrap_or_default()
                .to_owned();
            if json {
                print_json(&json!({"model": model, "content": content}));
            } else {
                println!("{content}");
            }
            Ok(())
        }
    }
}

#[derive(Subcommand, Debug)]
pub(crate) enum PlaybookCommand {
    /// List available browser-bridge playbooks.
    List,
    /// Run a playbook.
    Run {
        name: String,
        #[arg(long)]
        dry_run: bool,
    },
    /// Show the latest log for a playbook.
    Logs { name: String },
}

#[derive(Subcommand, Debug)]
pub(crate) enum BridgeCommand {
    /// Show browser-bridge connection and client status.
    Status,
    /// Follow bridge status updates.
    Subscribe,
    /// Peek the NoxOrigin workspace tab.
    PeekWs9,
    /// Pull the active AI tab back to the AI window.
    PullAiTab,
    /// Send the active tab to an agent window.
    SendActiveTab,
    /// Resume an awaiting human handoff.
    Resume { id: Option<String> },
    /// Abort an awaiting human handoff.
    Abort { id: Option<String> },
    /// Kill all bridge agents and queued browser work.
    KillAll,
    /// Inspect and run browser-bridge playbooks.
    Playbook {
        #[command(subcommand)]
        command: PlaybookCommand,
    },
}

fn bridge_ctl_path() -> Result<PathBuf, CliError> {
    let root = env::var_os("NOX_BROWSER_BRIDGE_DIR")
        .map(PathBuf::from)
        .or_else(|| {
            env::var_os("HOME")
                .map(|home| PathBuf::from(home).join("Documents/code/nox-browser-bridge"))
        })
        .ok_or_else(|| CliError::Local("HOME is not set".into()))?;
    let ctl = root.join("dist/server/ctl.js");
    if ctl.is_file() {
        Ok(ctl)
    } else {
        Err(CliError::Local(format!(
            "nox-browser-bridge control script unavailable at {}",
            ctl.display()
        )))
    }
}

pub(crate) fn run_bridge(json: bool, command: Option<BridgeCommand>) -> Result<(), CliError> {
    let ctl = bridge_ctl_path()?;
    let mut args: Vec<String> = vec![ctl.to_string_lossy().into_owned()];
    let mut wants_json = false;
    match command.unwrap_or(BridgeCommand::Status) {
        BridgeCommand::Status => {
            args.push("status".into());
            wants_json = true;
        }
        BridgeCommand::Subscribe => args.push("subscribe".into()),
        BridgeCommand::PeekWs9 => args.push("peek-ws9".into()),
        BridgeCommand::PullAiTab => args.push("pull-ai-tab".into()),
        BridgeCommand::SendActiveTab => args.push("send-active-tab".into()),
        BridgeCommand::Resume { id } => {
            args.push("resume".into());
            if let Some(id) = id {
                args.push(id);
            }
        }
        BridgeCommand::Abort { id } => {
            args.push("abort".into());
            if let Some(id) = id {
                args.push(id);
            }
        }
        BridgeCommand::KillAll => args.push("kill-all".into()),
        BridgeCommand::Playbook { command } => {
            args.push("playbook".into());
            match command {
                PlaybookCommand::List => {
                    args.push("list".into());
                    wants_json = true;
                }
                PlaybookCommand::Run { name, dry_run } => {
                    args.push("run".into());
                    args.push(name);
                    if dry_run {
                        args.push("--dry-run".into());
                    }
                    wants_json = true;
                }
                PlaybookCommand::Logs { name } => {
                    args.push("logs".into());
                    args.push(name);
                }
            }
        }
    }
    if json && wants_json {
        args.push("--json".into());
    }
    let status = Command::new("node")
        .args(&args)
        .status()
        .map_err(|error| CliError::Local(format!("unable to run node: {error}")))?;
    if status.success() {
        Ok(())
    } else {
        Err(CliError::Local(format!(
            "browser bridge command failed with {status}"
        )))
    }
}

pub(crate) fn cache_completions_dir() -> PathBuf {
    cache_home().join("zsh/completions")
}
