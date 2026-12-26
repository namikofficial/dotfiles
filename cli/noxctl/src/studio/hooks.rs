use super::*;
use clap::ValueEnum;

const PREVIOUS: &str = "noxctl.previousHooksPath";

#[derive(Clone, Debug, ValueEnum)]
pub(super) enum Action {
    Install,
    Status,
    Check,
}

pub(super) fn run(cx: &Context, report: &mut Report, action: Action) -> Result {
    manage(cx, report, action, false)
}

pub(super) fn manage(cx: &Context, report: &mut Report, action: Action, remove: bool) -> Result {
    let source = cx.dotfiles().join("git/hooks");
    if !remove && !source.join("pre-commit").is_file() {
        return Err(format!("studio hook source missing: {}", source.display()));
    }
    for repo in state::repos(cx)?
        .into_iter()
        .filter(state::Repo::hooks_scope)
    {
        report.apply(update(cx, &repo, &source, &action, remove).map(|_| ()));
        let installed = local_path(&repo.path, "core.hooksPath")
            .ok()
            .flatten()
            .as_deref()
            == Some(source.as_path());
        let status = if cx.dry && remove && installed {
            "would-remove"
        } else if cx.dry && matches!(action, Action::Install) && !installed {
            "would-install"
        } else if installed {
            "installed"
        } else {
            "unmanaged"
        };
        report.item(repo.relative, status, Value::Null);
    }
    Ok(())
}

fn local_path(repo: &Path, key: &str) -> Result<Option<PathBuf>> {
    let result = exec(git(repo).args(["config", "--local", "--get-all", key]))?;
    match result.status.code() {
        Some(0) => {
            let path = output_text(&result);
            if path.contains('\n') {
                return Err(format!("multiple local {key} values"));
            }
            Ok(Some(path.into()))
        }
        Some(1) => Ok(None),
        _ => Err(format!("cannot read {key} in {}", repo.display())),
    }
}

fn update(
    cx: &Context,
    repo: &state::Repo,
    source: &Path,
    action: &Action,
    remove: bool,
) -> Result {
    let local = local_path(&repo.path, "core.hooksPath")?;
    let previous = local_path(&repo.path, PREVIOUS)?;
    let installed = local.as_deref() == Some(source);
    if remove {
        if installed && !cx.dry {
            if let Some(previous) = previous {
                checked(
                    git(&repo.path)
                        .args(["config", "--local", "core.hooksPath"])
                        .arg(previous),
                )?;
                checked(git(&repo.path).args(["config", "--local", "--unset", PREVIOUS]))?;
            } else {
                checked(git(&repo.path).args(["config", "--local", "--unset", "core.hooksPath"]))?;
            }
        }
    } else if !installed {
        match action {
            Action::Install if previous.is_some() && previous != local => {
                return Err(format!(
                    "{} has a modified core.hooksPath and a saved previous value",
                    repo.relative
                ))
            }
            Action::Install if !cx.dry => {
                if let Some(local) = local {
                    checked(
                        git(&repo.path)
                            .args(["config", "--local", PREVIOUS])
                            .arg(local),
                    )?;
                }
                checked(
                    git(&repo.path)
                        .args(["config", "--local", "core.hooksPath"])
                        .arg(source),
                )?;
            }
            Action::Check => {
                return Err(format!("{}: studio hooks are not installed", repo.relative))
            }
            _ => {}
        }
    }
    Ok(())
}

pub(super) fn snapshot(cx: &Context, report: &mut Report, path: &Path) -> Result {
    let path = path.canonicalize().map_err(|e| io_error(path, e))?;
    if let Some(repo) = state::repos(cx)?
        .into_iter()
        .find(|repo| repo.path == path && repo.hooks_scope())
    {
        let value = state::live(cx, &repo, &mut report.warnings)?;
        let target = cx.state.join("repos").join(format!("{}.json", repo.name));
        cx.write(report, &target, pretty(&value).as_bytes(), false)?;
    }
    Ok(())
}
