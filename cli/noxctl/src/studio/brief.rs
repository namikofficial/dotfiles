use super::*;

fn timer_date(value: &Value) -> Value {
    value
        .as_str()
        .filter(|text| !text.is_empty() && *text != "n/a")
        .and_then(|text| utc_date(Some(text), "+%Y-%m-%dT%H:%M:%SZ").ok())
        .map_or(Value::Null, |text| json!(text))
}

pub(super) fn run(cx: &Context, report: &mut Report) -> Result {
    let mut repos = Vec::new();
    let mut services = Vec::new();
    let mut timers = Vec::new();
    for repo in state::repos(cx)?.into_iter().filter(state::Repo::active) {
        match state::live(cx, &repo, &mut report.warnings) {
            Ok(value) => {
                if value["dirty"] == true || value["ahead"].as_u64().unwrap_or_default() > 0 {
                    report.warnings.push(format!(
                        "{} has local changes or unpushed commits",
                        repo.relative
                    ));
                }
                repos.push(value);
            }
            Err(error) => report.errors.push(format!("{}: {error}", repo.relative)),
        }
    }
    for (name, port) in timers::SERVICES {
        let active = unit_is_active(name);
        let url = if port == 4873 {
            "http://127.0.0.1:4873/-/ping"
        } else {
            "http://127.0.0.1:4311/api/autopilot/config"
        };
        let healthy = doctor::http(url);
        if !active || !healthy {
            report
                .warnings
                .push(format!("{name} is not healthy on port {port}"));
        }
        services.push(json!({"name": name, "active": active, "port": port, "healthy": healthy}));
    }
    for unit in timers::TIMERS {
        match timers::unit_properties(unit) {
            Ok(info) => {
                let enabled = matches!(
                    info["UnitFileState"].as_str(),
                    Some("enabled" | "enabled-runtime")
                );
                if info["ActiveState"] == "failed" {
                    report.errors.push(format!("{unit} failed"));
                }
                timers.push(json!({"unit": unit, "enabled": enabled,
                    "lastRun": timer_date(&info["LastTriggerUSec"]),
                    "nextRun": timer_date(&info["NextElapseUSecRealtime"])}));
                if let Some(service) = unit
                    .strip_suffix(".timer")
                    .map(|base| format!("{base}.service"))
                {
                    if timers::unit_properties(&service)
                        .is_ok_and(|result| result["ActiveState"] == "failed")
                    {
                        report.errors.push(format!("{service} failed"));
                    }
                }
            }
            Err(error) => report.errors.push(format!("{unit}: {error}")),
        }
    }
    let backup = read_json(&cx.state.join("backup.json"))?.unwrap_or(json!({
        "lastRun": null, "lastVerifiedRestore": null, "offsiteSynced": false,
    }));
    if backup["lastRun"].is_null() || backup["offsiteSynced"] != true {
        report
            .warnings
            .push("No completed backup with confirmed offsite copies".into());
    }
    if backup["lastVerifiedRestore"].is_null() {
        report
            .warnings
            .push("No successful backup restore verification recorded".into());
    }
    let mut search_console = None;
    let bridge = cx
        .state
        .parent()
        .ok_or("missing state root")?
        .join("nox-browser-bridge/runs");
    for run in entries(&bridge)?.into_iter().rev() {
        if !run
            .file_name()
            .to_string_lossy()
            .ends_with("-gsc-health-check")
        {
            continue;
        }
        let path = run.path().join("report.md");
        if let Ok(body) = fs::read_to_string(&path) {
            if !body.lines().any(|line| line == "- **Status:** completed") {
                report
                    .warnings
                    .push("Latest Search Console health playbook did not complete".into());
            }
            search_console = Some(path);
            break;
        }
    }
    let overall = if !report.errors.is_empty() {
        "error"
    } else if !report.warnings.is_empty() {
        "warn"
    } else {
        "ok"
    };
    let path = cx.state.join("status.json");
    let mut data = json!({
        "generatedAt": now()?, "overallStatus": overall, "repos": repos, "services": services,
        "timers": timers, "backupStatus": backup, "warnings": report.warnings, "errors": report.errors,
    });
    let mut changed = true;
    if let Some(previous) = read_json(&path)? {
        if previous["generatedAt"].is_string() {
            let stamp = data["generatedAt"].clone();
            data["generatedAt"] = previous["generatedAt"].clone();
            changed = data != previous;
            if changed {
                data["generatedAt"] = stamp;
            }
        }
    }
    let mut body = format!(
        "# Studio brief\n\n{} · **{}**\n\n{} repositories inspected.\n",
        data["generatedAt"].as_str().unwrap_or_default(),
        overall,
        repos.len()
    );
    if let Some(path) = search_console {
        body.push_str(&format!(
            "\n[Latest Search Console report](<{}>)\n",
            path.display()
        ));
    }
    for (heading, items) in [("Warnings", &report.warnings), ("Errors", &report.errors)] {
        if !items.is_empty() {
            body.push_str(&format!("\n## {heading}\n\n"));
            for item in items {
                body.push_str(&format!("- {item}\n"));
            }
        }
    }
    cx.write(report, &cx.state.join("brief.md"), body.as_bytes(), false)?;
    cx.write(report, &path, pretty(&data).as_bytes(), false)?;
    if !cx.dry && changed && overall != "ok" && command_exists("notify-send") {
        let summary = format!(
            "{} warnings, {} errors. See {}.",
            report.warnings.len(),
            report.errors.len(),
            cx.state.join("brief.md").display()
        );
        let _ =
            exec(Command::new("notify-send").args(["--app-name=noxctl", "Studio brief", &summary]));
    }
    report.data = data;
    Ok(())
}
