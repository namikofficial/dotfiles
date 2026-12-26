use super::*;
use std::collections::{BTreeMap, BTreeSet};
use std::ffi::OsStr;
use std::io::Seek;
use std::os::unix::fs::DirBuilderExt;

const CATEGORIES: [&str; 4] = ["db", "keystores", "env", "git-bundles"];
const DEFAULT_CONFIG: &str = include_str!("../../../../systemd/studio/backup.toml.example");
const DB_QUERY: &str = "SELECT datname FROM pg_database WHERE datallowconn AND NOT datistemplate AND has_database_privilege(datname, 'CONNECT') ORDER BY datname";
const REMOTE_QUERY: &str = "sudo -n -u postgres psql -XAt -c \"SELECT datname FROM pg_database WHERE NOT datistemplate AND datname LIKE 'noxorigin%' ORDER BY datname\"";

struct Config {
    root: PathBuf,
    identity: PathBuf,
    policy: PathBuf,
    local_postgres: bool,
    ssh_host: Option<String>,
    rsync_path: Option<String>,
    rclone_remote: Option<String>,
    sources: Vec<PathBuf>,
    exclude_databases: BTreeSet<String>,
}

fn config(cx: &Context) -> Result<(Config, PathBuf, bool)> {
    let path = cx.config.join("noxctl/backup.toml");
    let (body, missing) = match fs::read_to_string(&path) {
        Ok(body) => (body, false),
        Err(error) if error.kind() == io::ErrorKind::NotFound => (DEFAULT_CONFIG.to_owned(), true),
        Err(error) => return Err(io_error(&path, error)),
    };
    let table: toml::Table = body
        .parse()
        .map_err(|_| format!("invalid TOML in {}", path.display()))?;
    for key in table.keys() {
        if ![
            "root",
            "identity",
            "sops_policy",
            "local_postgres",
            "ssh_host",
            "rsync_path",
            "rclone_remote",
            "sources",
            "exclude_databases",
        ]
        .contains(&key.as_str())
        {
            return Err(format!("unknown backup config field {key}"));
        }
    }
    let string = |key: &str| -> Result<Option<String>> {
        table
            .get(key)
            .map(|v| {
                v.as_str()
                    .map(str::to_owned)
                    .ok_or_else(|| format!("{key} must be a string"))
            })
            .transpose()
    };
    let list = |key: &str| -> Result<Vec<String>> {
        table.get(key).map_or_else(
            || Ok(Vec::new()),
            |v| {
                v.as_array()
                    .ok_or_else(|| format!("{key} must be an array"))?
                    .iter()
                    .map(|v| {
                        v.as_str()
                            .map(str::to_owned)
                            .ok_or_else(|| format!("{key} must contain strings"))
                    })
                    .collect()
            },
        )
    };
    let absolute = |value: String| -> Result<PathBuf> {
        let path = if let Some(rest) = value.strip_prefix("~/") {
            cx.home.join(rest)
        } else {
            value.into()
        };
        if path.is_absolute()
            && !path
                .components()
                .any(|part| part == std::path::Component::ParentDir)
        {
            Ok(path)
        } else {
            Err("backup paths must be absolute or start with ~/ and may not contain ..".into())
        }
    };
    let option = |key| string(key).map(|value| value.filter(|value| !value.is_empty()));
    let identity = match env::var("SOPS_AGE_KEY_FILE")
        .ok()
        .filter(|path| !path.is_empty())
        .or(string("identity")?)
    {
        Some(path) => absolute(path)?,
        None => cx.config.join("sops/age/keys.txt"),
    };
    let config = Config {
        root: absolute(string("root")?.unwrap_or("~/Documents/backups".into()))?,
        identity,
        policy: absolute(
            string("sops_policy")?
                .unwrap_or("~/Documents/code/noxorigin/noxorigin/.sops.yaml".into()),
        )?,
        local_postgres: table.get("local_postgres").map_or(Ok(true), |v| {
            v.as_bool().ok_or("local_postgres must be a boolean")
        })?,
        ssh_host: option("ssh_host")?,
        rsync_path: option("rsync_path")?,
        rclone_remote: option("rclone_remote")?,
        sources: list("sources")?
            .into_iter()
            .map(absolute)
            .collect::<Result<_>>()?,
        exclude_databases: list("exclude_databases")?.into_iter().collect(),
    };
    if config
        .ssh_host
        .as_ref()
        .is_some_and(|value| !identifier(value) || value.starts_with('-'))
    {
        return Err("invalid backup ssh_host".into());
    }
    if config
        .rsync_path
        .as_ref()
        .is_some_and(|path| !path.starts_with('/'))
    {
        return Err("backup rsync_path must be an absolute remote directory".into());
    }
    if config
        .rclone_remote
        .as_ref()
        .is_some_and(|remote| !remote.contains(':') || remote.starts_with('-'))
    {
        return Err("backup rclone_remote must be an rclone remote:path".into());
    }
    Ok((config, path, missing))
}

fn identifier(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || b"_-".contains(&byte))
}

fn local_day() -> Result<String> {
    checked(Command::new("date").arg("+%F").env("TZ", "Asia/Kolkata")).map(|out| output_text(&out))
}

fn private_dir(path: &Path) -> Result {
    match fs::symlink_metadata(path) {
        Ok(info) if info.is_dir() => Ok(()),
        Ok(_) => Err(format!(
            "backup directory is not a regular directory: {}",
            path.display()
        )),
        Err(error) if error.kind() == io::ErrorKind::NotFound => fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(path)
            .map_err(|e| io_error(path, e)),
        Err(error) => Err(io_error(path, error)),
    }
}

fn policy_keys(path: &Path) -> Result<Option<Vec<String>>> {
    let bytes = match fs::read_to_string(path) {
        Ok(body) => body,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(io_error(path, error)),
    };
    let keys = bytes
        .split(|c: char| !c.is_ascii_alphanumeric())
        .filter(|word| {
            ((word.starts_with("age1") && word.len() == 62)
                || (word.starts_with("age1pq1") && word.len() == 1959))
                && word
                    .bytes()
                    .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
        })
        .map(str::to_owned)
        .collect::<BTreeSet<_>>();
    if keys.is_empty() {
        return Err(format!("{} contains no age recipients", path.display()));
    }
    Ok(Some(keys.into_iter().collect()))
}

fn recipients(cx: &Context, cfg: &Config, report: &mut Report) -> Result<Vec<String>> {
    let managed_policy = cx.config.join("noxctl/.sops.yaml");
    let policy = match policy_keys(&cfg.policy)? {
        Some(keys) => Some(keys),
        None => policy_keys(&managed_policy)?,
    };
    match fs::symlink_metadata(&cfg.identity) {
        Ok(meta) if meta.is_file() && meta.permissions().mode() & 0o777 == 0o600 => {}
        Ok(_) => return Err("age identity must be a regular file with mode 0600".into()),
        Err(error) if error.kind() == io::ErrorKind::NotFound => {
            if policy.is_some() {
                return Err(
                    "age identity is missing and an existing .sops.yaml names recipients".into(),
                );
            }
            if cfg.identity != cx.config.join("sops/age/keys.txt") {
                return Err("configured age identity is missing".into());
            }
            if cx.dry {
                report.item("age identity", "would-create", "0600");
                return Ok(Vec::new());
            }
            let dir = cfg.identity.parent().ok_or("missing age key directory")?;
            private_dir(dir)?;
            let temp = dir.join(format!(
                ".noxctl-identity-{}-{}",
                std::process::id(),
                epoch()?.as_nanos()
            ));
            let result = (|| -> Result {
                let help = exec(Command::new("age-keygen").arg("--help"))?;
                let supports_classic = [&help.stdout, &help.stderr]
                    .iter()
                    .any(|bytes| String::from_utf8_lossy(bytes).contains("-pq=false"));
                let mut keygen = Command::new("age-keygen");
                if supports_classic {
                    // SOPS versions that predate hybrid age keys still use this identity.
                    keygen.arg("-pq=false");
                }
                checked(keygen.arg("-o").arg(&temp))?;
                fs::set_permissions(&temp, fs::Permissions::from_mode(0o600))
                    .map_err(|e| io_error(&temp, e))?;
                fs::hard_link(&temp, &cfg.identity).map_err(|e| io_error(&cfg.identity, e))
            })();
            let _ = fs::remove_file(&temp);
            result?;
        }
        Err(error) => return Err(io_error(&cfg.identity, error)),
    }
    let public = output_text(&checked(
        Command::new("age-keygen").arg("-y").arg(&cfg.identity),
    )?);
    let local_keys = public.lines().collect::<Vec<_>>();
    if local_keys.is_empty() {
        return Err("age identity has no public recipients".into());
    }
    if let Some(keys) = policy {
        if !local_keys
            .iter()
            .any(|local| keys.iter().any(|key| key == local))
        {
            return Err(
                "local age identity does not match an existing .sops.yaml recipient".into(),
            );
        }
        return Ok(keys);
    }
    let value = local_keys.join(",");
    cx.write(
        report,
        &managed_policy,
        format!("creation_rules:\n  - age: {value}\n").as_bytes(),
        false,
    )?;
    Ok(local_keys.into_iter().map(str::to_owned).collect())
}

pub(super) fn run(cx: &Context, report: &mut Report, verify_only: bool) -> Result {
    let (cfg, path, missing) = config(cx)?;
    let today = local_day()?;
    let full = utc_date(Some(&today), "+%u")? == "7";
    report.item("backup root", "configured", cfg.root.to_string_lossy());
    if cx.dry {
        if verify_only {
            report.item(
                "latest encrypted backups",
                "would-verify",
                "age decrypt + pg_restore --list for database dumps",
            );
        } else {
            recipients(cx, &cfg, report)?;
            report.item(
                "backup.toml",
                if missing { "would-write" } else { "exists" },
                path.to_string_lossy(),
            );
            for category in CATEGORIES {
                report.item(category, "would-back-up", today.as_str());
            }
            report.item(
                "git bundles",
                if full {
                    "would-full"
                } else {
                    "would-save-dirty-and-unpushed"
                },
                Value::Null,
            );
            report.item(
                "retention",
                "would-prune",
                "14 daily / 8 weekly / 12 monthly",
            );
            offsite(&cfg, report, true)?;
        }
        return Ok(());
    }
    private_dir(&cfg.root)?;
    let locker = cfg.root.join(".noxctl-backup.lock");
    let lock = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .open(&locker)
        .map_err(|e| io_error(&locker, e))?;
    lock.try_lock()
        .map_err(|e| format!("cannot acquire backup lock: {e}"))?;
    let status_path = cx.state.join("backup.json");
    let mut status = read_json(&status_path)?.unwrap_or(json!({
        "lastRun": null, "lastVerifiedRestore": null, "offsiteSynced": false,
    }));
    if verify_only {
        verify(&cfg, report)?;
        status["lastVerifiedRestore"] = json!(now()?);
    } else {
        if missing {
            cx.write(report, &path, DEFAULT_CONFIG.as_bytes(), false)?;
        }
        let keys = recipients(cx, &cfg, report)?;
        let folders = CATEGORIES
            .iter()
            .map(|category| cfg.root.join(category).join(&today))
            .collect::<Vec<_>>();
        for folder in &folders {
            private_dir(folder.parent().ok_or("invalid backup directory")?)?;
            private_dir(folder)?;
        }
        let result = databases(&cfg, report, &folders[0], &keys);
        report.apply(result);
        let result = files(cx, &cfg, report, &folders[1], &folders[2], &keys);
        report.apply(result);
        let result = bundles(cx, report, &folders[3], &keys, full);
        report.apply(result);
        if report.errors.is_empty() {
            for category in CATEGORIES {
                let base = cfg.root.join(category);
                let day = base.join(&today);
                if !day.join(".noxctl-complete").is_file() {
                    atomic_write(&day.join(".noxctl-complete"), b"complete\n", true)?;
                }
                prune(&base, &today)?;
            }
            if !status["lastRun"]
                .as_str()
                .is_some_and(|value| value.starts_with(&today))
            {
                status["lastRun"] = json!(checked(
                    Command::new("date")
                        .args(["--iso-8601=seconds"])
                        .env("TZ", "Asia/Kolkata")
                )
                .map(|out| output_text(&out))?);
            }
        }
        status["offsiteSynced"] = json!(offsite(&cfg, report, false)?);
    }
    cx.write(report, &status_path, pretty(&status).as_bytes(), false)
}

fn encrypt(producer: &mut Command, dest: &Path, keys: &[String], report: &mut Report) -> Result {
    if fs::symlink_metadata(dest).is_ok_and(|meta| meta.is_file() && meta.len() > 0) {
        report.item(dest.to_string_lossy(), "unchanged", Value::Null);
        return Ok(());
    }
    let temp = dest.with_extension(format!(
        "tmp-{}-{}",
        std::process::id(),
        epoch()?.as_nanos()
    ));
    let file = OpenOptions::new()
        .create_new(true)
        .write(true)
        .mode(0o600)
        .open(&temp)
        .map_err(|e| io_error(&temp, e))?;
    let mut age = Command::new("age");
    for key in keys {
        age.arg("-r").arg(key);
    }
    let outcome = (|| -> Result {
        let program = producer.get_program().to_string_lossy().into_owned();
        let mut process = producer
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| format!("{program}: {e}"))?;
        let input = process
            .stdout
            .take()
            .ok_or("missing backup producer stream")?;
        let encrypted = age.stdin(input).stdout(file).stderr(Stdio::null()).status();
        drop(age);
        let produced = process.wait().map_err(|e| format!("{program}: {e}"))?;
        if !produced.success() || !encrypted.is_ok_and(|status| status.success()) {
            return Err(format!("{program} / age failed for {}", dest.display()));
        }
        fs::File::open(&temp)
            .and_then(|file| file.sync_all())
            .map_err(|e| io_error(&temp, e))?;
        fs::rename(&temp, dest).map_err(|e| io_error(dest, e))
    })();
    if outcome.is_err() {
        let _ = fs::remove_file(&temp);
    }
    outcome?;
    report.item(dest.to_string_lossy(), "encrypted", Value::Null);
    Ok(())
}

fn ssh(host: &str) -> Command {
    let mut cmd = Command::new("ssh");
    cmd.args([
        "-o",
        "BatchMode=yes",
        "-o",
        "ConnectTimeout=10",
        "-o",
        "ServerAliveInterval=15",
        "-o",
        "ServerAliveCountMax=2",
        "--",
        host,
    ]);
    cmd
}

#[derive(Clone, Copy)]
enum LocalPostgres {
    Socket,
    Tcp,
    Docker,
}

impl LocalPostgres {
    const ALL: [Self; 3] = [Self::Socket, Self::Tcp, Self::Docker];

    fn label(self) -> &'static str {
        match self {
            Self::Socket => "local socket",
            Self::Tcp => "127.0.0.1:5432",
            Self::Docker => "docker noxorigin-postgres-1",
        }
    }

    fn discovery(self) -> Command {
        match self {
            Self::Socket => {
                let mut cmd = Command::new("psql");
                cmd.env("PGCONNECT_TIMEOUT", "5")
                    .args(["-XAtw", "-d", "postgres", "-c", DB_QUERY]);
                cmd
            }
            Self::Tcp => {
                let mut cmd = Command::new("psql");
                cmd.env("PGCONNECT_TIMEOUT", "5").args([
                    "-XAtw",
                    "-h",
                    "127.0.0.1",
                    "-p",
                    "5432",
                    "-d",
                    "postgres",
                    "-c",
                    DB_QUERY,
                ]);
                cmd
            }
            Self::Docker => {
                let mut cmd = Command::new("docker");
                cmd.args([
                    "exec",
                    "noxorigin-postgres-1",
                    "psql",
                    "-XAt",
                    "-U",
                    "noxorigin",
                    "-d",
                    "postgres",
                    "-c",
                    DB_QUERY,
                ]);
                cmd
            }
        }
    }

    fn dump(self, database: &str) -> Command {
        match self {
            Self::Socket => {
                let mut cmd = Command::new("pg_dump");
                cmd.env("PGCONNECT_TIMEOUT", "5")
                    .args(["-Fc", "-w", "--dbname", database]);
                cmd
            }
            Self::Tcp => {
                let mut cmd = Command::new("pg_dump");
                cmd.env("PGCONNECT_TIMEOUT", "5").args([
                    "-Fc",
                    "-w",
                    "-h",
                    "127.0.0.1",
                    "-p",
                    "5432",
                    "--dbname",
                    database,
                ]);
                cmd
            }
            Self::Docker => {
                let mut cmd = Command::new("docker");
                cmd.args([
                    "exec",
                    "noxorigin-postgres-1",
                    "pg_dump",
                    "-Fc",
                    "-w",
                    "-U",
                    "noxorigin",
                    "--dbname",
                    database,
                ]);
                cmd
            }
        }
    }
}

fn dump_databases(
    cfg: &Config,
    report: &mut Report,
    folder: &Path,
    keys: &[String],
    scope: &str,
    list: &str,
    mut dump_for: impl FnMut(&str) -> Command,
) -> Result {
    for database in list
        .lines()
        .filter(|database| !cfg.exclude_databases.contains(*database))
    {
        if !identifier(database) || database.starts_with('-') {
            report.errors.push(format!(
                "{scope} PostgreSQL returned an unsupported database identifier"
            ));
            continue;
        }
        let mut dump = dump_for(database);
        let result = encrypt(
            &mut dump,
            &folder.join(format!("{scope}-{database}.dump.age")),
            keys,
            report,
        );
        report.apply(result);
    }
    Ok(())
}

fn databases(cfg: &Config, report: &mut Report, folder: &Path, keys: &[String]) -> Result {
    if cfg.local_postgres {
        let mut failures = Vec::new();
        let mut discovered = None;
        for method in LocalPostgres::ALL {
            match checked(&mut method.discovery()) {
                Ok(output) => {
                    discovered = Some((method, output_text(&output)));
                    break;
                }
                Err(error) => failures.push(format!("{} ({error})", method.label())),
            }
        }
        match discovered {
            Some((method, list)) => {
                dump_databases(cfg, report, folder, keys, "local", &list, |database| {
                    method.dump(database)
                })?
            }
            None => report.errors.push(format!(
                "local PostgreSQL discovery failed: {}",
                failures.join(", ")
            )),
        }
    }
    if let Some(host) = cfg.ssh_host.as_deref() {
        let mut cmd = ssh(host);
        cmd.arg(REMOTE_QUERY);
        match checked(&mut cmd) {
            Ok(output) => dump_databases(
                cfg,
                report,
                folder,
                keys,
                host,
                &output_text(&output),
                |database| {
                    let mut command = ssh(host);
                    command.arg(format!(
                        "sudo -n -u postgres pg_dump -Fc -w --dbname={database}"
                    ));
                    command
                },
            )?,
            Err(error) => report
                .errors
                .push(format!("{host} PostgreSQL discovery: {error}")),
        }
    }
    Ok(())
}

fn safe_label(path: &str) -> String {
    // Encode path separators and punctuation without collisions.
    path.bytes()
        .map(|byte| {
            if byte.is_ascii_alphanumeric() {
                (byte as char).to_string()
            } else {
                format!("%{byte:02x}")
            }
        })
        .collect()
}

fn files(
    cx: &Context,
    cfg: &Config,
    report: &mut Report,
    stores: &Path,
    envs: &Path,
    keys: &[String],
) -> Result {
    let mut paths = BTreeSet::new();
    for repo in state::repos(cx)?
        .into_iter()
        .filter(state::Repo::hooks_scope)
    {
        paths.insert(repo.path);
    }
    paths.extend(cfg.sources.iter().cloned());
    let mut inputs = [BTreeSet::new(), BTreeSet::new()];
    for path in paths {
        for input in shallow_inputs(&path)?
            .into_iter()
            .filter(|p| p.is_file() && !p.is_symlink())
        {
            let Some(name) = input
                .file_name()
                .and_then(OsStr::to_str)
                .map(str::to_ascii_lowercase)
            else {
                continue;
            };
            if [".jks", ".keystore", ".p12"]
                .iter()
                .any(|ext| name.ends_with(ext))
            {
                inputs[0].insert(input);
            } else if name.starts_with(".env")
                && !name
                    .split('.')
                    .any(|part| matches!(part, "example" | "sample" | "template"))
            {
                inputs[1].insert(input);
            }
        }
    }
    for (folder, paths) in [(stores, &inputs[0]), (envs, &inputs[1])] {
        if paths.is_empty() {
            report.item(folder.to_string_lossy(), "skipped", "no matching files");
            continue;
        }
        let mut tar = Command::new("tar");
        tar.args(["-cf", "-", "-C", "/", "--"]);
        for path in paths {
            tar.arg(path.strip_prefix("/").map_err(|e| e.to_string())?);
        }
        encrypt(&mut tar, &folder.join("files.tar.age"), keys, report)?;
    }
    Ok(())
}

fn shallow_inputs(path: &Path) -> Result<Vec<PathBuf>> {
    let mut inputs = vec![path.to_path_buf()];
    if fs::symlink_metadata(path).is_ok_and(|meta| meta.is_dir()) {
        for entry in entries(path)? {
            let child = entry.path();
            if entry
                .file_type()
                .map_err(|e| io_error(&child, e))?
                .is_file()
            {
                inputs.push(child);
            } else if ["android", "keystores", "signing", "secrets"]
                .iter()
                .any(|name| child.ends_with(name))
                && !child.is_symlink()
            {
                inputs.extend(entries(&child)?.into_iter().map(|entry| entry.path()));
            }
        }
    }
    Ok(inputs)
}

fn bundles(
    cx: &Context,
    report: &mut Report,
    folder: &Path,
    keys: &[String],
    full: bool,
) -> Result {
    for repo in state::repos(cx)?
        .into_iter()
        .filter(state::Repo::hooks_scope)
    {
        let refs = git_text(
            &repo.path,
            &["rev-list", "--max-count=1", "--all", "--not", "--remotes"],
        )?;
        let dirty = !state::dirty_paths(&repo.path)?.is_empty();
        if !full && !dirty && refs.is_empty() {
            continue;
        }
        if !exec(git(&repo.path).args(["rev-parse", "--verify", "--quiet", "HEAD"]))?
            .status
            .success()
        {
            continue;
        }
        let label = safe_label(&repo.relative);
        let mut bundle = git(&repo.path);
        bundle.args(["bundle", "create", "-", "--all"]);
        if !full && !refs.is_empty() {
            bundle.args(["--not", "--remotes"]);
        }
        encrypt(
            &mut bundle,
            &folder.join(format!("{label}.bundle.age")),
            keys,
            report,
        )?;
        if dirty {
            for (label_suffix, flag) in [("index", "--cached"), ("worktree", "--no-ext-diff")] {
                let mut patch = git(&repo.path);
                patch.args([
                    "diff",
                    "--binary",
                    "--no-textconv",
                    "--no-ext-diff",
                    flag,
                    "--",
                ]);
                encrypt(
                    &mut patch,
                    &folder.join(format!("{label}-{label_suffix}.patch.age")),
                    keys,
                    report,
                )?;
            }
            let files = checked(git(&repo.path).args([
                "ls-files",
                "--others",
                "--exclude-standard",
                "-z",
            ]))?;
            let names = files
                .stdout
                .split(|byte| *byte == 0)
                .filter(|name| !name.is_empty())
                .collect::<Vec<_>>();
            if !names.is_empty() {
                use std::os::unix::ffi::OsStrExt;
                let mut tar = Command::new("tar");
                tar.current_dir(&repo.path)
                    .args(["-cf", "-", "--no-recursion", "--"]);
                for name in names {
                    tar.arg(OsStr::from_bytes(name));
                }
                encrypt(
                    &mut tar,
                    &folder.join(format!("{label}-untracked.tar.age")),
                    keys,
                    report,
                )?;
            }
        }
    }
    Ok(())
}

fn date_dir(name: &str) -> bool {
    name.len() == 10
        && name.bytes().enumerate().all(|(i, b)| {
            if i == 4 || i == 7 {
                b == b'-'
            } else {
                b.is_ascii_digit()
            }
        })
}

fn prune(base: &Path, today: &str) -> Result {
    let mut days = entries(base)?
        .into_iter()
        .filter_map(|entry| {
            let name = entry.file_name().into_string().ok()?;
            (date_dir(&name)
                && name.as_str() <= today
                && entry.file_type().ok()?.is_dir()
                && entry.path().join(".noxctl-complete").is_file())
            .then_some(name)
        })
        .collect::<Vec<_>>();
    days.reverse();
    let mut weeks = BTreeSet::new();
    let mut months = BTreeSet::new();
    let daily_cutoff = utc_date(Some(&format!("{today} -13 days")), "+%F")?;
    for day in days {
        let week = utc_date(Some(&day), "+%G-%V")?;
        let month = day[..7].to_owned();
        let weekly = !weeks.contains(&week) && weeks.len() < 8 && weeks.insert(week);
        let monthly = !months.contains(&month) && months.len() < 12 && months.insert(month);
        if day < daily_cutoff && !weekly && !monthly {
            let path = base.join(day);
            fs::remove_dir_all(&path).map_err(|e| io_error(&path, e))?;
        }
    }
    Ok(())
}

fn valid_restore_listing(stdout: &[u8]) -> bool {
    let mut archive_header = false;
    let mut database = false;
    let mut entry = false;
    for line in stdout.split(|byte| *byte == b'\n') {
        archive_header |= line.starts_with(b"; Archive created at ");
        database |= line.starts_with(b";     dbname: ");
        entry |= line.first().is_some_and(u8::is_ascii_digit);
    }
    entry || archive_header && database
}

fn verify(cfg: &Config, report: &mut Report) -> Result {
    let mut latest = BTreeMap::new();
    let base = cfg.root.join("db");
    for day in entries(&base)? {
        if !date_dir(&day.file_name().to_string_lossy())
            || !day
                .file_type()
                .map_err(|e| io_error(&day.path(), e))?
                .is_dir()
        {
            continue;
        }
        for dump in entries(&day.path())? {
            if dump.file_name().to_string_lossy().ends_with(".dump.age")
                && dump
                    .file_type()
                    .map_err(|e| io_error(&dump.path(), e))?
                    .is_file()
            {
                latest.insert(dump.file_name(), dump.path());
            }
        }
    }
    if latest.is_empty() {
        return Err("no encrypted database dumps found to verify".into());
    }
    for path in latest.values() {
        let mut dump = tempfile::tempfile().map_err(|e| format!("restore scratch file: {e}"))?;
        let output = dump
            .try_clone()
            .map_err(|e| format!("restore scratch file: {e}"))?;
        let decrypt_status = Command::new("age")
            .arg("-d")
            .arg("-i")
            .arg(&cfg.identity)
            .arg(path)
            .stdin(Stdio::null())
            .stdout(output)
            .stderr(Stdio::null())
            .status()
            .map_err(|e| format!("age: {e}"))?;
        dump.rewind()
            .map_err(|e| format!("restore scratch file: {e}"))?;
        let restore = Command::new("pg_restore")
            .arg("--list")
            .stdin(dump)
            .stderr(Stdio::null())
            .output();
        if !decrypt_status.success()
            || !restore.is_ok_and(|out| out.status.success() && valid_restore_listing(&out.stdout))
        {
            return Err(format!(
                "restore verification failed for {}",
                path.display()
            ));
        }
        report.item(
            path.to_string_lossy(),
            "verified",
            "age + pg_restore --list",
        );
    }
    Ok(())
}

fn offsite(cfg: &Config, report: &mut Report, dry: bool) -> Result<bool> {
    let mut synced = 0;
    let mut destinations = 0;
    if let (Some(host), Some(path)) = (&cfg.ssh_host, &cfg.rsync_path) {
        destinations += 1;
        if dry {
            report.item("rsync", "would-copy", format!("{host}:{path}"));
        } else {
            let mut command = Command::new("rsync");
            command.args(["-rt", "--protect-args", "--timeout=60", "-e",
                "ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=2",
                "--relative", "--include=*/", "--include=*.age", "--exclude=*", "--"]);
            for category in CATEGORIES {
                command.arg(format!("{}/./{category}/", cfg.root.display()));
            }
            command.arg(format!("{host}:{path}"));
            if checked(&mut command).is_ok() {
                synced += 1;
                report.item("rsync", "copied", Value::Null);
            } else {
                report.errors.push("offsite SSH rsync failed".into());
            }
        }
    }
    if let Some(remote) = &cfg.rclone_remote {
        destinations += 1;
        if !command_exists("rclone") {
            report
                .warnings
                .push("rclone is unavailable; cloud copy skipped".into());
        } else if dry {
            report.item("rclone", "would-copy", remote.as_str());
        } else if CATEGORIES.into_iter().all(|category| {
            checked(
                Command::new("rclone")
                    .args([
                        "copy",
                        "--include",
                        "**.age",
                        "--contimeout",
                        "10s",
                        "--timeout",
                        "60s",
                        "--retries",
                        "2",
                        "--",
                    ])
                    .arg(cfg.root.join(category))
                    .arg(format!(
                        "{}{category}",
                        if remote.ends_with([':', '/']) {
                            remote.to_owned()
                        } else {
                            format!("{remote}/")
                        }
                    )),
            )
            .is_ok()
        }) {
            synced += 1;
            report.item("rclone", "copied", Value::Null);
        } else {
            report.errors.push("offsite rclone copy failed".into());
        }
    } else {
        report.item("rclone", "skipped", "rclone_remote is unconfigured");
    }
    Ok(destinations > 0 && synced == destinations)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn distinct_repository_labels() {
        assert_ne!(safe_label("noxorigin/game"), safe_label("noxorigin%2fgame"));
        assert!(!date_dir("2026-12-26.tmp"));
    }

    #[test]
    fn accepts_empty_database_restore_listing() {
        assert!(valid_restore_listing(
            b";\n; Archive created at 2026-12-26 14:13:18 IST\n;     dbname: noxorigin\n"
        ));
        assert!(valid_restore_listing(
            b"1; 0 0 TABLE public users postgres\n"
        ));
        assert!(!valid_restore_listing(b"not an archive\n"));
    }
}
