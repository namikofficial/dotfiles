use super::*;
use clap::ValueEnum;

#[derive(Clone, Debug, ValueEnum)]
pub(super) enum Action {
    Generate,
    PublishGh,
}

pub(super) fn release_tag(tag: &str) -> bool {
    if tag.contains("-dev.") {
        return false;
    }
    let Some(version) = tag.strip_prefix('v') else {
        return false;
    };
    let (core, suffix) = version.split_once(['-', '+']).unwrap_or((version, ""));
    let parts = core.split('.').collect::<Vec<_>>();
    parts.len() == 3
        && parts
            .iter()
            .all(|part| !part.is_empty() && part.bytes().all(|c| c.is_ascii_digit()))
        && suffix
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b".+-".contains(&c))
        && !version.ends_with(['-', '+'])
}

const CATEGORIES: [&str; 4] = ["Added", "Improved", "Fixed", "Security"];
const LOCALES: [&str; 5] = ["en", "hi", "es", "fr", "de"];

fn entry(subject: &str) -> Option<(&'static str, &str)> {
    let (kind, content) = subject.split_once(": ")?;
    let kind = kind.split(['(', '!']).next()?;
    let category = match kind {
        "feat" => CATEGORIES[0],
        "perf" => CATEGORIES[1],
        "fix" => CATEGORIES[2],
        "security" => CATEGORIES[3],
        _ => return None,
    };
    let lower = content.to_ascii_lowercase();
    let sensitive = [
        "pmtc",
        "healing",
        "trackme",
        "vps",
        ".env",
        "secret",
        "credential",
        "token",
        "api key",
        "password",
        "private key",
        "rzp_live_",
        "ghp_",
        "github_pat_",
        "akia",
        "asia",
        "aiza",
        "sk-",
        "age-secret-key-",
    ];
    if content.is_empty()
        || content.len() > 180
        || sensitive.iter().any(|value| lower.contains(value))
        || content
            .chars()
            .any(|c| c.is_control() || matches!(c, '/' | '\\' | '@' | '<' | '>' | '`' | '=' | '_'))
        || content
            .split_whitespace()
            .any(|word| word.contains('.') && word.trim_end_matches('.').contains('.'))
    {
        return None;
    }
    Some((category, content))
}

fn github_slug(repo: &Path) -> Result<String> {
    let url = git_text(repo, &["remote", "get-url", "origin"])?;
    [
        "https://github.com/",
        "git@github.com:",
        "ssh://git@github.com/",
    ]
    .into_iter()
    .find_map(|prefix| url.strip_prefix(prefix))
    .map(|slug| slug.trim_end_matches(".git"))
    .filter(|slug| {
        slug.split('/').count() == 2
            && slug.split('/').all(|part| {
                !part.is_empty()
                    && part
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
            })
    })
    .map(str::to_owned)
    .ok_or_else(|| format!("{} has no GitHub origin", repo.display()))
}

fn releases(repo: &Path) -> Result<Vec<Value>> {
    let tags = git_text(
        repo,
        &[
            "tag",
            "--merged",
            "HEAD",
            "--sort=creatordate",
            "--sort=version:refname",
        ],
    )?;
    let mut releases = Vec::new();
    let mut previous: Option<String> = None;
    for tag in tags.lines().filter(|tag| release_tag(tag)) {
        let reference = format!("refs/tags/{tag}");
        let range = previous
            .as_ref()
            .map_or_else(|| reference.clone(), |old| format!("{old}..{reference}"));
        let subjects = git_text(repo, &["log", "--format=%s", &range, "--"])?;
        let date = git_text(repo, &["log", "-1", "--format=%cI", &reference, "--"])?;
        let mut categories = json!({"Added": [], "Improved": [], "Fixed": [], "Security": []});
        for (category, note) in subjects.lines().filter_map(entry) {
            let list = categories[category].as_array_mut().unwrap();
            let value = json!(note);
            if !list.contains(&value) {
                list.push(value);
            }
        }
        let version = &tag[1..];
        let summary = CATEGORIES
            .iter()
            .find_map(|category| categories[category][0].as_str())
            .map(str::to_owned)
            .unwrap_or_else(|| format!("Release {version}"));
        releases.push(json!({
            "version": version, "tag": tag, "releasedAt": date, "isMilestone": false,
            "isBackfill": true, "scrubbed": true,
            "locales": {"en": {"summary": summary, "categories": categories}},
        }));
        previous = Some(reference);
    }
    releases.reverse();
    Ok(releases)
}

pub(super) fn run(
    cx: &Context,
    report: &mut Report,
    action: Action,
    selected: Option<PathBuf>,
) -> Result {
    let selected = selected
        .map(|path| path.canonicalize().map_err(|e| io_error(&path, e)))
        .transpose()?;
    let repos = state::repos(cx)?
        .into_iter()
        .filter(|repo| {
            selected.as_ref().map_or_else(
                || repo.changelog_scope(),
                |path| path == &repo.path && repo.changelog_scope(),
            )
        })
        .collect::<Vec<_>>();
    if selected.is_some() && repos.is_empty() {
        return Err("--repo must identify a studio product repository".into());
    }
    if matches!(action, Action::PublishGh) && !cx.dry && selected.is_none() {
        return Err("select one product with --repo before publishing a GitHub release".into());
    }
    let root = cx.website().join("src/content/generated");
    let mut products = Vec::new();
    let mut latest = Vec::new();
    for repo in repos {
        let releases = releases(&repo.path)?;
        let Some(first) = releases.first() else {
            report.item(
                repo.relative,
                "skipped",
                "no version tags reachable from HEAD",
            );
            continue;
        };
        let slug = match github_slug(&repo.path) {
            Ok(slug) => slug,
            Err(error) => {
                report.errors.push(error);
                continue;
            }
        };
        if matches!(action, Action::PublishGh) {
            report.apply(publish(cx, &repo.path, &slug, first));
            report.item(
                &repo.relative,
                if cx.dry { "would-publish" } else { "checked" },
                first["tag"].clone(),
            );
            continue;
        }
        let data = json!({
            "productId": repo.name, "productName": repo.name, "repo": slug, "latestVersion": first["version"],
            "updatedAt": first["releasedAt"], "releases": releases,
        });
        products.push(json!({
            "productId": repo.name, "productName": repo.name, "repo": slug, "latestVersion": first["version"],
            "updatedAt": first["releasedAt"], "releaseCount": releases.len(),
        }));
        latest.push(json!({
            "productId": repo.name, "version": first["version"], "tag": first["tag"],
            "releasedAt": first["releasedAt"], "summary": first["locales"]["en"]["summary"],
        }));
        super::truth::generated(
            cx,
            report,
            &root.join("changelogs").join(format!("{}.json", repo.name)),
            pretty(&data).as_bytes(),
        )?;
    }
    if matches!(action, Action::Generate) && selected.is_none() && report.errors.is_empty() {
        let generated_at = latest
            .iter()
            .filter_map(|release| release["releasedAt"].as_str())
            .max()
            .unwrap_or("1970-01-01T00:00:00Z");
        let path = root.join("changelogs-index.json");
        if products.is_empty() {
            let existing = read_json(&path)?
                .map(|value| {
                    value["products"]
                        .as_array()
                        .is_some_and(|list| !list.is_empty())
                })
                .unwrap_or(false);
            report.item(
                path.to_string_lossy(),
                if existing { "kept-existing" } else { "skipped" },
                "no product releases found; refusing to write an empty products list",
            );
            if !existing {
                report
                    .warnings
                    .push("changelogs-index.json not generated: no product releases found".into());
            }
        } else {
            let index = json!({"schemaVersion": "1.0.0", "generatedAt": generated_at,
                "supportedLocales": LOCALES, "products": products, "latestReleases": latest});
            super::truth::generated(cx, report, &path, pretty(&index).as_bytes())?;
        }
    }
    Ok(())
}

fn publish(cx: &Context, repo: &Path, slug: &str, release: &Value) -> Result {
    if cx.dry {
        return Ok(());
    }
    let tag = release["tag"].as_str().ok_or("missing release tag")?;
    let existing = exec(
        Command::new("gh")
            .current_dir(repo)
            .args(["release", "view", tag, "--repo", slug]),
    )?;
    if existing.status.success() {
        return Ok(());
    }
    if !String::from_utf8_lossy(&existing.stderr)
        .to_ascii_lowercase()
        .contains("release not found")
    {
        return Err(format!("GitHub release lookup failed for {slug} {tag}"));
    }
    let mut notes = release["locales"]["en"]["summary"]
        .as_str()
        .unwrap_or_default()
        .to_owned();
    for category in CATEGORIES {
        if let Some(items) = release["locales"]["en"]["categories"][category]
            .as_array()
            .filter(|list| !list.is_empty())
        {
            notes.push_str(&format!("\n\n## {category}\n"));
            for note in items.iter().filter_map(Value::as_str) {
                notes.push_str(&format!("- {note}\n"));
            }
        }
    }
    checked(Command::new("gh").current_dir(repo).args([
        "release",
        "create",
        tag,
        "--repo",
        slug,
        "--verify-tag",
        "--title",
        tag,
        "--notes",
        &notes,
    ]))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn filters_release_tags_and_private_subjects() {
        assert!(release_tag("v1.0.0-rc.1"));
        assert!(!release_tag("v1.0.0-dev.abc1234"));
        assert!(!release_tag("pkg/core@1.0.0"));
        assert_eq!(
            entry("fix(ui): repair keyboard navigation"),
            Some(("Fixed", "repair keyboard navigation"))
        );
        assert_eq!(entry("feat: migrate PMTC"), None);
        assert_eq!(entry("feat: connect 192.0.2.1"), None);
    }
}
