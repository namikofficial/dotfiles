use super::*;

const CLIENTS: &[&str] = &["pmtc", "pmtc-website", "trackme", "healing-tuch"];
const FROZEN: &[&str] = &[
    "nox-beat-reclaim",
    "nox-dead-route",
    "pitch-to-legend",
    "nox-crypt",
    "noxorigin-molt",
    "noxplay",
    "threadhawk",
    "noxflow-dojo",
    "nox-colors",
    "noxplate",
    "nox-game-assets",
    "author-clipboard",
    "hypr-phone",
];
const ARCHIVED: &[&str] = &[
    "noxorigin-docs",
    "nox-namik-sales",
    "ai",
    "launch-kit",
    "noxorigin-release-control",
    "noxorigin-release-dev",
    "noxorigin-website-transformation",
];
const TIER_ONE: &[&str] = &["noxorigin", "noxorigin-website", "nox-tickets"];
const TIER_TWO: &[&str] = &[
    "nox-rings",
    "nox-packer",
    "noxorigin-echo-vault",
    "nox-factory",
    "noxloops",
];
const INFRA: &[&str] = &[
    "nox-game-kit",
    "seo-marketing-automation",
    "dotfiles",
    "nox-browser-bridge",
];
const START: &str = "<!-- noxctl studio state-sync:begin -->\n```json\n";
const END: &str = "```\n<!-- noxctl studio state-sync:end -->";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Scope {
    TierOne,
    TierTwo,
    Infra,
    Frozen,
    Client,
    Archived,
    Other,
}

impl Scope {
    fn tier(self) -> Value {
        match self {
            Self::TierOne => json!(1),
            Self::TierTwo => json!(2),
            Self::Frozen => json!(3),
            _ => json!("infra"),
        }
    }

    fn label(self) -> &'static str {
        match self {
            Self::TierOne => "TIER 1",
            Self::TierTwo => "TIER 2",
            Self::Infra => "INFRA",
            Self::Frozen => "FROZEN",
            Self::Client => "CLIENT",
            Self::Archived => "ARCHIVED",
            Self::Other => "—",
        }
    }
}

pub(super) struct Repo {
    pub path: PathBuf,
    pub relative: String,
    pub name: String,
    pub scope: Scope,
}

impl Repo {
    pub(super) fn active(&self) -> bool {
        matches!(self.scope, Scope::TierOne | Scope::TierTwo | Scope::Infra)
            || self.scope == Scope::Other && self.relative.starts_with("noxorigin/")
    }

    pub(super) fn hooks_scope(&self) -> bool {
        self.scope != Scope::Client
            && (self.relative.starts_with("noxorigin/")
                || matches!(
                    self.relative.as_str(),
                    "noxorigin" | "noxloops" | "dotfiles"
                ))
    }

    pub(super) fn changelog_scope(&self) -> bool {
        matches!(self.scope, Scope::TierOne | Scope::TierTwo)
            || matches!(
                self.relative.as_str(),
                "noxorigin/nox-game-kit" | "noxorigin/seo-marketing-automation"
            )
    }
}

fn scope(relative: &str, name: &str) -> Scope {
    if relative
        .split('/')
        .any(|part| CLIENTS.contains(&part.to_ascii_lowercase().as_str()))
    {
        Scope::Client
    } else if FROZEN.contains(&name) {
        Scope::Frozen
    } else if relative.starts_with("archive-code/") || ARCHIVED.contains(&name) {
        Scope::Archived
    } else if relative.starts_with("noxorigin/") || relative == name {
        if TIER_ONE.contains(&name) {
            Scope::TierOne
        } else if TIER_TWO.contains(&name) {
            Scope::TierTwo
        } else if INFRA.contains(&name) {
            Scope::Infra
        } else {
            Scope::Other
        }
    } else {
        Scope::Other
    }
}

pub(super) fn repos(cx: &Context) -> Result<Vec<Repo>> {
    fn visit(root: &Path, dir: &Path, depth: u8, found: &mut Vec<Repo>) -> Result {
        let git_dir = dir.join(".git");
        if depth > 0 && fs::symlink_metadata(&git_dir).is_ok_and(|m| m.is_dir() || m.is_file()) {
            let relative = dir
                .strip_prefix(root)
                .map_err(|e| e.to_string())?
                .to_string_lossy()
                .into_owned();
            let name = dir
                .file_name()
                .ok_or("repository without a name")?
                .to_string_lossy()
                .into_owned();
            found.push(Repo {
                scope: scope(&relative, &name),
                relative,
                name,
                path: dir.to_owned(),
            });
            // The noxorigin directory can also serve as the parent of sibling product repos.
            if dir != root.join("noxorigin") {
                return Ok(());
            }
        }
        if depth < 3 {
            for entry in entries(dir)? {
                let name = entry.file_name();
                let name = name.to_string_lossy();
                if name.starts_with('.')
                    || name.ends_with("-wt")
                    || matches!(
                        name.as_ref(),
                        "tmp" | "target" | "node_modules" | "dist" | "build" | "__pycache__"
                    )
                {
                    continue;
                }
                if entry
                    .file_type()
                    .map_err(|e| io_error(&entry.path(), e))?
                    .is_dir()
                {
                    visit(root, &entry.path(), depth + 1, found)?;
                }
            }
        }
        Ok(())
    }
    let mut found = Vec::new();
    visit(&cx.code, &cx.code, 0, &mut found)?;
    found.sort_by(|left, right| left.relative.cmp(&right.relative));
    Ok(found)
}

pub(super) fn dirty_paths(repo: &Path) -> Result<Vec<Vec<u8>>> {
    let output = checked(git(repo).args([
        "status",
        "--porcelain=v1",
        "-z",
        "--untracked-files=all",
        "--no-renames",
    ]))?;
    Ok(output
        .stdout
        .split(|byte| *byte == 0)
        .filter(|entry| entry.len() > 3)
        .map(|entry| entry[3..].to_vec())
        .collect())
}

pub(super) fn live(cx: &Context, repo: &Repo, warnings: &mut Vec<String>) -> Result<Value> {
    let log = git_text(&repo.path, &["log", "-1", "--format=%H%x00%aI%x00%s"])?;
    let mut fields = log.splitn(3, '\0');
    let head = fields
        .next()
        .filter(|sha| sha.len() == 40)
        .ok_or("expected a SHA-1 Git HEAD")?;
    let committed_at = fields.next().ok_or("missing commit date")?;
    let subject = fields.next().ok_or("missing commit subject")?;
    let branch = git_text(&repo.path, &["rev-parse", "--abbrev-ref", "HEAD"])?;
    let tags = git_text(
        &repo.path,
        &["tag", "--merged", "HEAD", "--sort=-version:refname"],
    )?;
    let latest = tags.lines().find(|tag| super::changelog::release_tag(tag));
    let dirty = dirty_paths(&repo.path)?.len();
    let (ahead, behind) =
        if exec(git(&repo.path).args(["rev-parse", "--verify", "--quiet", "@{upstream}"]))?
            .status
            .success()
        {
            let counts = git_text(
                &repo.path,
                &["rev-list", "--left-right", "--count", "HEAD...@{upstream}"],
            )?;
            let (left, right) = counts
                .split_once('\t')
                .ok_or("invalid Git ahead/behind count")?;
            (
                left.parse::<u64>().map_err(|e| e.to_string())?,
                right.parse::<u64>().map_err(|e| e.to_string())?,
            )
        } else {
            (0, 0)
        };
    let mut live = json!({
        "repo": repo.name, "path": repo.path, "tier": repo.scope.tier(), "branch": branch,
        "headSha": head, "headShortSha": &head[..10], "latestTag": latest, "dirty": dirty > 0,
        "dirtyCount": dirty, "ahead": ahead, "behind": behind, "lastCommitSubject": subject,
        "updatedAt": committed_at,
    });
    let cache = cx.state.join("repos").join(format!("{}.json", repo.name));
    match read_json(&cache) {
        Ok(Some(saved)) if valid_live(&saved) => {
            // A hook snapshot may be stale by the time status is read. Reuse its timestamp
            // only when the repository identity and all meaningful fields still agree.
            let comparable = live.as_object().unwrap().iter().all(|(key, value)| {
                matches!(key.as_str(), "updatedAt" | "headShortSha")
                    || saved.get(key) == Some(value)
            });
            if comparable {
                live["updatedAt"] = saved["updatedAt"].clone();
            }
        }
        Ok(None) => {}
        Ok(Some(_)) => warnings.push(format!("{} does not match RepoLiveState", cache.display())),
        Err(error) => warnings.push(error),
    }
    Ok(live)
}

fn valid_live(value: &Value) -> bool {
    value.as_object().is_some_and(|object| object.len() == 13)
        && ["repo", "path", "branch"]
            .iter()
            .all(|key| value[key].as_str().is_some_and(|s| !s.is_empty()))
        && (matches!(value["tier"].as_u64(), Some(1..=3)) || value["tier"] == "infra")
        && value["headSha"]
            .as_str()
            .is_some_and(|sha| valid_sha(sha, 40..=40))
        && value["headShortSha"]
            .as_str()
            .is_some_and(|sha| valid_sha(sha, 7..=12))
        && value
            .get("latestTag")
            .is_some_and(|tag| tag.is_null() || tag.is_string())
        && value["dirty"].is_boolean()
        && ["dirtyCount", "ahead", "behind"]
            .iter()
            .all(|key| value[key].is_u64())
        && value["lastCommitSubject"].is_string()
        && value["updatedAt"].as_str().is_some_and(valid_date)
}

fn valid_sha(sha: &str, length: std::ops::RangeInclusive<usize>) -> bool {
    length.contains(&sha.len())
        && sha
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn valid_date(date: &str) -> bool {
    date.as_bytes().get(10) == Some(&b'T')
        && (date.ends_with('Z') || date.get(19..).is_some_and(|zone| zone.contains(['+', '-'])))
        && utc_date(Some(date), "+%s").is_ok()
}

pub(super) fn sync(cx: &Context, report: &mut Report, check: bool) -> Result {
    let mut states = Vec::new();
    let mut tracked = Vec::new();
    for repo in repos(cx)?.into_iter().filter(Repo::active) {
        let live = match live(cx, &repo, &mut report.warnings) {
            Ok(live) => live,
            Err(error) => {
                report.errors.push(format!("{}: {error}", repo.relative));
                continue;
            }
        };
        let path = repo.path.join("STATE.md");
        let result = sync_repo(cx, report, &repo, &path, &live, check);
        match result {
            Ok(Some(metadata)) => tracked.push(metadata),
            Ok(None) => {}
            Err(error) => report.errors.push(error),
        }
        states.push(live);
    }
    report.data = json!({"check": check, "repos": states, "tracked": tracked});
    Ok(())
}

fn sync_repo(
    cx: &Context,
    report: &mut Report,
    repo: &Repo,
    path: &Path,
    live: &Value,
    check: bool,
) -> Result<Option<Value>> {
    let tracked = !git_text(&repo.path, &["ls-files", "--", "STATE.md"])?.is_empty();
    if !tracked {
        report.item(
            path.display().to_string(),
            "skipped",
            "STATE.md is not tracked",
        );
        return Ok(None);
    }
    let body = fs::read_to_string(path).map_err(|e| io_error(path, e))?;
    let (prefix, old, suffix) =
        split_state(&body).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut metadata = json!({
        "repo": repo.name, "tier": repo.scope.tier(), "lifecycle": "active",
        "branchStandard": "namik -> dev -> main", "lastSyncedAt": live["updatedAt"],
        "lastReleaseTag": live["latestTag"], "stagingUrl": null, "prodUrl": null,
        "activeBlockers": [], "nextMilestones": [],
    });
    if let Some(old) = old {
        for key in [
            "branchStandard",
            "stagingUrl",
            "prodUrl",
            "activeBlockers",
            "nextMilestones",
        ] {
            if let Some(value) = old.get(key) {
                let valid = match key {
                    "branchStandard" => value.as_str().is_some_and(|s| !s.is_empty()),
                    "activeBlockers" | "nextMilestones" => value
                        .as_array()
                        .is_some_and(|items| items.iter().all(Value::is_string)),
                    _ => value.is_null() || value.is_string(),
                };
                if !valid {
                    return Err(format!(
                        "{}: invalid {key} in managed metadata",
                        path.display()
                    ));
                }
                metadata[key] = value.clone();
            }
        }
        if old["lastSyncedAt"].as_str().is_some_and(valid_date)
            && old["lastReleaseTag"] == live["latestTag"]
        {
            metadata["lastSyncedAt"] = old["lastSyncedAt"].clone();
        }
    }
    let output = format!("{prefix}{START}{}{END}{suffix}", pretty(&metadata));
    cx.write(report, path, output.as_bytes(), check)?;
    Ok(Some(metadata))
}

fn split_state(body: &str) -> Result<(String, Option<Value>, &str)> {
    if let Some((prefix, tail)) = body.split_once(START) {
        let (old, suffix) = tail
            .split_once(END)
            .ok_or("unterminated managed state block")?;
        if suffix.contains("<!-- noxctl studio state-sync:") {
            return Err("duplicate managed state block".into());
        }
        let value: Value =
            serde_json::from_str(old).map_err(|e| format!("invalid managed JSON: {e}"))?;
        if !value.is_object() {
            return Err("managed state must be an object".into());
        }
        Ok((prefix.into(), Some(value), suffix))
    } else if body.contains("<!-- noxctl studio state-sync:") {
        Err("malformed managed state block".into())
    } else {
        Ok((format!("{}\n\n", body.trim_end_matches('\n')), None, "\n"))
    }
}

pub(super) fn map(cx: &Context, report: &mut Report, check: bool) -> Result {
    let dotfiles = cx.dotfiles();
    let generated = checked(
        Command::new("python3")
            .arg(dotfiles.join("ai/scripts/gen-repo-map.py"))
            .arg("--root")
            .arg(&cx.code)
            .args(["--out", "-"]),
    )?;
    let rows = repos(cx)?.into_iter().map(|repo| {
        json!({"path": repo.relative, "scope": repo.scope.label(), "tier": repo.scope.tier()})
    }).collect::<Vec<_>>();
    report.data = json!({"check": check, "repos": rows});
    cx.write(
        report,
        &dotfiles.join("ai/system/REPO_MAP.md"),
        &generated.stdout,
        check,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn managed_state_keeps_prose_on_both_sides() {
        assert_eq!(split_state("# Notes\n").unwrap().0, "# Notes\n\n");
        let body = format!("before\n{START}{{\"repo\":\"noxorigin\"}}\n{END}\nafter\n");
        let (prefix, value, suffix) = split_state(&body).unwrap();
        assert_eq!(prefix, "before\n");
        assert_eq!(value.unwrap()["repo"], "noxorigin");
        assert_eq!(suffix, "\nafter\n");
        assert!(split_state(START).is_err());
    }
}
