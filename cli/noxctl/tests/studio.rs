use serde_json::Value;
use std::fs;
use std::io::Write;
use std::os::unix::fs::{symlink, PermissionsExt};
use std::path::Path;
use std::process::{Command, Output, Stdio};

struct Fixture(tempfile::TempDir);

impl Fixture {
    fn new() -> Self {
        let fixture = Self(tempfile::tempdir().unwrap());
        fs::create_dir_all(fixture.home().join("Documents/code")).unwrap();
        fixture
    }

    fn home(&self) -> &Path {
        self.0.path()
    }

    fn command(&self, program: &str) -> Command {
        let mut command = Command::new(program);
        command
            .env("HOME", self.home())
            .env("GIT_CONFIG_NOSYSTEM", "1")
            .env("GIT_CONFIG_GLOBAL", "/dev/null")
            .env_remove("XDG_CONFIG_HOME")
            .env_remove("XDG_STATE_HOME")
            .env_remove("SOPS_AGE_KEY_FILE")
            .env_remove("GIT_DIR")
            .env_remove("GIT_WORK_TREE")
            .env_remove("GIT_INDEX_FILE");
        command
    }

    fn noxctl(&self, args: &[&str]) -> Output {
        self.command(env!("CARGO_BIN_EXE_noxctl"))
            .args(args)
            .output()
            .unwrap()
    }

    fn repo(&self, name: &str) -> std::path::PathBuf {
        let repo = self.home().join("Documents/code").join(name);
        fs::create_dir_all(&repo).unwrap();
        ok(self.git(&repo, &["init", "-q", "-b", "dev"]));
        ok(self.git(&repo, &["config", "user.name", "Studio Tests"]));
        ok(self.git(&repo, &["config", "user.email", "fixtures@example.test"]));
        repo
    }

    fn git(&self, repo: &Path, args: &[&str]) -> Output {
        self.command("git")
            .arg("-C")
            .arg(repo)
            .args(args)
            .output()
            .unwrap()
    }
}

fn ok(output: Output) -> Output {
    assert!(
        output.status.success(),
        "stdout={}\nstderr={}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    output
}

#[test]
fn studio_hook_lifecycle_blocks_staged_risks_and_leaves_state_clean() {
    let fixture = Fixture::new();
    let dotfiles = fixture.repo("dotfiles");
    let client = fixture.repo("noxorigin/trackMe");
    let product = fixture.repo("noxorigin/example-product");
    let original = product.join(".git/original-hooks");
    fs::create_dir(&original).unwrap();
    fs::write(
        original.join("commit-msg"),
        "#!/bin/sh\nprintf hooked > .git/studio-previous-hook\n",
    )
    .unwrap();
    fs::set_permissions(
        original.join("commit-msg"),
        fs::Permissions::from_mode(0o755),
    )
    .unwrap();
    ok(fixture.git(
        &product,
        &["config", "core.hooksPath", ".git/original-hooks"],
    ));
    ok(fixture.git(
        &dotfiles,
        &["commit", "--allow-empty", "-m", "chore: seed fixture"],
    ));
    let hooks = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../git/hooks");
    fs::create_dir_all(dotfiles.join("git")).unwrap();
    symlink(&hooks, dotfiles.join("git/hooks")).unwrap();
    let bin = fixture.home().join(".local/bin");
    fs::create_dir_all(&bin).unwrap();
    symlink(env!("CARGO_BIN_EXE_noxctl"), bin.join("noxctl")).unwrap();

    let plan = ok(fixture.noxctl(&["--json", "s", "hooks", "install", "--dry-run"]));
    assert_eq!(
        serde_json::from_slice::<Value>(&plan.stdout).unwrap()["dryRun"],
        true
    );
    assert_eq!(
        ok(fixture.git(&product, &["config", "--local", "--get", "core.hooksPath"])).stdout,
        b".git/original-hooks\n"
    );
    ok(fixture.noxctl(&["studio", "hooks", "install"]));
    ok(fixture.noxctl(&["studio", "hooks", "check"]));
    assert!(!fixture
        .git(&client, &["config", "--local", "--get", "core.hooksPath"])
        .status
        .success());

    fs::write(product.join("STATE.md"), "# Handwritten status\n").unwrap();
    ok(fixture.git(&product, &["add", "STATE.md"]));
    assert!(!fixture
        .git(&product, &["commit", "-m", "bad subject"])
        .status
        .success());
    ok(fixture.git(
        &product,
        &[
            "commit",
            "-m",
            "feat: add status",
            "-m",
            "Co-authored-by: GitHub Copilot <bot@example.test>",
        ],
    ));
    let message = ok(fixture.git(&product, &["log", "-1", "--format=%B"]));
    assert!(product.join(".git/studio-previous-hook").exists());
    assert!(!String::from_utf8_lossy(&message.stdout).contains("Copilot"));
    assert!(ok(fixture.git(&product, &["status", "--porcelain"]))
        .stdout
        .is_empty());
    ok(fixture.git(&product, &["tag", "v1.0.0"]));
    let snapshot = fixture
        .home()
        .join(".local/state/noxctl/repos/example-product.json");
    let snapshot: Value = serde_json::from_slice(&fs::read(snapshot).unwrap()).unwrap();
    assert_eq!(snapshot.as_object().unwrap().len(), 13);
    assert_eq!(snapshot["latestTag"], "v1.0.0");
    assert_eq!(snapshot["dirty"], false);

    let secret = ["rzp", "live", "testfixture"].join("_");
    fs::write(product.join("notes.txt"), &secret).unwrap();
    ok(fixture.git(&product, &["add", "notes.txt"]));
    fs::write(product.join("notes.txt"), "safe worktree").unwrap();
    let blocked = fixture.git(&product, &["commit", "-m", "fix: update notes"]);
    assert!(!blocked.status.success());
    assert!(!String::from_utf8_lossy(&blocked.stderr).contains(&secret));
    ok(fixture.git(&product, &["add", "notes.txt"]));
    fs::write(product.join("notes.txt"), &secret).unwrap();
    ok(fixture.git(&product, &["commit", "-m", "fix: update notes"]));

    fs::write(
        product.join("generated.ts"),
        "/* DO NOT EDIT — GENERATED BY noxctl studio sync-truth */\n",
    )
    .unwrap();
    ok(fixture.git(&product, &["add", "generated.ts"]));
    assert!(!fixture
        .git(&product, &["commit", "-m", "fix: edit generated output"])
        .status
        .success());

    let remote = fixture.home().join("remote.git");
    ok(fixture
        .command("git")
        .args(["init", "-q", "--bare", remote.to_str().unwrap()])
        .output()
        .unwrap());
    ok(fixture.git(&product, &["remote", "add", "origin", remote.to_str().unwrap()]));
    let mut push = fixture
        .command(hooks.join("pre-push").to_str().unwrap())
        .current_dir(&product)
        .env("NOX_SKIP_HOOKS", "1")
        .args(["origin", "example.test"])
        .stdin(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    push.stdin
        .take()
        .unwrap()
        .write_all(b"refs/heads/dev abc refs/heads/main def\n")
        .unwrap();
    let pushed = push.wait_with_output().unwrap();
    assert!(pushed.status.success());

    ok(fixture.noxctl(&["studio", "state-sync"]));
    ok(fixture.noxctl(&["studio", "state-sync", "--check"]));
    let state = fs::read_to_string(product.join("STATE.md")).unwrap();
    assert!(state.starts_with("# Handwritten status\n"));
    ok(fixture.noxctl(&["studio", "rollback", "hooks", "--dry-run"]));
    ok(fixture.noxctl(&["studio", "hooks", "check"]));
    ok(fixture.noxctl(&["studio", "rollback", "hooks"]));
    assert_eq!(
        ok(fixture.git(&product, &["config", "--local", "--get", "core.hooksPath"])).stdout,
        b".git/original-hooks\n"
    );
    assert!(product.join("STATE.md").exists());
}

#[test]
fn age_backup_creates_a_private_key_and_keeps_existing_ciphertext() {
    let fixture = Fixture::new();
    if Command::new("age").arg("--version").output().is_err() {
        return;
    }
    let dir = fixture.home().join(".config/noxctl");
    fs::create_dir_all(&dir).unwrap();
    fs::write(
        dir.join("backup.toml"),
        "local_postgres = false\nssh_host = \"\"\nsources = [\"~/input\"]\n",
    )
    .unwrap();
    let source = fixture.home().join("input");
    fs::create_dir_all(&source).unwrap();
    fs::write(source.join(".env"), "FIXTURE_SETTING=local-test\n").unwrap();
    let key = fixture.home().join(".config/sops/age/keys.txt");
    let root = fixture.home().join("Documents/backups");
    ok(fixture.noxctl(&["studio", "backup", "--dry-run"]));
    assert!(!key.exists() && !root.exists());

    ok(fixture.noxctl(&["studio", "backup"]));
    assert_eq!(
        fs::metadata(&key).unwrap().permissions().mode() & 0o777,
        0o600
    );
    let day = fs::read_dir(root.join("env"))
        .unwrap()
        .next()
        .unwrap()
        .unwrap()
        .path();
    let archive = day.join("files.tar.age");
    let ciphertext = fs::read(&archive).unwrap();
    let decrypted = ok(fixture
        .command("age")
        .args(["-d", "-i"])
        .arg(&key)
        .arg(&archive)
        .output()
        .unwrap());
    assert!(decrypted
        .stdout
        .windows(b"FIXTURE_SETTING=local-test".len())
        .any(|part| part == b"FIXTURE_SETTING=local-test"));
    assert!(!ciphertext
        .windows(b"FIXTURE_SETTING=local-test".len())
        .any(|part| part == b"FIXTURE_SETTING=local-test"));
    ok(fixture.noxctl(&["studio", "backup"]));
    assert_eq!(fs::read(archive).unwrap(), ciphertext);
}
