use super::*;
use clap::ValueEnum;

#[derive(Clone, Debug, ValueEnum)]
pub(super) enum Component {
    Hooks,
    Timers,
    Verdaccio,
    Bin,
    All,
}

pub(super) fn run(cx: &Context, report: &mut Report, component: Component) -> Result {
    if matches!(component, Component::Hooks | Component::All) {
        let result = hooks::manage(cx, report, hooks::Action::Status, true);
        report.apply(result);
    }
    if matches!(component, Component::Timers | Component::All) {
        let result = timers::rollback(cx, report);
        report.apply(result);
    }
    if matches!(component, Component::Verdaccio | Component::All) {
        let result = timers::remove(cx, report, &["verdaccio-local.service"]);
        report.apply(result);
    }
    if matches!(component, Component::Bin | Component::All) {
        let link = cx.home.join(".local/bin/noxctl");
        if fs::read_link(&link).ok().as_ref() == Some(&cx.dotfiles().join("target/release/noxctl"))
        {
            if !cx.dry {
                fs::remove_file(&link).map_err(|e| io_error(&link, e))?;
            }
            report.item(
                link.to_string_lossy(),
                if cx.dry { "would-remove" } else { "removed" },
                Value::Null,
            );
        }
    }
    Ok(())
}
