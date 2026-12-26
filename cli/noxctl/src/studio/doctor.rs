use super::*;

pub(super) fn http(url: &str) -> bool {
    exec(Command::new("curl").args(["--noproxy", "*", "-fsS", "--max-time", "2", url]))
        .is_ok_and(|out| out.status.success())
}

pub(super) fn run(cx: &Context, report: &mut Report) -> Result {
    let unit = "verdaccio-local.service";
    if !unit_is_active(unit) {
        if cx.dry {
            report.item(unit, "would-start", Value::Null);
        } else {
            let result = checked(systemctl().args(["start", unit])).map(|_| ());
            report.apply(result);
        }
    }
    let registry = http("http://127.0.0.1:4873/-/ping");
    report.item(
        unit,
        if registry { "healthy" } else { "unreachable" },
        "127.0.0.1:4873",
    );
    if !registry {
        report
            .warnings
            .push("Verdaccio did not respond on port 4873".into());
    }
    for (program, expected) in [
        ("node", Some("v24.")),
        ("pnpm", Some("11.20.0")),
        ("biome", None),
        ("git", None),
        ("just", None),
        ("age", None),
        ("sops", None),
        ("rsync", None),
        ("pg_restore", None),
    ] {
        let bundled = cx.code.join("noxorigin/noxorigin/node_modules/.bin/biome");
        let mut command = if program == "biome" && !command_exists(program) && bundled.is_file() {
            Command::new(bundled)
        } else {
            Command::new(program)
        };
        match checked(command.arg("--version")) {
            Ok(output) => {
                let version = output_text(&output);
                if expected.is_some_and(|pin| {
                    if pin.ends_with('.') {
                        !version.starts_with(pin)
                    } else {
                        version != pin
                    }
                }) {
                    report
                        .warnings
                        .push(format!("{program} version differs from the studio pin"));
                }
                report.item(
                    program,
                    "available",
                    version.lines().next().unwrap_or_default(),
                );
            }
            Err(_) => report.warnings.push(format!("{program} is unavailable")),
        }
    }
    for repo in state::repos(cx)?.into_iter().filter(state::Repo::active) {
        for name in [".wrangler", "tmp"] {
            let path = repo.path.join(name);
            if path.is_dir() && !path.is_symlink() {
                let result = exec(Command::new("du").args(["-sm", "--"]).arg(&path))?;
                if output_text(&result)
                    .split_whitespace()
                    .next()
                    .and_then(|s| s.parse::<u64>().ok())
                    .is_some_and(|size| size >= 1024)
                {
                    report
                        .warnings
                        .push(format!("{} uses at least 1 GiB", path.display()));
                }
            }
        }
    }
    for path in [
        cx.home.join(".local/bin/noxctl"),
        cx.home.join(".local/bin/ngk"),
        cx.config.join("opencode/opencode.json"),
        cx.config.join("git/hooks/commit-msg"),
    ] {
        if path.is_symlink() && !path.exists() {
            report
                .warnings
                .push(format!("broken link: {}", path.display()));
        }
    }
    let disk = checked(Command::new("df").args(["-P", "--"]).arg(&cx.code))?;
    let disk = output_text(&disk);
    let usage = disk
        .lines()
        .nth(1)
        .and_then(|line| line.split_whitespace().nth(4));
    if let Some(usage) = usage {
        report.item("workspace disk", "checked", usage);
        if usage
            .trim_end_matches('%')
            .parse::<u8>()
            .is_ok_and(|n| n >= 90)
        {
            report
                .warnings
                .push(format!("workspace disk is {usage} full"));
        }
    }
    Ok(())
}
