use super::*;
use clap::ValueEnum;

#[derive(Clone, Copy, Debug, ValueEnum)]
pub(super) enum Channel {
    Dev,
    Prod,
}

pub(super) fn run(
    cx: &Context,
    report: &mut Report,
    repo: Option<PathBuf>,
    channel: Channel,
    no_push: bool,
) -> Result {
    let repo = match repo {
        Some(path) => path,
        None => std::env::current_dir().map_err(|e| e.to_string())?,
    };
    let repo = repo.canonicalize().map_err(|e| io_error(&repo, e))?;
    let version = detect_version(&repo)?;
    if !valid_version(&version) {
        return Err(format!(
            "detected version {version:?} is not a major.minor.patch version"
        ));
    }
    let head = git_text(&repo, &["rev-parse", "HEAD"])?;
    let status = git_text(&repo, &["status", "--porcelain"])?;
    if !cx.dry && !status.trim().is_empty() {
        return Err("worktree is dirty; commit before tagging".into());
    }
    let tag = match channel {
        Channel::Prod => format!("v{version}"),
        Channel::Dev => format!("v{version}-dev.{}", &head[..7.min(head.len())]),
    };
    match tag_commit(&repo, &tag)? {
        Some(commit) if commit == head => {
            report.item(
                &tag,
                if cx.dry { "would-keep" } else { "existing" },
                Value::Null,
            );
        }
        Some(commit) => {
            let short = &commit[..7.min(commit.len())];
            let message = match channel {
                Channel::Prod => format!(
                    "{tag} already exists at {short}; bump the version before shipping production"
                ),
                Channel::Dev => format!("{tag} already exists at {short}"),
            };
            report.errors.push(message);
            return Ok(());
        }
        None if cx.dry => {
            report.item(&tag, "would-tag", Value::Null);
        }
        None => {
            checked(git(&repo).args(["tag", "-a", &tag, "-m", &tag]))?;
            report.item(&tag, "tagged", Value::Null);
        }
    }
    if cx.dry {
        if !no_push {
            report.item(&tag, "would-push", Value::Null);
        }
    } else if !no_push {
        checked(git(&repo).args(["push", "origin", &format!("refs/tags/{tag}")]))?;
        report.item(&tag, "pushed", Value::Null);
    }
    Ok(())
}

fn tag_commit(repo: &Path, tag: &str) -> Result<Option<String>> {
    let reference = format!("refs/tags/{tag}");
    let output = exec(git(repo).args(["rev-parse", "-q", "--verify", &reference]))?;
    if !output.status.success() {
        return Ok(None);
    }
    Ok(Some(git_text(repo, &["rev-list", "-n", "1", &reference])?))
}

fn detect_version(repo: &Path) -> Result<String> {
    let app_json = repo.join("apps/app/app.json");
    if app_json.is_file() {
        let value = read_json(&app_json)?.ok_or("apps/app/app.json is unreadable")?;
        let version = value["expo"]["version"]
            .as_str()
            .ok_or("apps/app/app.json is missing expo.version")?;
        return Ok(version.to_owned());
    }
    let mut found: Vec<(String, String)> = Vec::new();
    if let Some(version) = package_version(&repo.join("package.json"))? {
        found.push(("package.json".into(), version));
    }
    if let Some(version) = project_godot_version(&repo.join("project.godot"))? {
        found.push(("project.godot".into(), version));
    }
    if let Some(version) = export_presets_version(&repo.join("export_presets.cfg"))? {
        found.push(("export_presets.cfg".into(), version));
    }
    if let Some(version) = ngk_version(&repo.join("ngk.toml"))? {
        found.push(("ngk.toml".into(), version));
    }
    if let Some(version) = cargo_version(&repo.join("Cargo.toml"))? {
        found.push(("Cargo.toml".into(), version));
    }
    for relative in ["app/build.gradle.kts", "android/app/build.gradle.kts"] {
        if let Some(version) = gradle_version(&repo.join(relative))? {
            found.push((relative.into(), version));
        }
    }
    let Some((_, first)) = found.first() else {
        return Err(format!("no version source found in {}", repo.display()));
    };
    if found.iter().any(|(_, version)| version != first) {
        let detail = found
            .iter()
            .map(|(source, version)| format!("{source}={version}"))
            .collect::<Vec<_>>()
            .join(", ");
        return Err(format!("version mismatch across manifests: {detail}"));
    }
    Ok(first.clone())
}

fn package_version(path: &Path) -> Result<Option<String>> {
    let Some(value) = read_json(path)? else {
        return Ok(None);
    };
    Ok(value["version"].as_str().map(str::to_owned))
}

fn project_godot_version(path: &Path) -> Result<Option<String>> {
    let text = match fs::read_to_string(path) {
        Ok(text) => text,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(io_error(path, error)),
    };
    let mut section = "";
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with('[') {
            section = trimmed;
            continue;
        }
        if section == "[application]" {
            if let Some(value) = config_value(trimmed, "config/version") {
                return Ok(Some(value));
            }
        }
    }
    Ok(None)
}

fn export_presets_version(path: &Path) -> Result<Option<String>> {
    let text = match fs::read_to_string(path) {
        Ok(text) => text,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(io_error(path, error)),
    };
    let mut versions = Vec::new();
    for line in text.lines() {
        if let Some(value) = config_value(line.trim(), "version/name") {
            if !versions.contains(&value) {
                versions.push(value);
            }
        }
    }
    match versions.len() {
        0 => Ok(None),
        1 => Ok(versions.into_iter().next()),
        _ => Err(format!(
            "export_presets.cfg has conflicting version/name values: {}",
            versions.join(", ")
        )),
    }
}

fn ngk_version(path: &Path) -> Result<Option<String>> {
    let text = match fs::read_to_string(path) {
        Ok(text) => text,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(io_error(path, error)),
    };
    let mut section = "";
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with('[') {
            section = trimmed;
            continue;
        }
        if section.is_empty() || section == "[project]" {
            for key in ["version", "version_name"] {
                if let Some(value) = config_value(trimmed, key) {
                    return Ok(Some(value));
                }
            }
        }
    }
    Ok(None)
}

fn cargo_version(path: &Path) -> Result<Option<String>> {
    let text = match fs::read_to_string(path) {
        Ok(text) => text,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(io_error(path, error)),
    };
    let mut section = "";
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with('[') {
            section = trimmed;
            continue;
        }
        if section == "[package]" {
            if let Some(value) = config_value(trimmed, "version") {
                return Ok(Some(value));
            }
        }
    }
    Ok(None)
}

fn gradle_version(path: &Path) -> Result<Option<String>> {
    let text = match fs::read_to_string(path) {
        Ok(text) => text,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(io_error(path, error)),
    };
    let lines: Vec<&str> = text.lines().collect();
    for (index, line) in lines.iter().enumerate() {
        let trimmed = line.trim();
        if !trimmed.starts_with("versionName") {
            continue;
        }
        for candidate in lines.iter().skip(index).take(5) {
            for literal in quoted_strings(candidate) {
                if valid_version(literal) {
                    return Ok(Some(literal.to_owned()));
                }
            }
        }
    }
    Ok(None)
}

fn config_value(line: &str, key: &str) -> Option<String> {
    let (left, right) = line.split_once('=')?;
    if left.trim() != key {
        return None;
    }
    let value = right.trim();
    let value = value
        .strip_prefix('"')
        .and_then(|value| value.strip_suffix('"'))
        .or_else(|| {
            value
                .strip_prefix('\'')
                .and_then(|value| value.strip_suffix('\''))
        })
        .unwrap_or(value);
    (!value.is_empty()).then(|| value.to_owned())
}

fn quoted_strings(line: &str) -> Vec<&str> {
    let mut values = Vec::new();
    let mut rest = line;
    while let Some(start) = rest.find('"') {
        let tail = &rest[start + 1..];
        let Some(end) = tail.find('"') else { break };
        values.push(&tail[..end]);
        rest = &tail[end + 1..];
    }
    values
}

fn valid_version(value: &str) -> bool {
    let core = value.split(['-', '+']).next().unwrap_or("");
    let parts: Vec<&str> = core.split('.').collect();
    parts.len() == 3
        && parts
            .iter()
            .all(|part| !part.is_empty() && part.bytes().all(|byte| byte.is_ascii_digit()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_semver_versions() {
        assert!(valid_version("1.2.3"));
        assert!(valid_version("4.3.5-rc.1"));
        assert!(!valid_version("1.2"));
        assert!(!valid_version("v1.2.3"));
        assert!(!valid_version("1.2.x"));
    }

    #[test]
    fn reads_gradle_version_name_fallback() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("build.gradle.kts");
        fs::write(
            &path,
            "versionCode = 11\nversionName = providers.gradleProperty(\"NOXV_VERSION_NAME\").orNull\n    ?: System.getenv(\"NOXV_VERSION_NAME\")\n    ?: \"1.2.1\"\n",
        )
        .unwrap();
        assert_eq!(gradle_version(&path).unwrap().as_deref(), Some("1.2.1"));
    }

    #[test]
    fn detects_conflicting_manifest_versions() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(dir.path().join("package.json"), r#"{"version":"1.0.0"}"#).unwrap();
        fs::write(
            dir.path().join("project.godot"),
            "[application]\nconfig/version=\"2.0.0\"\n",
        )
        .unwrap();
        let error = detect_version(dir.path()).unwrap_err();
        assert!(error.contains("version mismatch"), "{error}");
    }
}
