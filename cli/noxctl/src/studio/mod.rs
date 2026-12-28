mod backup;
mod brief;
mod changelog;
mod doctor;
mod hooks;
mod rollback;
mod state;
mod tag;
mod timers;
mod truth;
mod verify_sync;

use clap::{Args, Subcommand};
use serde_json::{json, Value};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Args, Debug)]
pub(crate) struct StudioArgs {
    /// Inspect and report planned changes without applying them.
    #[arg(long, global = true)]
    dry_run: bool,
    #[command(subcommand)]
    command: StudioCommand,
}

#[derive(Subcommand, Debug)]
enum StudioCommand {
    /// Check studio tooling, Verdaccio, disk usage and user units.
    Doctor,
    /// Synchronize the canonical scripts/verify* adapters into studio repositories.
    VerifySync,
    /// Distribute the canonical brand and truth artifacts.
    SyncTruth,
    /// Generate changelogs or publish a tagged GitHub release.
    Changelog {
        #[arg(value_enum, default_value = "generate")]
        action: changelog::Action,
        #[arg(long, value_name = "PATH")]
        repo: Option<PathBuf>,
    },
    /// Create and push an annotated release tag for the repository version.
    Tag {
        #[arg(long, value_name = "PATH")]
        repo: Option<PathBuf>,
        #[arg(long, value_enum, default_value = "prod")]
        channel: tag::Channel,
        #[arg(long)]
        no_push: bool,
    },
    /// Refresh tracked STATE.md metadata.
    StateSync {
        /// Report drift and exit nonzero if generated metadata differs.
        #[arg(long)]
        check: bool,
    },
    /// Regenerate the workspace repository inventory.
    RepoMap {
        /// Report drift and exit nonzero if the inventory differs.
        #[arg(long)]
        check: bool,
    },
    /// Write a workstation status snapshot and morning brief.
    Brief,
    /// Create encrypted studio backups or verify the latest database restore.
    Backup {
        #[arg(long)]
        verify_restore: bool,
    },
    /// Manage Git hook paths on studio repositories.
    Hooks { action: hooks::Action },
    /// Manage studio systemd user unit symlinks.
    Timers { action: timers::Action },
    /// Copy the studio's reusable GitHub Actions workflows to consumers.
    SyncCi,
    #[command(hide = true)]
    HookSnapshot { repo: PathBuf },
    /// Remove studio-managed workstation infrastructure.
    Rollback { component: rollback::Component },
}

pub(crate) fn run(args: StudioArgs, as_json: bool) -> std::result::Result<(), crate::CliError> {
    let name = match &args.command {
        StudioCommand::Doctor => "doctor",
        StudioCommand::VerifySync => "verify-sync",
        StudioCommand::SyncTruth => "sync-truth",
        StudioCommand::Changelog { .. } => "changelog",
        StudioCommand::Tag { .. } => "tag",
        StudioCommand::StateSync { .. } => "state-sync",
        StudioCommand::RepoMap { .. } => "repo-map",
        StudioCommand::Brief => "brief",
        StudioCommand::Backup { .. } => "backup",
        StudioCommand::Hooks { .. } => "hooks",
        StudioCommand::Timers { .. } => "timers",
        StudioCommand::SyncCi => "sync-ci",
        StudioCommand::HookSnapshot { .. } => "hook-snapshot",
        StudioCommand::Rollback { .. } => "rollback",
    };
    let mut report = Report::default();
    let result = Context::new(args.dry_run).and_then(|cx| match args.command {
        StudioCommand::Doctor => doctor::run(&cx, &mut report),
        StudioCommand::VerifySync => verify_sync::run(&cx, &mut report),
        StudioCommand::SyncTruth => truth::run(&cx, &mut report),
        StudioCommand::Changelog { action, repo } => changelog::run(&cx, &mut report, action, repo),
        StudioCommand::Tag {
            repo,
            channel,
            no_push,
        } => tag::run(&cx, &mut report, repo, channel, no_push),
        StudioCommand::StateSync { check } => state::sync(&cx, &mut report, check),
        StudioCommand::RepoMap { check } => state::map(&cx, &mut report, check),
        StudioCommand::Brief => brief::run(&cx, &mut report),
        StudioCommand::Backup { verify_restore } => backup::run(&cx, &mut report, verify_restore),
        StudioCommand::Hooks { action } => hooks::run(&cx, &mut report, action),
        StudioCommand::Timers { action } => timers::run(&cx, &mut report, action),
        StudioCommand::SyncCi => timers::sync_ci(&cx, &mut report),
        StudioCommand::HookSnapshot { repo } => hooks::snapshot(&cx, &mut report, &repo),
        StudioCommand::Rollback { component } => rollback::run(&cx, &mut report, component),
    });
    if let Err(error) = result {
        report.errors.push(error);
    }
    let ok = report.errors.is_empty();
    if as_json {
        println!(
            "{}",
            json!({
                "command": name, "dryRun": args.dry_run, "ok": ok,
                "items": report.items, "warnings": report.warnings,
                "errors": report.errors, "data": report.data,
            })
        );
    } else {
        for item in &report.items {
            let resource = item["resource"].as_str().unwrap_or_default();
            let status = item["status"].as_str().unwrap_or_default();
            match item["detail"].as_str() {
                Some(detail) => println!("{status:16} {resource} ({detail})"),
                None => println!("{status:16} {resource}"),
            }
        }
        for warning in &report.warnings {
            eprintln!("warning: {warning}");
        }
        for error in &report.errors {
            eprintln!("error: {error}");
        }
    }
    if ok {
        Ok(())
    } else {
        Err(crate::CliError::Local(format!("studio {name} failed")))
    }
}

type Result<T = ()> = std::result::Result<T, String>;

#[derive(Default)]
struct Report {
    items: Vec<Value>,
    warnings: Vec<String>,
    errors: Vec<String>,
    data: Value,
}

impl Report {
    fn item(&mut self, resource: impl AsRef<str>, status: &str, detail: impl Into<Value>) {
        self.items.push(
            json!({"resource": resource.as_ref(), "status": status, "detail": detail.into()}),
        );
    }

    fn apply(&mut self, result: Result) {
        if let Err(error) = result {
            self.errors.push(error);
        }
    }
}

struct Context {
    home: PathBuf,
    code: PathBuf,
    config: PathBuf,
    state: PathBuf,
    dry: bool,
}

impl Context {
    fn new(dry: bool) -> Result<Self> {
        let home = env::var_os("HOME")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .ok_or("HOME must be an absolute path")?;
        let xdg = |variable, fallback| {
            env::var_os(variable)
                .map(PathBuf::from)
                .filter(|p| p.is_absolute())
                .unwrap_or_else(|| home.join(fallback))
        };
        Ok(Self {
            code: home.join("Documents/code"),
            config: xdg("XDG_CONFIG_HOME", ".config"),
            state: xdg("XDG_STATE_HOME", ".local/state").join("noxctl"),
            home,
            dry,
        })
    }

    fn website(&self) -> PathBuf {
        self.code.join("noxorigin/noxorigin-website")
    }

    fn dotfiles(&self) -> PathBuf {
        self.code.join("dotfiles")
    }

    fn user_units(&self) -> PathBuf {
        self.config.join("systemd/user")
    }

    fn write(&self, report: &mut Report, path: &Path, bytes: &[u8], check: bool) -> Result {
        self.write_mode(report, path, bytes, check, 0o644)
    }

    fn write_mode(
        &self,
        report: &mut Report,
        path: &Path,
        bytes: &[u8],
        check: bool,
        mode: u32,
    ) -> Result {
        let resource = path.display().to_string();
        let previous = match fs::symlink_metadata(path) {
            Ok(metadata) if metadata.is_file() => {
                Some(fs::read(path).map_err(|e| io_error(path, e))?)
            }
            Ok(_) => return Err(format!("refusing to replace non-regular file {resource}")),
            Err(error) if error.kind() == io::ErrorKind::NotFound => None,
            Err(error) => return Err(io_error(path, error)),
        };
        let status = if previous.as_deref() == Some(bytes) {
            "unchanged"
        } else if check {
            report.errors.push(format!("{resource} is out of date"));
            "drift"
        } else if self.dry {
            "would-write"
        } else {
            let private =
                path.starts_with(&self.state) || path.starts_with(self.config.join("noxctl"));
            atomic_write_mode(path, bytes, if private { mode.min(0o600) } else { mode })?;
            "written"
        };
        report.item(resource, status, Value::Null);
        Ok(())
    }
}

fn io_error(path: &Path, error: io::Error) -> String {
    format!("{}: {error}", path.display())
}

fn atomic_write(path: &Path, data: &[u8], private: bool) -> Result {
    atomic_write_mode(path, data, if private { 0o600 } else { 0o644 })
}

fn atomic_write_mode(path: &Path, data: &[u8], mode: u32) -> Result {
    let parent = path.parent().ok_or("output has no parent directory")?;
    fs::create_dir_all(parent).map_err(|e| io_error(parent, e))?;
    let temp = parent.join(format!(
        ".noxctl-{}-{}",
        std::process::id(),
        epoch()?.as_nanos()
    ));
    let mut file = OpenOptions::new()
        .create_new(true)
        .write(true)
        .mode(mode)
        .open(&temp)
        .map_err(|e| io_error(&temp, e))?;
    let result = file
        .write_all(data)
        .and_then(|_| file.set_permissions(fs::Permissions::from_mode(mode)))
        .and_then(|_| file.sync_all())
        .and_then(|_| fs::rename(&temp, path));
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result.map_err(|e| io_error(path, e))
}

fn pretty(value: &Value) -> String {
    format!("{value:#}\n")
}

fn read_json(path: &Path) -> Result<Option<Value>> {
    match fs::read(path) {
        Ok(bytes) => serde_json::from_slice(&bytes)
            .map(Some)
            .map_err(|e| format!("{}: {e}", path.display())),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(io_error(path, error)),
    }
}

fn entries(path: &Path) -> Result<Vec<fs::DirEntry>> {
    let read = match fs::read_dir(path) {
        Ok(read) => read,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(Vec::new()),
        Err(error) => return Err(io_error(path, error)),
    };
    let mut entries = read
        .collect::<io::Result<Vec<_>>>()
        .map_err(|e| io_error(path, e))?;
    entries.sort_by_key(fs::DirEntry::file_name);
    Ok(entries)
}

fn exec(command: &mut Command) -> Result<Output> {
    let program = command.get_program().to_string_lossy().into_owned();
    command
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("{program}: {e}"))
}

fn checked(command: &mut Command) -> Result<Output> {
    let program = command.get_program().to_string_lossy().into_owned();
    let output = exec(command)?;
    if output.status.success() {
        Ok(output)
    } else {
        Err(format!("{program} failed ({})", output.status))
    }
}

fn output_text(output: &Output) -> String {
    String::from_utf8_lossy(&output.stdout)
        .trim_end_matches(['\r', '\n'])
        .to_owned()
}

fn command_exists(program: &str) -> bool {
    env::var_os("PATH").is_some_and(|paths| {
        env::split_paths(&paths).any(|path| {
            fs::metadata(path.join(program))
                .is_ok_and(|meta| meta.is_file() && meta.permissions().mode() & 0o111 != 0)
        })
    })
}

fn git(repo: &Path) -> Command {
    let mut command = Command::new("git");
    command.arg("-C").arg(repo).env("GIT_OPTIONAL_LOCKS", "0");
    for variable in [
        "GIT_DIR",
        "GIT_COMMON_DIR",
        "GIT_WORK_TREE",
        "GIT_INDEX_FILE",
        "GIT_NAMESPACE",
    ] {
        command.env_remove(variable);
    }
    command
}

fn git_text(repo: &Path, args: &[&str]) -> Result<String> {
    checked(git(repo).args(args))
        .map(|output| output_text(&output))
        .map_err(|error| format!("{}: {error} ({})", repo.display(), args[0]))
}

fn systemctl() -> Command {
    let mut command = Command::new("systemctl");
    command
        .args(["--user", "--no-pager", "--no-ask-password"])
        .env("LC_ALL", "C");
    command
}

fn unit_is_active(unit: &str) -> bool {
    exec(systemctl().args(["is-active", "--quiet", unit]))
        .is_ok_and(|output| output.status.success())
}

fn epoch() -> Result<std::time::Duration> {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| e.to_string())
}

fn utc_date(input: Option<&str>, format: &str) -> Result<String> {
    let mut command = Command::new("date");
    command.arg("-u").env("LC_ALL", "C");
    if let Some(input) = input {
        command.arg("-d").arg(input);
    }
    checked(command.arg(format)).map(|output| output_text(&output))
}

fn now() -> Result<String> {
    utc_date(None, "+%Y-%m-%dT%H:%M:%SZ")
}
