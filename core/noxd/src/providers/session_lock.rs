//! Native session-lock and media-aware idle inhibitor provider.
//!
//! Lock state comes from systemd-logind's Session `LockedHint` property and
//! its Lock/Unlock signals. While the session is locked and media is playing
//! we hold a logind `idle` block inhibitor (the same guarantee the lockscreen
//! previously obtained by spawning `systemd-inhibit`).

use crate::{system, EventBus, ProviderEvent};
use noxflow_ipc::{ProviderState, ProviderStatus};
use serde_json::{json, Value};
use std::{
    collections::BTreeMap,
    io,
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc,
    },
    thread,
    time::Duration,
};
use zbus::{
    blocking::{Connection, MessageIterator, Proxy},
    zvariant::OwnedFd,
    MatchRule,
};

pub const PROVIDER: &str = "session_lock";
const LOGIN1_SERVICE: &str = "org.freedesktop.login1";
const LOGIN1_PATH: &str = "/org/freedesktop/login1";
const LOGIN1_MANAGER: &str = "org.freedesktop.login1.Manager";
const LOGIN1_SESSION: &str = "org.freedesktop.login1.Session";

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SessionLockState {
    pub locked: bool,
    pub active: bool,
    pub idle_hint: bool,
    pub state: String,
    pub session_id: String,
    pub media_playing: bool,
    pub inhibitor_active: bool,
    pub inhibitor_error: Option<String>,
}

impl SessionLockState {
    pub fn snapshot(&self, status: ProviderStatus) -> ProviderState {
        let mut data = BTreeMap::from([
            ("locked".into(), json!(self.locked)),
            ("session_locked".into(), json!(self.locked)),
            ("lock_active".into(), json!(self.locked)),
            ("session_lock_active".into(), json!(self.locked)),
            ("privacy_redacted".into(), json!(self.locked)),
            ("active".into(), json!(self.active)),
            ("idle_hint".into(), json!(self.idle_hint)),
            ("state".into(), json!(self.state)),
            ("session_id".into(), json!(self.session_id)),
            ("media_playing".into(), json!(self.media_playing)),
            ("inhibited".into(), json!(self.inhibitor_active)),
            ("inhibitor_active".into(), json!(self.inhibitor_active)),
            ("inhibitor_held".into(), json!(self.inhibitor_active)),
            (
                "inhibit_reason".into(),
                json!(if self.inhibitor_active {
                    "media_playback_while_locked"
                } else {
                    ""
                }),
            ),
        ]);
        if let Some(error) = &self.inhibitor_error {
            data.insert("inhibitor_error".into(), json!(error));
        }
        ProviderState {
            provider: PROVIDER.into(),
            status,
            data,
        }
    }
}

#[derive(Debug, Clone)]
struct SessionLockEvent {
    event_type: String,
    data: BTreeMap<String, Value>,
    snapshot: ProviderState,
}
impl ProviderEvent for SessionLockEvent {
    fn provider(&self) -> &str {
        PROVIDER
    }
    fn event_type(&self) -> &str {
        &self.event_type
    }
    fn data(&self) -> BTreeMap<String, Value> {
        self.data.clone()
    }
    fn snapshot(&self) -> ProviderState {
        self.snapshot.clone()
    }
}

#[derive(Debug, Clone)]
pub enum CommandRequest {
    Refresh,
}

#[derive(Clone)]
pub struct Control {
    sender: mpsc::Sender<CommandRequest>,
}

impl Control {
    pub fn refresh(&self) -> io::Result<()> {
        self.sender
            .send(CommandRequest::Refresh)
            .map_err(|_| io::Error::new(io::ErrorKind::BrokenPipe, "session_lock provider stopped"))
    }
}

pub fn start(bus: EventBus, stop: Arc<AtomicBool>) -> (thread::JoinHandle<()>, Control) {
    let (sender, receiver) = mpsc::channel();
    let control = Control { sender };
    let thread = thread::spawn(move || run(bus, stop, receiver));
    (thread, control)
}

fn run(
    bus: EventBus,
    stop: Arc<AtomicBool>,
    receiver: mpsc::Receiver<CommandRequest>,
) {
    let (wake_tx, wake_rx) = mpsc::channel();
    let signal_rx = subscribe_signals();
    // Media playback changes are event-driven too; subscribe to the media
    // provider and wake the lock/inhibitor reconciler on each update.
    if let Ok(media) = bus.subscribe(vec!["media".into()], vec![]) {
        let tx = wake_tx.clone();
        thread::spawn(move || {
            let _ = media.acknowledgement.clone();
            while media.recv().is_ok() {
                if tx.send(()).is_err() {
                    break;
                }
            }
        });
    }
    let mut connection: Option<Connection> = None;
    let mut inhibitor: Option<OwnedFd> = None;
    let mut previous: Option<SessionLockState> = None;
    let mut unavailable = false;
    let mut first = true;
    while !stop.load(Ordering::Relaxed) {
        let mut refresh = first;
        first = false;
        while receiver.try_recv().is_ok() {
            refresh = true;
        }
        if signal_rx
            .as_ref()
            .map(|rx| rx.try_recv().is_ok())
            .unwrap_or(false)
            || wake_rx.try_recv().is_ok()
        {
            while wake_rx.try_recv().is_ok() {}
            refresh = true;
        }
        if refresh {
            let conn = match connection.clone() {
                Some(conn) => conn,
                None => match Connection::system() {
                    Ok(conn) => {
                        connection = Some(conn.clone());
                        conn
                    }
                    Err(_) => {
                        if !unavailable {
                            let state = SessionLockState::default();
                            let _ = bus
                                .update_snapshot(state.snapshot(ProviderStatus::Unavailable));
                            unavailable = true;
                        }
                        thread::sleep(Duration::from_millis(500));
                        continue;
                    }
                },
            };
            let media_playing = media_playing(&bus);
            let result = read_state(&conn, media_playing);
            match result {
                Ok(mut state) => {
                    let should_inhibit = state.locked && state.media_playing;
                    if should_inhibit && inhibitor.is_none() {
                        match acquire_inhibitor(&conn) {
                            Ok(fd) => {
                                inhibitor = Some(fd);
                                state.inhibitor_active = true;
                            }
                            Err(error) => {
                                state.inhibitor_active = false;
                                state.inhibitor_error = Some(error.to_string());
                            }
                        }
                    } else if !should_inhibit && inhibitor.is_some() {
                        inhibitor.take();
                    }
                    state.inhibitor_active = inhibitor.is_some();
                    let status = ProviderStatus::Available;
                    let snapshot = state.snapshot(status);
                    if previous.as_ref() != Some(&state) {
                        let event_type = match &previous {
                            Some(old) if old.locked != state.locked => "lock_changed",
                            Some(old) if old.inhibitor_active != state.inhibitor_active => {
                                "inhibitor_changed"
                            }
                            _ => "state_changed",
                        };
                        let _ = bus.publish(SessionLockEvent {
                            event_type: event_type.into(),
                            data: snapshot.data.clone(),
                            snapshot,
                        });
                    } else {
                        let _ = bus.update_snapshot(snapshot);
                    }
                    previous = Some(state);
                    unavailable = false;
                }
                Err(_) => {
                    drop(inhibitor.take());
                    if !unavailable {
                        let state = SessionLockState::default();
                        let _ = bus.update_snapshot(
                            state.snapshot(ProviderStatus::Unavailable),
                        );
                        unavailable = true;
                    }
                }
            }
        }
        match wake_rx.recv_timeout(Duration::from_millis(250)) {
            Ok(()) => {
                while wake_rx.try_recv().is_ok() {}
            }
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => {
                thread::sleep(Duration::from_millis(250))
            }
        }
    }
}

fn subscribe_signals() -> Option<mpsc::Receiver<()>> {
    let (tx, rx) = mpsc::channel();
    let rule = MatchRule::builder()
        .msg_type(zbus::message::Type::Signal)
        .sender(LOGIN1_SERVICE)
        .ok()?
        .path_namespace("/org/freedesktop/login1/session")
        .ok()?
        .build();
    thread::spawn(move || {
        let Ok(connection) = Connection::system() else {
            return;
        };
        let Ok(mut messages) = MessageIterator::for_match_rule(rule, &connection, Some(64)) else {
            return;
        };
        while messages.next().is_some() {
            if tx.send(()).is_err() {
                break;
            }
        }
    });
    Some(rx)
}

fn media_playing(bus: &EventBus) -> bool {
    let snapshots = bus.snapshot_shared();
    let Some(media) = snapshots.get("media") else {
        return false;
    };
    media
        .data
        .get("active")
        .and_then(|active| active.get("playback_status"))
        .and_then(Value::as_str)
        .map(|status| status == "Playing")
        .unwrap_or(false)
}

fn read_state(connection: &Connection, media_playing: bool) -> io::Result<SessionLockState> {
    let session = system::current_session_path(connection)
        .map_err(|error| io::Error::other(error.to_string()))?;
    let proxy = Proxy::new(
        connection,
        LOGIN1_SERVICE,
        session.as_str(),
        LOGIN1_SESSION,
    )
    .map_err(|error| io::Error::other(error.to_string()))?;
    let locked = proxy.get_property::<bool>("LockedHint").unwrap_or(false);
    let active = proxy.get_property::<bool>("Active").unwrap_or(false);
    let idle_hint = proxy.get_property::<bool>("IdleHint").unwrap_or(false);
    let state = proxy.get_property::<String>("State").unwrap_or_default();
    let session_id = session
        .as_str()
        .rsplit('/')
        .next()
        .unwrap_or("")
        .trim_start_matches('_')
        .to_owned();
    let session_id = u32::from_str_radix(&session_id, 16)
        .map(|id| id.to_string())
        .unwrap_or(session_id);
    Ok(SessionLockState {
        locked,
        active,
        idle_hint,
        state,
        session_id,
        media_playing,
        inhibitor_active: false,
        inhibitor_error: None,
    })
}

fn acquire_inhibitor(connection: &Connection) -> zbus::Result<OwnedFd> {
    let manager = Proxy::new(
        connection,
        LOGIN1_SERVICE,
        LOGIN1_PATH,
        LOGIN1_MANAGER,
    )?;
    manager.call(
        "Inhibit",
        &(
            "idle",
            "noxd",
            "Media playback while the session is locked",
            "block",
        ),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_exposes_lock_and_inhibitor_fields() {
        let state = SessionLockState {
            locked: true,
            active: true,
            idle_hint: false,
            state: "active".into(),
            session_id: "2".into(),
            media_playing: true,
            inhibitor_active: true,
            inhibitor_error: None,
        };
        let snapshot = state.snapshot(ProviderStatus::Available);
        assert_eq!(snapshot.data["locked"], json!(true));
        assert_eq!(snapshot.data["session_locked"], json!(true));
        assert_eq!(snapshot.data["privacy_redacted"], json!(true));
        assert_eq!(snapshot.data["media_playing"], json!(true));
        assert_eq!(snapshot.data["inhibitor_active"], json!(true));
        assert_eq!(
            snapshot.data["inhibit_reason"],
            json!("media_playback_while_locked")
        );
    }

    #[test]
    fn unlocked_session_is_not_redacted() {
        let state = SessionLockState::default();
        let snapshot = state.snapshot(ProviderStatus::Available);
        assert_eq!(snapshot.data["locked"], json!(false));
        assert_eq!(snapshot.data["privacy_redacted"], json!(false));
        assert_eq!(snapshot.data["inhibitor_active"], json!(false));
    }
}
