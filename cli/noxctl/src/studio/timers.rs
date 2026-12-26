use super::*;
use clap::ValueEnum;
use std::os::unix::fs::symlink;

#[derive(Clone, Debug, ValueEnum)]
pub(super) enum Action {
    Install,
    Status,
}

pub(super) const SERVICES: [(&str, u16); 2] = [
    ("verdaccio-local.service", 4873),
    ("noxorigin-growth-os.service", 4311),
];
pub(super) const TIMERS: [&str; 8] = [
    "noxctl-sync.timer",
    "noxctl-docs-sync.timer",
    "noxctl-brief.timer",
    "noxorigin-backup.timer",
    "noxctl-doctor.timer",
    "noxorigin-backup-verify.timer",
    "nox-playbook@gsc-health-check.timer",
    "noxorigin-social-autopilot.timer",
];
const UNITS: [&str; 17] = [
    "verdaccio-local.service",
    "noxorigin-growth-os.service",
    "noxctl-sync.service",
    "noxctl-sync.timer",
    "noxctl-docs-sync.service",
    "noxctl-docs-sync.timer",
    "noxctl-brief.service",
    "noxctl-brief.timer",
    "noxorigin-backup.service",
    "noxorigin-backup.timer",
    "noxctl-doctor.service",
    "noxctl-doctor.timer",
    "noxorigin-backup-verify.service",
    "noxorigin-backup-verify.timer",
    "nox-playbook@gsc-health-check.timer",
    "nox-playbook@.service",
    "noxorigin-social-autopilot.service.d/50-noxctl.conf",
];

pub(super) fn source(cx: &Context, name: &str) -> PathBuf {
    let root = if name == "nox-playbook@.service" {
        cx.code.join("nox-browser-bridge/scripts/templates")
    } else {
        cx.dotfiles().join("systemd/studio")
    };
    root.join(name)
}

pub(super) fn run(cx: &Context, report: &mut Report, action: Action) -> Result {
    match action {
        Action::Install => install(cx, report, &UNITS),
        Action::Status => {
            for unit in SERVICES
                .iter()
                .map(|(name, _)| *name)
                .chain(TIMERS)
                .chain(["noxorigin-social-autopilot.service"])
            {
                let info = unit_properties(unit)?;
                report.item(
                    unit,
                    info["ActiveState"].as_str().unwrap_or("unknown"),
                    info.clone(),
                );
                if info["ActiveState"] == "failed" {
                    report.errors.push(format!("{unit} failed"));
                }
            }
            Ok(())
        }
    }
}

fn previous(cx: &Context, target: &Path) -> Result<PathBuf> {
    let relative = target
        .strip_prefix(cx.user_units())
        .map_err(|e| e.to_string())?;
    Ok(cx.user_units().join(".noxctl-originals").join(relative))
}

fn known_legacy(name: &str, path: &Path) -> bool {
    let Ok(content) = fs::read_to_string(path) else {
        return false;
    };
    match name {
        "noxorigin-backup.service" => content.contains("node tooling/backup.mjs"),
        "noxorigin-backup.timer" => {
            content.contains("Unit=noxorigin-backup.service")
                || (content.contains("Description=Nightly NoxOrigin backup")
                    && content.contains("OnCalendar=*-*-* 02:30:00"))
        }
        "verdaccio-local.service" => {
            content.contains("verdaccio --config") && content.contains("--listen 127.0.0.1:4873")
        }
        "nox-playbook@.service" => content.contains("dist/server/ctl.js playbook run %i"),
        _ => false,
    }
}

pub(super) fn install(cx: &Context, report: &mut Report, names: &[&str]) -> Result {
    let mut changed = false;
    for name in names {
        match install_one(cx, report, name) {
            Ok(installed) => changed |= installed,
            Err(error) => report.errors.push(error),
        }
    }
    if changed && !cx.dry {
        checked(systemctl().arg("daemon-reload"))?;
    }
    Ok(())
}

fn install_one(cx: &Context, report: &mut Report, name: &str) -> Result<bool> {
    let src = source(cx, name);
    let dst = cx.user_units().join(name);
    if !src.is_file() {
        return Err(format!("missing systemd source {}", src.display()));
    }
    if fs::read_link(&dst).ok().as_ref() == Some(&src) {
        report.item(name, "unchanged", Value::Null);
        return Ok(false);
    }
    if name == "noxorigin-growth-os.service"
        && fs::read_to_string(&dst).is_ok_and(|content| {
            content.contains("Description=NoxOrigin Growth OS") && content.contains("pnpm studio")
        })
    {
        report.item(name, "existing", "locally configured Growth OS deployment");
        return Ok(false);
    }
    let exists = match fs::symlink_metadata(&dst) {
        Ok(info) if info.is_file() && known_legacy(name, &dst) => true,
        Ok(_) => return Err(format!("refusing to replace unmanaged {}", dst.display())),
        Err(error) if error.kind() == io::ErrorKind::NotFound => false,
        Err(error) => return Err(io_error(&dst, error)),
    };
    if cx.dry {
        report.item(name, "would-install", src.to_string_lossy());
        return Ok(false);
    }
    let parent = dst.parent().ok_or("missing systemd unit directory")?;
    fs::create_dir_all(parent).map_err(|e| io_error(parent, e))?;
    let saved = previous(cx, &dst)?;
    if exists {
        let folder = saved.parent().ok_or("missing systemd original directory")?;
        fs::create_dir_all(folder).map_err(|e| io_error(folder, e))?;
        fs::hard_link(&dst, &saved).map_err(|e| io_error(&saved, e))?;
        let pending = parent.join(format!(
            ".noxctl-unit-{}-{}",
            std::process::id(),
            epoch()?.as_nanos()
        ));
        if let Err(error) = symlink(&src, &pending).and_then(|_| fs::rename(&pending, &dst)) {
            let _ = fs::remove_file(pending);
            let _ = fs::remove_file(saved);
            return Err(io_error(&dst, error));
        }
    } else {
        symlink(&src, &dst).map_err(|e| io_error(&dst, e))?;
    }
    report.item(name, "installed", src.to_string_lossy());
    Ok(true)
}

pub(super) fn remove(cx: &Context, report: &mut Report, names: &[&str]) -> Result {
    let mut changed = false;
    for name in names {
        let dst = cx.user_units().join(name);
        if fs::read_link(&dst).ok().as_ref() != Some(&source(cx, name)) {
            continue;
        }
        let saved = previous(cx, &dst)?;
        if cx.dry {
            report.item(*name, "would-remove", Value::Null);
            continue;
        }
        if saved.is_file() {
            fs::rename(&saved, &dst).map_err(|e| io_error(&dst, e))?;
        } else {
            if !name.contains('/') && !name.contains("@.") {
                checked(systemctl().args(["disable", "--now", name]))?;
            }
            fs::remove_file(&dst).map_err(|e| io_error(&dst, e))?;
        }
        changed = true;
        report.item(*name, "removed", Value::Null);
    }
    if changed {
        checked(systemctl().arg("daemon-reload"))?;
    }
    Ok(())
}

pub(super) fn rollback(cx: &Context, report: &mut Report) -> Result {
    let units = UNITS
        .into_iter()
        .filter(|name| *name != "verdaccio-local.service")
        .collect::<Vec<_>>();
    remove(cx, report, &units)
}

pub(super) fn unit_properties(name: &str) -> Result<Value> {
    let output = checked(systemctl().args(["show", "--property=ActiveState,Result,LoadState,UnitFileState,LastTriggerUSec,NextElapseUSecRealtime", name]))?;
    let properties = output_text(&output)
        .lines()
        .filter_map(|line| line.split_once('='))
        .map(|(key, value)| (key.to_owned(), json!(value)))
        .collect::<serde_json::Map<_, _>>();
    Ok(Value::Object(properties))
}

pub(super) fn sync_ci(cx: &Context, report: &mut Report) -> Result {
    let root = cx.code.join("noxorigin/noxorigin");
    let files = entries(&root.join(".github/workflows"))?
        .into_iter()
        .filter(|entry| {
            let name = entry.file_name();
            let name = name.to_string_lossy();
            name.starts_with("reusable-") && (name.ends_with(".yml") || name.ends_with(".yaml"))
        })
        .collect::<Vec<_>>();
    if files.is_empty() {
        return Err(
            "no canonical reusable GitHub Actions workflows in noxorigin/.github/workflows".into(),
        );
    }
    for name in [
        "noxorigin-website",
        "nox-tickets",
        "seo-marketing-automation",
    ] {
        let repo = cx.code.join("noxorigin").join(name);
        if !repo.join(".git").exists() {
            report.warnings.push(format!("{name} checkout is missing"));
            continue;
        }
        for file in &files {
            let bytes = fs::read(file.path()).map_err(|e| io_error(&file.path(), e))?;
            let path = repo.join(".github/workflows").join(file.file_name());
            if path.exists()
                && !git_text(
                    &repo,
                    &["status", "--porcelain", "--", &path.to_string_lossy()],
                )?
                .is_empty()
            {
                report
                    .errors
                    .push(format!("{} has local changes", path.display()));
            } else {
                let result = cx.write(report, &path, &bytes, false);
                report.apply(result);
            }
        }
    }
    Ok(())
}
