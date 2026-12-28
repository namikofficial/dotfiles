use crate::{command_exists, print_json, CliError};
use clap::Args;
use serde_json::{json, Value};
use std::env;
use std::io::IsTerminal;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};

#[derive(Args, Debug)]
pub(crate) struct WorkArgs {
    /// Project path, repository name, or git worktree branch.
    project: String,
    /// Print the planned tmux session without creating it.
    #[arg(long)]
    dry_run: bool,
}

struct WindowPlan {
    name: &'static str,
    command: Option<String>,
}

fn git_worktree_for(arg: &str) -> Option<PathBuf> {
    let output = Command::new("git")
        .args(["worktree", "list", "--porcelain"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&output.stdout);
    let mut worktree: Option<PathBuf> = None;
    for line in text.lines() {
        if let Some(path) = line.strip_prefix("worktree ") {
            worktree = Some(PathBuf::from(path));
        } else if let Some(branch) = line.strip_prefix("branch ") {
            let branch = branch.rsplit('/').next().unwrap_or(branch);
            if branch == arg {
                if let Some(path) = worktree.take() {
                    return Some(path);
                }
            }
        } else if line.is_empty() {
            worktree = None;
        }
    }
    None
}

fn resolve_project(arg: &str) -> Result<PathBuf, CliError> {
    let direct = PathBuf::from(arg);
    if direct.is_absolute() || arg.contains('/') || arg == "." || arg == ".." {
        return direct.canonicalize().map_err(|error| {
            CliError::Usage(format!("project path unavailable: {arg} ({error})"))
        });
    }
    if let Some(path) = git_worktree_for(arg) {
        return path.canonicalize().map_err(|error| {
            CliError::Usage(format!("worktree unavailable: {arg} ({error})"))
        });
    }
    let home = env::var_os("HOME")
        .map(PathBuf::from)
        .ok_or_else(|| CliError::Local("HOME is not set".into()))?;
    let mut candidates = vec![
        PathBuf::from(arg),
        env::current_dir()
            .unwrap_or_else(|_| home.clone())
            .join(arg),
        home.join("Documents/code").join(arg),
        home.join("Documents/code/noxorigin").join(arg),
    ];
    if let Some(basename) = Path::new(arg).file_name() {
        candidates.push(home.join("Documents/code").join(basename));
    }
    for candidate in candidates {
        if candidate.is_dir() {
            return candidate.canonicalize().map_err(|error| {
                CliError::Usage(format!("project unavailable: {arg} ({error})"))
            });
        }
    }
    Err(CliError::Usage(format!("unknown project: {arg}")))
}

fn sanitize_session_name(project: &Path) -> String {
    let raw = project
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or("work");
    let cleaned: String = raw
        .chars()
        .map(|character| {
            if character.is_ascii_alphanumeric() || matches!(character, '_' | '-') {
                character
            } else {
                '-'
            }
        })
        .collect();
    let trimmed = cleaned.trim_matches('-');
    if trimmed.is_empty() {
        "work".into()
    } else {
        trimmed.to_owned()
    }
}

fn plan_windows() -> Vec<WindowPlan> {
    let agent = ["omp", "opencode", "codex"]
        .into_iter()
        .find(|program| command_exists(program))
        .map(str::to_owned);
    let git = command_exists("lazygit").then(|| "lazygit".to_owned());
    let nvim = command_exists("nvim").then(|| "nvim".to_owned());
    vec![
        WindowPlan {
            name: "nvim",
            command: nvim,
        },
        WindowPlan {
            name: "agent",
            command: agent,
        },
        WindowPlan {
            name: "dev",
            command: None,
        },
        WindowPlan {
            name: "git",
            command: git,
        },
    ]
}

fn tmux_command(args: &[&str]) -> Result<Output, CliError> {
    Command::new("tmux")
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| CliError::Local(format!("unable to run tmux: {error}")))
}

fn checked_tmux(args: &[&str]) -> Result<(), CliError> {
    let output = tmux_command(args)?;
    if output.status.success() {
        Ok(())
    } else {
        let message = String::from_utf8_lossy(&output.stderr).trim().to_owned();
        Err(CliError::Local(if message.is_empty() {
            format!("tmux failed with {}", output.status)
        } else {
            format!("tmux failed: {message}")
        }))
    }
}

fn attach(session: &str, json: bool) -> Result<bool, CliError> {
    if json {
        return Ok(false);
    }
    if env::var_os("TMUX").is_some() {
        checked_tmux(&["switch-client", "-t", session])?;
        return Ok(true);
    }
    if std::io::stdin().is_terminal() && std::io::stdout().is_terminal() {
        let status = Command::new("tmux")
            .args(["attach-session", "-t", session])
            .status()
            .map_err(|error| CliError::Local(format!("unable to attach tmux: {error}")))?;
        if !status.success() {
            return Err(CliError::Local(format!(
                "tmux attach failed with {status}"
            )));
        }
        return Ok(true);
    }
    Ok(false)
}

pub(crate) fn run(json: bool, args: WorkArgs) -> Result<(), CliError> {
    let project = resolve_project(&args.project)?;
    let session = sanitize_session_name(&project);
    let windows = plan_windows();
    let session_exists = if command_exists("tmux") {
        tmux_command(&["has-session", "-t", &format!("={session}")])
            .map(|output| output.status.success())
            .unwrap_or(false)
    } else {
        false
    };

    let mut created = false;
    let mut attached = false;
    if !args.dry_run {
        if !command_exists("tmux") {
            return Err(CliError::Local(
                "tmux is required for `noxctl work`; install tmux or pass --dry-run".into(),
            ));
        }
        if !session_exists {
            let cwd = project.to_string_lossy().into_owned();
            for (index, window) in windows.iter().enumerate() {
                let mut command = Vec::new();
                if index == 0 {
                    command.extend(["new-session", "-d", "-s", &session, "-c", &cwd]);
                } else {
                    command.extend(["new-window", "-d", "-t", &session, "-c", &cwd]);
                }
                command.extend(["-n", window.name]);
                if let Some(program) = window.command.as_deref() {
                    command.push(program);
                }
                checked_tmux(&command)?;
            }
            checked_tmux(&["select-window", "-t", &format!("{session}:nvim")])?;
            created = true;
        }
        attached = attach(&session, json)?;
    }

    if json {
        let windows: Vec<Value> = windows
            .iter()
            .map(|window| {
                json!({
                    "name": window.name,
                    "command": window.command,
                })
            })
            .collect();
        print_json(&json!({
            "ok": true,
            "dryRun": args.dry_run,
            "project": project,
            "session": session,
            "windows": windows,
            "created": created,
            "attached": attached,
        }));
    } else if args.dry_run {
        println!("session: {session}");
        println!("project: {}", project.display());
        for window in windows {
            match window.command {
                Some(command) => println!("  {}: {command}", window.name),
                None => println!("  {}: shell", window.name),
            }
        }
    } else {
        if !attached {
            println!("tmux session ready: {session} ({})", project.display());
        }
    }
    Ok(())
}
