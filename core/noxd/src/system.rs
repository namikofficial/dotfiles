//! Native system actions backed by systemd-logind D-Bus.
//!
//! Used by the daemon `Lock` action and the `session_lock` provider. Power
//! actions consult logind's `Can*` gate first, which already accounts for
//! block inhibitors (sleep/shutdown), and report the blocking inhibitor names
//! in the structured error instead of silently failing.

use std::{
    env, fs, io,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};
use zbus::{
    blocking::{Connection, Proxy},
    zvariant::OwnedObjectPath,
};

const LOGIN1_SERVICE: &str = "org.freedesktop.login1";
const LOGIN1_PATH: &str = "/org/freedesktop/login1";
const LOGIN1_MANAGER: &str = "org.freedesktop.login1.Manager";
const LOGIN1_SESSION: &str = "org.freedesktop.login1.Session";
const LOCK_SCRIPT_RELATIVE_PATH: &str = ".config/hypr/scripts/lock.sh";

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

/// The active logind session resolved for this user, including the real
/// `Id` property read from the Session interface.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SessionIdentity {
    pub path: OwnedObjectPath,
    pub id: String,
}

fn is_graphical_session_type(session_type: &str) -> bool {
    matches!(session_type, "wayland" | "x11")
}

fn read_session_identity(
    connection: &Connection,
    path: &OwnedObjectPath,
) -> io::Result<SessionIdentity> {
    let session = Proxy::new(connection, LOGIN1_SERVICE, path.as_str(), LOGIN1_SESSION)
        .map_err(|error| io::Error::other(error.to_string()))?;
    let id: String = session
        .get_property::<String>("Id")
        .map_err(|error| io::Error::other(format!("cannot read session Id: {error}")))?;
    if id.trim().is_empty() {
        return Err(io::Error::other("logind returned an empty session Id"));
    }
    Ok(SessionIdentity {
        path: path.clone(),
        id,
    })
}

/// Resolve the user's active graphical logind session and read its real
/// `Id` property. Never derive the session id from the object-path suffix.
pub fn active_graphical_session(connection: &Connection) -> io::Result<SessionIdentity> {
    let manager = manager(connection)?;
    let sessions: Vec<(String, u32, String, String, OwnedObjectPath)> = manager
        .call("ListSessions", &())
        .map_err(|error| io::Error::other(format!("cannot list login sessions: {error}")))?;
    let own_uid = unsafe { libc::geteuid() };
    let mut preferred = None;
    let mut fallback = None;
    for (_id, uid, _user, _seat, path) in sessions {
        let Ok(session) = Proxy::new(connection, LOGIN1_SERVICE, path.as_str(), LOGIN1_SESSION)
        else {
            continue;
        };
        let class: String = session
            .get_property::<String>("Class")
            .unwrap_or_default();
        if class != "user" {
            continue;
        }
        let session_type: String = session
            .get_property::<String>("Type")
            .unwrap_or_default();
        if !is_graphical_session_type(&session_type) {
            continue;
        }
        let active: bool = session.get_property::<bool>("Active").unwrap_or(false);
        let state: String = session
            .get_property::<String>("State")
            .unwrap_or_default();
        if !(active || state == "active") {
            continue;
        }
        drop(session);
        if uid == own_uid {
            if preferred.is_none() {
                preferred = Some(path);
            }
        } else if fallback.is_none() {
            fallback = Some(path);
        }
    }
    let path = preferred
        .or(fallback)
        .ok_or_else(|| io::Error::other("no active graphical login session"))?;
    read_session_identity(connection, &path)
}

fn canonical_lock_script() -> Option<PathBuf> {
    let home = env::var_os("HOME")?;
    let path = PathBuf::from(home).join(LOCK_SCRIPT_RELATIVE_PATH);
    let metadata = fs::metadata(&path).ok()?;
    if !metadata.is_file() || metadata.permissions().mode() & 0o111 == 0 {
        return None;
    }
    Some(path)
}

fn spawn_lock_script(path: &Path) -> io::Result<()> {
    let mut child = Command::new(path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()?;
    // Reap the child in the background: lock.sh may stay alive for the whole
    // lockscreen lifetime, and the daemon request must return immediately.
    std::thread::spawn(move || {
        let _ = child.wait();
    });
    Ok(())
}

/// Lock the session. The canonical workstation lock entry point
/// (`~/.config/hypr/scripts/lock.sh`) opens the native NoxFlow PAM lockscreen,
/// while logind's Session.Lock/LockSession updates `LockedHint` and notifies
/// listeners using the explicitly resolved active graphical session.
pub fn lock_session() -> Result<(), SystemError> {
    let logind_result = lock_session_logind();
    let script_result = canonical_lock_script().map(|script| {
        spawn_lock_script(&script)
            .map_err(|error| format!("lock script {} failed: {error}", script.display()))
    });
    match (logind_result, script_result) {
        (Ok(()), None) | (Ok(()), Some(Ok(()))) => Ok(()),
        (Ok(()), Some(Err(error))) => Err(SystemError::Io(error)),
        (Err(_), Some(Ok(()))) => Ok(()),
        (Err(error), None) => Err(error),
        (Err(error), Some(Err(script_error))) => {
            Err(SystemError::Io(format!("{}; {script_error}", error.message())))
        }
    }
}

fn lock_session_logind() -> Result<(), SystemError> {
    let connection = Connection::system()
        .map_err(|error| SystemError::Io(format!("logind unavailable: {error}")))?;
    let session = active_graphical_session(&connection)
        .map_err(|error| SystemError::Io(error.to_string()))?;
    let proxy = Proxy::new(
        &connection,
        LOGIN1_SERVICE,
        session.path.as_str(),
        LOGIN1_SESSION,
    )
    .map_err(|error| SystemError::Io(error.to_string()))?;
    let locked: zbus::Result<()> = proxy.call("Lock", &());
    if let Err(error) = locked {
        // Fallback for logind versions whose Session.Lock requires policy
        // privileges: LockSession is the documented public entry point.
        let manager = manager(&connection).map_err(|e| SystemError::Io(e.to_string()))?;
        let fallback_result: zbus::Result<()> =
            manager.call("LockSession", &(session.id.as_str(),));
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
