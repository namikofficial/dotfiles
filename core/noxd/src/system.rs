//! Native system actions backed by systemd-logind D-Bus.
//!
//! Used by the daemon `Lock` action and the `session_lock` provider. Power
//! actions consult logind's `Can*` gate first, which already accounts for
//! block inhibitors (sleep/shutdown), and report the blocking inhibitor names
//! in the structured error instead of silently failing.

use std::io;
use zbus::{
    blocking::{Connection, Proxy},
    zvariant::OwnedObjectPath,
};

const LOGIN1_SERVICE: &str = "org.freedesktop.login1";
const LOGIN1_PATH: &str = "/org/freedesktop/login1";
const LOGIN1_MANAGER: &str = "org.freedesktop.login1.Manager";
const LOGIN1_SESSION: &str = "org.freedesktop.login1.Session";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PowerAction {
    Suspend,
    Reboot,
    PowerOff,
}

impl PowerAction {
    pub fn can_method(self) -> &'static str {
        match self {
            Self::Suspend => "CanSuspend",
            Self::Reboot => "CanReboot",
            Self::PowerOff => "CanPowerOff",
        }
    }

    pub fn method(self) -> &'static str {
        match self {
            Self::Suspend => "Suspend",
            Self::Reboot => "Reboot",
            Self::PowerOff => "PowerOff",
        }
    }

    /// logind inhibitor `what` tokens that block this action.
    pub fn what(self) -> &'static str {
        match self {
            Self::Suspend => "sleep",
            Self::Reboot | Self::PowerOff => "shutdown",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Suspend => "suspend",
            Self::Reboot => "reboot",
            Self::PowerOff => "power off",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SystemError {
    Inhibited(String),
    Unsupported(String),
    Io(String),
}

impl SystemError {
    pub fn message(&self) -> String {
        match self {
            Self::Inhibited(message) | Self::Unsupported(message) | Self::Io(message) => {
                message.clone()
            }
        }
    }

    pub fn is_inhibited(&self) -> bool {
        matches!(self, Self::Inhibited(_))
    }
}

impl std::fmt::Display for SystemError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message())
    }
}

impl std::error::Error for SystemError {}

fn manager(connection: &Connection) -> io::Result<Proxy<'_>> {
    Proxy::new(connection, LOGIN1_SERVICE, LOGIN1_PATH, LOGIN1_MANAGER)
        .map_err(|error| io::Error::other(error.to_string()))
}

/// Resolve the graphical session for this process (or "auto" for the caller's
/// current session). Returns the logind session object path.
pub fn current_session_path(connection: &Connection) -> io::Result<OwnedObjectPath> {
    let manager = manager(connection)?;
    if let Ok(path) = manager.call("GetSession", &("auto",)).map(|path: OwnedObjectPath| path) {
        return Ok(path);
    }
    let path: OwnedObjectPath = manager
        .call("GetSessionByPID", &(std::process::id(),))
        .map_err(|error| io::Error::other(format!("cannot resolve login session: {error}")))?;
    Ok(path)
}

/// Lock the current session through logind. This drives the compositor lock
/// which surfaces the native NoxFlow PAM lockscreen.
pub fn lock_session() -> Result<(), SystemError> {
    let connection = Connection::system()
        .map_err(|error| SystemError::Io(format!("logind unavailable: {error}")))?;
    let path = current_session_path(&connection)
        .map_err(|error| SystemError::Io(error.to_string()))?;
    let session = Proxy::new(
        &connection,
        LOGIN1_SERVICE,
        path.as_str(),
        LOGIN1_SESSION,
    )
    .map_err(|error| SystemError::Io(error.to_string()))?;
    let locked: zbus::Result<()> = session.call("Lock", &());
    if let Err(error) = locked {
        // Fallback for logind versions whose Session.Lock requires policy
        // privileges: LockSession is the documented public entry point.
        let manager = manager(&connection).map_err(|e| SystemError::Io(e.to_string()))?;
        let session_id = path
            .as_str()
            .rsplit('/')
            .next()
            .unwrap_or("auto")
            .strip_prefix('_')
            .unwrap_or("auto");
        let session_id = u32::from_str_radix(session_id, 16)
            .map(|id| id.to_string())
            .unwrap_or_else(|_| "auto".into());
        let fallback_result: zbus::Result<()> =
            manager.call("LockSession", &(session_id.as_str(),));
        fallback_result.map_err(|fallback| {
            SystemError::Io(format!("session lock failed: {error}; fallback: {fallback}"))
        })?;
    }
    Ok(())
}

type InhibitorTuple = (String, String, String, String, u32, u32);

fn inhibitor_blocks(inhibitor: &InhibitorTuple, action: PowerAction) -> bool {
    let (what, _who, _why, mode, _uid, _pid) = inhibitor;
    mode == "block" && what.split(':').any(|token| token == action.what())
}

fn inhibitor_summary(inhibitors: &[InhibitorTuple], action: PowerAction) -> Vec<String> {
    inhibitors
        .iter()
        .filter(|inhibitor| inhibitor_blocks(inhibitor, action))
        .map(|(what, who, why, _mode, _uid, pid)| {
            if why.trim().is_empty() {
                format!("{who} ({what}, pid {pid})")
            } else {
                format!("{who}: {why} ({what}, pid {pid})")
            }
        })
        .collect()
}

/// Interpret a logind `Can*` reply. `inhibited` is a distinct answer from
/// `no`; we surface the active block inhibitors so the shell can explain why.
pub fn interpret_can_reply(
    can: &str,
    blockers: &[String],
    action: PowerAction,
) -> Result<(), SystemError> {
    match can {
        "yes" => Ok(()),
        "inhibited" => {
            if blockers.is_empty() {
                Err(SystemError::Inhibited(format!(
                    "{} is blocked by an active logind inhibitor",
                    action.label()
                )))
            } else {
                Err(SystemError::Inhibited(format!(
                    "{} is blocked by: {}",
                    action.label(),
                    blockers.join("; ")
                )))
            }
        }
        "challenge" => Err(SystemError::Unsupported(format!(
            "{} requires interactive authentication",
            action.label()
        ))),
        "no" => Err(SystemError::Unsupported(format!(
            "{} is disabled by system policy",
            action.label()
        ))),
        "na" => Err(SystemError::Unsupported(format!(
            "{} is not supported on this system",
            action.label()
        ))),
        other => Err(SystemError::Unsupported(format!(
            "{} is unavailable: {other}",
            action.label()
        ))),
    }
}

fn check_inhibitors(manager: &Proxy<'_>, action: PowerAction) -> Vec<String> {
    let inhibitors: Vec<InhibitorTuple> = match manager.call("ListInhibitors", &()) {
        Ok(inhibitors) => inhibitors,
        Err(_) => return Vec::new(),
    };
    inhibitor_summary(&inhibitors, action)
}

pub fn perform_power_action(action: PowerAction) -> Result<(), SystemError> {
    let connection = Connection::system()
        .map_err(|error| SystemError::Io(format!("logind unavailable: {error}")))?;
    let manager = manager(&connection).map_err(|error| SystemError::Io(error.to_string()))?;
    let can: String = manager
        .call(action.can_method(), &())
        .map_err(|error| SystemError::Io(format!("logind {} failed: {error}", action.can_method())))?;
    let blockers = if can == "inhibited" {
        check_inhibitors(&manager, action)
    } else {
        Vec::new()
    };
    interpret_can_reply(&can, &blockers, action)?;
    // `false` = non-interactive; logind applies policy and returns an error
    // rather than prompting from a daemon process.
    let result: zbus::Result<()> = manager.call(action.method(), &(false,));
    result.map_err(|error| SystemError::Io(format!("{} failed: {error}", action.label())))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn inhib(what: &str, who: &str, mode: &str) -> InhibitorTuple {
        (
            what.into(),
            who.into(),
            "test reason".into(),
            mode.into(),
            1000,
            42,
        )
    }

    #[test]
    fn blocking_inhibitors_are_filtered_by_action_and_mode() {
        let inhibitors = vec![
            inhib("sleep", "omp", "block"),
            inhib("shutdown", "updater", "block"),
            inhib("sleep:idle", "hypridle", "delay"),
        ];
        assert_eq!(
            inhibitor_summary(&inhibitors, PowerAction::Suspend),
            vec!["omp: test reason (sleep, pid 42)".to_owned()]
        );
        assert_eq!(
            inhibitor_summary(&inhibitors, PowerAction::Reboot),
            vec!["updater: test reason (shutdown, pid 42)".to_owned()]
        );
    }

    #[test]
    fn can_reply_is_interpreted_without_shelling_out() {
        assert!(interpret_can_reply("yes", &[], PowerAction::Suspend).is_ok());
        let err = interpret_can_reply("inhibited", &["omp: agent".into()], PowerAction::Suspend)
            .unwrap_err();
        assert!(err.is_inhibited());
        assert!(err.message().contains("omp: agent"));
        assert!(interpret_can_reply("challenge", &[], PowerAction::Reboot).is_err());
        assert!(interpret_can_reply("na", &[], PowerAction::PowerOff).is_err());
        assert!(interpret_can_reply("no", &[], PowerAction::PowerOff).is_err());
    }
}
