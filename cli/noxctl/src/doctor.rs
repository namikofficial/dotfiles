use crate::{command_exists, print_json, Client, CliError};
use noxflow_config::ConfigLoader;
use noxflow_ipc::Request;
use serde_json::{json, Value};
use std::fs;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

const JOURNALCTL: &str = "/usr/bin/journalctl";

struct Check {
    name: &'static str,
    status: &'static str,
    detail: String,
}

impl Check {
    fn ok(name: &'static str, detail: impl Into<String>) -> Self {
        Self {
            name,
            status: "ok",
            detail: detail.into(),
        }
    }
    fn warn(name: &'static str, detail: impl Into<String>) -> Self {
        Self {
            name,
            status: "warn",
            detail: detail.into(),
        }
    }
    fn fail(name: &'static str, detail: impl Into<String>) -> Self {
        Self {
            name,
            status: "fail",
            detail: detail.into(),
        }
    }
    fn skip(name: &'static str, detail: impl Into<String>) -> Self {
        Self {
            name,
            status: "skip",
            detail: detail.into(),
        }
    }
}

pub(crate) fn run(
    client: &Client,
    json: bool,
    full: bool,
    perf: bool,
    fix: bool,
) -> Result<(), CliError> {
    let mut fixes = Vec::new();
    if fix {
        apply_fixes(&mut fixes);
    }
    let mut checks = Vec::new();

    match client.request(Request::GetVersion, "doctor-version") {
        Ok(response) => checks.push(Check::ok("daemon", format!("{response:?}"))),
        Err(error) => checks.push(Check::fail("daemon", error.message())),
    }
    match ConfigLoader::default().load() {
        Ok(_) => checks.push(Check::ok("config", "configuration valid")),
        Err(errors) => checks.push(Check::fail(
            "config",
            errors
                .iter()
                .map(ToString::to_string)
                .collect::<Vec<_>>()
                .join("; "),
        )),
    }
    checks.push(Check::ok(
        "socket",
        client.socket.display().to_string(),
    ));

    if full {
        for program in ["systemctl", "qmllint", "quickshell"] {
            if command_exists(program) {
                checks.push(Check::ok("dependency", format!("{program} available")));
            } else {
                checks.push(Check::fail(
                    "dependency",
                    format!("required command unavailable: {program}"),
                ));
            }
        }
        let shell_active = command_exists("systemctl")
            && Command::new("systemctl")
                .args(["--user", "is-active", "--quiet", "noxflow-shell.service"])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .is_ok_and(|status| status.success());
        if shell_active {
            checks.push(Check::ok("shell", "noxflow-shell.service active"));
            let start = Command::new("systemctl")
                .args([
                    "--user",
                    "show",
                    "noxflow-shell.service",
                    "-p",
                    "ActiveEnterTimestamp",
                    "--value",
                ])
                .output()
                .ok()
                .map(|output| String::from_utf8_lossy(&output.stdout).trim().to_owned())
                .filter(|value| !value.is_empty())
                .unwrap_or_else(|| "-2 minutes".into());
            let logs = Command::new(JOURNALCTL)
                .args([
                    "--user",
                    "-u",
                    "noxflow-shell.service",
                    "--since",
                    &start,
                    "--no-pager",
                    "-o",
                    "cat",
                ])
                .output();
            match logs {
                Ok(output)
                    if String::from_utf8_lossy(&output.stdout).contains("noxd IPC subscribed") =>
                {
                    checks.push(Check::ok("shell.ipc", "shell connected to noxd"))
                }
                Ok(_) => checks.push(Check::fail(
                    "shell.ipc",
                    "Quickshell launched but did not connect to noxd",
                )),
                Err(error) => checks.push(Check::fail(
                    "shell.ipc",
                    format!("unable to read shell journal: {error}"),
                )),
            }
        } else {
            checks.push(Check::fail(
                "shell",
                "noxflow-shell.service is not active",
            ));
        }
    }

    let perf_value = if perf {
        Some(run_perf(&mut checks))
    } else {
        None
    };

    let failed = checks.iter().any(|check| check.status == "fail");
    if json {
        let checks_value: Vec<Value> = checks
            .iter()
            .map(|check| {
                json!({
                    "name": check.name,
                    "status": check.status,
                    "detail": check.detail,
                })
            })
            .collect();
        print_json(&json!({
            "ok": !failed,
            "checks": checks_value,
            "fixes": fixes,
            "perf": perf_value,
        }));
    } else {
        for fix in &fixes {
            println!(
                "fixed  {}: {}",
                fix["action"].as_str().unwrap_or("fix"),
                fix["detail"].as_str().unwrap_or_default()
            );
        }
        for check in &checks {
            println!("{:5} {}: {}", check.status, check.name, check.detail);
        }
    }
    if failed {
        Err(CliError::Local("doctor found failing checks".into()))
    } else {
        Ok(())
    }
}

fn apply_fixes(fixes: &mut Vec<Value>) {
    let completions = crate::tools::cache_completions_dir();
    match fs::create_dir_all(&completions) {
        Ok(()) => fixes.push(json!({
            "action": "ensure-completions-cache",
            "ok": true,
            "detail": completions.display().to_string(),
        })),
        Err(error) => fixes.push(json!({
            "action": "ensure-completions-cache",
            "ok": false,
            "detail": error.to_string(),
        })),
    }
    if command_exists("systemctl") {
        let output = Command::new("systemctl")
            .args([
                "--user",
                "reset-failed",
                "noxd.service",
                "noxflow-shell.service",
            ])
            .stdin(Stdio::null())
            .output();
        match output {
            Ok(output) if output.status.success() => fixes.push(json!({
                "action": "reset-failed-units",
                "ok": true,
                "detail": "noxd.service noxflow-shell.service",
            })),
            Ok(output) => fixes.push(json!({
                "action": "reset-failed-units",
                "ok": false,
                "detail": String::from_utf8_lossy(&output.stderr).trim(),
            })),
            Err(error) => fixes.push(json!({
                "action": "reset-failed-units",
                "ok": false,
                "detail": error.to_string(),
            })),
        }
    }
}

fn run_perf(checks: &mut Vec<Check>) -> Value {
    let zsh_ms = measure_zsh_startup();
    if let Some(ms) = zsh_ms {
        let detail = format!("{ms:.1} ms (target <100 ms)");
        checks.push(if ms <= 100.0 {
            Check::ok("perf.zsh_startup", detail)
        } else {
            Check::warn("perf.zsh_startup", detail)
        });
    } else {
        checks.push(Check::skip(
            "perf.zsh_startup",
            "zsh is unavailable or failed to start",
        ));
    }

    let (rss_mib, processes) = stack_rss_mib();
    let detail = format!("{rss_mib:.1} MiB across {processes} process(es) (target <250 MiB)");
    checks.push(if rss_mib <= 250.0 {
        Check::ok("perf.stack_rss", detail)
    } else {
        Check::warn("perf.stack_rss", detail)
    });

    let wakeups = idle_wakeups_per_second();
    if let Some(rate) = wakeups {
        checks.push(Check {
            name: "perf.idle_wakeups",
            status: "ok",
            detail: format!("{rate:.0} context switches/s"),
        });
    } else {
        checks.push(Check::skip(
            "perf.idle_wakeups",
            "unable to sample /proc/stat",
        ));
    }

    let (scx_state, scx_ops, scx_active) = scx_lavd_state();
    let detail = format!(
        "active={scx_active} state={} ops={}",
        scx_state.as_deref().unwrap_or("unavailable"),
        scx_ops.as_deref().unwrap_or("unavailable")
    );
    checks.push(if scx_active {
        Check::ok("perf.scx_lavd", detail)
    } else {
        Check::warn("perf.scx_lavd", detail)
    });

    let nvidia = nvidia_d3cold_state();
    let detail = format!(
        "present={} runtime={} d3cold_allowed={}",
        nvidia["present"].as_bool().unwrap_or(false),
        nvidia["runtime_status"].as_str().unwrap_or("unavailable"),
        nvidia["d3cold_allowed"].as_bool().unwrap_or(false)
    );
    checks.push(if nvidia["ok"].as_bool() == Some(true) {
        Check::ok("perf.nvidia_d3cold", detail)
    } else {
        Check::warn("perf.nvidia_d3cold", detail)
    });

    json!({
        "zsh_startup_ms": {
            "value": zsh_ms,
            "target_ms": 100.0,
            "ok": zsh_ms.is_some_and(|ms| ms <= 100.0),
        },
        "stack_rss_mib": {
            "value": (rss_mib * 10.0).round() / 10.0,
            "processes": processes,
            "target_mib": 250.0,
            "ok": rss_mib <= 250.0,
        },
        "idle_wakeups_per_sec": {
            "value": wakeups.map(|rate| rate.round()),
        },
        "scx_lavd": {
            "active": scx_active,
            "state": scx_state,
            "ops": scx_ops,
            "ok": scx_active,
        },
        "nvidia_d3cold": nvidia,
    })
}

fn measure_zsh_startup() -> Option<f64> {
    if !command_exists("zsh") {
        return None;
    }
    let mut best: Option<f64> = None;
    for _ in 0..3 {
        let started = Instant::now();
        let status = Command::new("zsh")
            .args(["-i", "-c", "exit"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .ok()?;
        if !status.success() {
            return None;
        }
        let ms = started.elapsed().as_secs_f64() * 1000.0;
        best = Some(best.map_or(ms, |current| current.min(ms)));
    }
    best
}

fn stack_rss_mib() -> (f64, usize) {
    let mut total_kib = 0u64;
    let mut count = 0usize;
    let Ok(entries) = fs::read_dir("/proc") else {
        return (0.0, 0);
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(name) = name.to_str() else {
            continue;
        };
        if !name.bytes().all(|byte| byte.is_ascii_digit()) {
            continue;
        }
        let comm = fs::read_to_string(entry.path().join("comm")).unwrap_or_default();
        let comm = comm.trim();
        if !matches!(comm, "noxd" | "quickshell" | "noxflow-shell") {
            continue;
        }
        let status = fs::read_to_string(entry.path().join("status")).unwrap_or_default();
        if let Some(kib) = status
            .lines()
            .find(|line| line.starts_with("VmRSS:"))
            .and_then(|line| line.split_whitespace().nth(1))
            .and_then(|value| value.parse::<u64>().ok())
        {
            total_kib += kib;
            count += 1;
        }
    }
    (total_kib as f64 / 1024.0, count)
}

fn context_switches() -> Option<u64> {
    let text = fs::read_to_string("/proc/stat").ok()?;
    text.lines()
        .find(|line| line.starts_with("ctxt "))
        .and_then(|line| line.split_whitespace().nth(1))
        .and_then(|value| value.parse::<u64>().ok())
}

fn idle_wakeups_per_second() -> Option<f64> {
    let first = context_switches()?;
    let started = Instant::now();
    std::thread::sleep(Duration::from_millis(250));
    let second = context_switches()?;
    let elapsed = started.elapsed().as_secs_f64();
    if elapsed <= 0.0 {
        return None;
    }
    Some((second.saturating_sub(first)) as f64 / elapsed)
}

fn scx_lavd_state() -> (Option<String>, Option<String>, bool) {
    let state = fs::read_to_string("/sys/kernel/sched_ext/state")
        .ok()
        .map(|value| value.trim().to_owned());
    let ops = fs::read_to_string("/sys/kernel/sched_ext/root/ops")
        .ok()
        .map(|value| value.trim().to_owned());
    let active = state.as_deref() == Some("enabled")
        && ops
            .as_deref()
            .is_some_and(|ops| ops.contains("scx_lavd"));
    (state, ops, active)
}

fn nvidia_d3cold_state() -> Value {
    let Ok(entries) = fs::read_dir("/sys/bus/pci/devices") else {
        return json!({
            "present": false,
            "runtime_status": Value::Null,
            "d3cold_allowed": false,
            "suspended": false,
            "ok": false,
        });
    };
    let mut devices: Vec<PathBuf> = entries.flatten().map(|entry| entry.path()).collect();
    devices.sort();
    for device in devices {
        let vendor = fs::read_to_string(device.join("vendor")).unwrap_or_default();
        if vendor.trim() != "0x10de" {
            continue;
        }
        let class = fs::read_to_string(device.join("class")).unwrap_or_default();
        if !class.trim().starts_with("0x03") {
            continue;
        }
        let runtime_status = fs::read_to_string(device.join("power/runtime_status"))
            .map(|value| value.trim().to_owned())
            .unwrap_or_default();
        let d3cold_allowed = fs::read_to_string(device.join("d3cold_allowed"))
            .map(|value| value.trim() == "1")
            .unwrap_or(false);
        let suspended = runtime_status == "suspended";
        return json!({
            "present": true,
            "device": device.file_name().map(|name| name.to_string_lossy().into_owned()),
            "runtime_status": runtime_status,
            "d3cold_allowed": d3cold_allowed,
            "suspended": suspended,
            "ok": suspended && d3cold_allowed,
        });
    }
    json!({
        "present": false,
        "runtime_status": Value::Null,
        "d3cold_allowed": false,
        "suspended": false,
        "ok": false,
    })
}
