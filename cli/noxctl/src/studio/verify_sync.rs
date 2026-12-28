use super::*;

const ADAPTERS: [&str; 4] = ["verify", "verify-fast", "verify-affected", "verify-full"];

pub(super) fn run(cx: &Context, report: &mut Report) -> Result {
    let source_dir = cx.dotfiles().join("scripts");
    let mut sources = Vec::new();
    for name in ADAPTERS {
        let path = source_dir.join(name);
        let bytes = fs::read(&path).map_err(|error| {
            if error.kind() == io::ErrorKind::NotFound {
                format!("missing canonical verify adapter {}", path.display())
            } else {
                io_error(&path, error)
            }
        })?;
        sources.push((name, bytes));
    }

    for repo in state::repos(cx)? {
        if matches!(repo.scope, state::Scope::Archived) || repo.path == cx.dotfiles() {
            continue;
        }
        for (name, bytes) in &sources {
            let target = repo.path.join("scripts").join(name);
            cx.write_mode(report, &target, bytes, false, 0o755)?;
        }
    }
    Ok(())
}
