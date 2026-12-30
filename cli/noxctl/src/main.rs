use clap::{CommandFactory, Parser, Subcommand, ValueEnum};
use clap_complete::{
    generate,
    shells::{Bash, Fish, Zsh},
};
use noxflow_config::{display_config, resolve_config_dir, ConfigLoader};
use noxflow_diagnostics::{install_panic_hook, sanitize};
use noxflow_ipc::{
    Action, AudioTarget, ErrorCode, Request, RequestEnvelope, Response, ResponseEnvelope, State,
    PROTOCOL_VERSION,
};
use serde_json::{json, Value};
use std::{
    env, fs,
    io::{self, BufRead, BufReader, Read, Write},
    net::Shutdown,
    os::unix::net::UnixStream,
    path::PathBuf,
    process::{Command, Stdio},
    time::Duration,
};

mod doctor;
mod settings;
mod studio;
mod theme;
mod tools;
mod work;

const JOURNALCTL: &str = "/usr/bin/journalctl";
const DEFAULT_TIMEOUT_MS: u64 = 2_000;

#[derive(Parser, Debug)]
#[command(
    name = "noxctl",
    version,
    about = "Control the NoxFlow desktop daemon",
    arg_required_else_help = true
)]
struct Cli {
    #[arg(long, global = true, help = "Emit machine-readable JSON")]
    json: bool,
    #[arg(
        long,
        global = true,
        value_name = "PATH",
        help = "Override the NoxFlow IPC socket"
    )]
    socket: Option<PathBuf>,
    #[arg(
        long,
        global = true,
        default_value_t = DEFAULT_TIMEOUT_MS,
        value_name = "MILLISECONDS",
        help = "IPC timeout"
    )]
    timeout_ms: u64,
    #[command(subcommand)]
    command: CommandGroup,
}

#[derive(Subcommand, Debug)]
enum CommandGroup {
    /// Manage the NoxOrigin studio workstation.
    #[command(alias = "s")]
    Studio(studio::StudioArgs),
    /// Toggle the Settings panel, or read/update strongly-typed runtime settings.
    Settings {
        #[command(subcommand)]
        command: Option<settings::SettingsCommand>,
    },
    /// Subscribe to live noxd events.
    Watch(tools::WatchArgs),
    /// Query the configured local AI endpoint.
    Ai {
        #[command(subcommand)]
        command: tools::AiCommand,
    },
    /// Open a four-window tmux project cockpit (nvim, agent, dev, git).
    Work(work::WorkArgs),
    /// Control the Nox Browser Bridge daemon.
    Bridge {
        #[command(subcommand)]
        command: Option<tools::BridgeCommand>,
    },
    /// Capture a workstation status snapshot.
    Snapshot {
        #[arg(long, value_name = "LABEL")]
        label: Option<String>,
    },
    /// Print a compact workstation briefing.
    Brief,
    /// Drive the Matugen palette and theme-sync pipeline.
    Theme {
        #[command(subcommand)]
        command: theme::ThemeCommand,
    },
    /// Apply the Hyprland demo workspace preset.
    Demo,
    /// Direct panel aliases for the common keyboard-first shell actions.
    Launcher,
    Dashboard,
    Capture,
    Control,
    QuickSettings,
    Notifications,
    Calendar,
    MediaPanel,
    Close,
    Status {
        provider: Option<String>,
    },
    Provider {
        #[command(subcommand)]
        command: ProviderCommand,
    },
    Audio {
        #[command(subcommand)]
        command: AudioCommand,
    },
    Brightness {
        #[command(subcommand)]
        command: BrightnessCommand,
    },
    Power {
        #[command(subcommand)]
        command: PowerCommand,
    },
    Network {
        #[command(subcommand)]
        command: NetworkCommand,
    },
    Bluetooth {
        #[command(subcommand)]
        command: BluetoothCommand,
    },
    Media {
        #[command(subcommand)]
        command: MediaCommand,
    },
    Panel {
        #[command(subcommand)]
        command: PanelCommand,
    },
    Shell {
        #[command(subcommand)]
        command: ShellCommand,
    },
    Profile {
        #[command(subcommand)]
        command: ProfileCommand,
    },
    Config {
        #[arg(long)]
        profile: Option<String>,
    },
    Logs {
        #[arg(long)]
        follow: bool,
        #[arg(long)]
        provider: Option<String>,
    },
    Doctor {
        #[arg(long, help = "Run live dependency and integration checks")]
        full: bool,
        #[arg(long, help = "Benchmark startup, RSS, wakeups and GPU power state")]
        perf: bool,
        #[arg(long, help = "Apply safe repair actions before checking")]
        fix: bool,
    },
    Completions {
        shell: CompletionShell,
    },
}

#[derive(Subcommand, Debug)]
enum ProviderCommand {
    List,
    Status { provider: String },
}

#[derive(Subcommand, Debug)]
enum AudioCommand {
    Status,
    Volume {
        #[arg(allow_hyphen_values = true)]
        value: String,
    },
    Mute {
        #[command(subcommand)]
        command: ToggleCommand,
    },
    Mic {
        #[command(subcommand)]
        command: ToggleCommand,
    },
    Default {
        target: AudioTargetArg,
        selector: String,
    },
}
#[derive(Subcommand, Debug)]
enum ToggleCommand {
    Toggle,
}
#[derive(Subcommand, Debug)]
enum BrightnessCommand {
    Status,
    Set {
        percentage: u8,
    },
    Adjust {
        #[arg(allow_hyphen_values = true)]
        delta: i16,
    },
}
#[derive(Subcommand, Debug)]
enum PowerCommand {
    Status,
    /// Lock the current session.
    Lock,
    /// Suspend the machine.
    Suspend,
    /// Reboot the machine.
    Reboot,
    /// Power off the machine.
    #[command(alias = "poweroff", alias = "shutdown", alias = "off")]
    PowerOff,
    Profile {
        #[command(subcommand)]
        command: PowerProfileCommand,
    },
}
#[derive(Subcommand, Debug)]
enum PowerProfileCommand {
    List,
    Set { profile: String },
}
#[derive(Subcommand, Debug)]
enum NetworkCommand {
    Status,
    Wifi {
        action: WifiAction,
    },
    Connect {
        ssid: String,
        #[arg(long, default_value = "")]
        passphrase: String,
    },
    Forget {
        ssid: String,
    },
    Disconnect,
    Refresh,
    Vpn {
        action: WifiAction,
        uuid: String,
    },
}
#[derive(ValueEnum, Clone, Debug)]
enum WifiAction {
    Enable,
    Disable,
}
#[derive(Subcommand, Debug)]
enum BluetoothCommand {
    Status,
    Power {
        action: BluetoothPower,
    },
    Discover {
        action: DiscoverAction,
    },
    Pair {
        address: String,
    },
    Connect {
        address: String,
    },
    Disconnect {
        address: String,
    },
    /// Answer the active pairing request shown in the shell/event stream.
    PairingResponse {
        request_id: String,
        #[arg(long, help = "Accept the pairing request")]
        accept: bool,
        #[arg(long, help = "Reject the pairing request")]
        reject: bool,
        #[arg(long, help = "Passkey or PIN when the device asks for one")]
        passkey: Option<String>,
    },
    /// Cancel an active pairing request.
    CancelPairing {
        request_id: String,
    },
    Trust {
        address: String,
    },
    Untrust {
        address: String,
    },
}
#[derive(ValueEnum, Clone, Debug)]
enum BluetoothPower {
    On,
    Off,
}
#[derive(ValueEnum, Clone, Debug)]
enum DiscoverAction {
    Start,
    Stop,
}
#[derive(Subcommand, Debug)]
enum MediaCommand {
    /// Open or close the shell media surface.
    Panel,
    Status,
    Play,
    Pause,
    PlayPause,
    Previous,
    Next,
    Seek {
        seconds: f64,
    },
    Player {
        #[command(subcommand)]
        command: PlayerCommand,
    },
}
#[derive(Subcommand, Debug)]
enum PlayerCommand {
    List,
    Select { player: String },
}
#[derive(Subcommand, Debug)]
enum ShellCommand {
    Status,
    Use {
        shell: ShellName,
    },
    Restart,
    Reload,
    Toggle {
        target: ShellTarget,
    },
    Island {
        #[command(subcommand)]
        command: IslandCommand,
    },
}
#[derive(Subcommand, Debug)]
enum IslandCommand {
    Volume { value: u8 },
    Mute { state: IslandMuteState },
    Mic { state: IslandMuteState },
    Brightness { percentage: u8 },
}
#[derive(ValueEnum, Clone, Debug)]
enum IslandMuteState {
    Muted,
    Unmuted,
}
#[derive(ValueEnum, Clone, Debug)]
enum ShellName {
    Noxflow,
}
#[derive(ValueEnum, Clone, Debug)]
enum ShellTarget {
    ControlCenter,
    Panel,
    Notifications,
}
#[derive(Subcommand, Debug)]
enum PanelCommand {
    List,
    Toggle { surface: Surface },
}
#[derive(ValueEnum, Clone, Copy, Debug, PartialEq, Eq)]
enum Surface {
    Launcher,
    Dashboard,
    Capture,
    #[value(alias = "quick-settings", alias = "quick", alias = "control-center")]
    Control,
    #[value(alias = "notification-center")]
    Notifications,
    Calendar,
    #[value(alias = "media-panel")]
    Media,
    #[value(alias = "overview")]
    Atlas,
    #[value(alias = "radial-wheel")]
    Radial,
    Settings,
    System,
    #[value(alias = "do-not-disturb")]
    Dnd,
    Clipboard,
    Sync,
    Wallpaper,
    Flow,
    Lock,
    #[value(alias = "ai")]
    AiBridge,
    #[value(alias = "power-menu")]
    Power,
    #[value(alias = "scratchpad-note")]
    Scratchpad,
    #[value(alias = "window-overview")]
    WorkspaceOverview,
    #[value(alias = "keybinds")]
    AtlasHud,
}
struct SurfaceSpec {
    surface: Surface,
    name: &'static str,
    aliases: &'static [&'static str],
    toggle: &'static str,
}
const SURFACES: &[SurfaceSpec] = &[
    SurfaceSpec {
        surface: Surface::Launcher,
        name: "launcher",
        aliases: &[],
        toggle: "toggleLauncher",
    },
    SurfaceSpec {
        surface: Surface::Dashboard,
        name: "dashboard",
        aliases: &[],
        toggle: "toggleDashboard",
    },
    SurfaceSpec {
        surface: Surface::Capture,
        name: "capture",
        aliases: &[],
        toggle: "toggleCapture",
    },
    SurfaceSpec {
        surface: Surface::Control,
        name: "control",
        aliases: &["quick-settings", "quick", "control-center"],
        toggle: "toggleControl",
    },
    SurfaceSpec {
        surface: Surface::Notifications,
        name: "notifications",
        aliases: &["notification-center"],
        toggle: "toggleNotifications",
    },
    SurfaceSpec {
        surface: Surface::Calendar,
        name: "calendar",
        aliases: &[],
        toggle: "toggleCalendar",
    },
    SurfaceSpec {
        surface: Surface::Media,
        name: "media",
        aliases: &["media-panel"],
        toggle: "toggleMediaPanelFromIpc",
    },
    SurfaceSpec {
        surface: Surface::Atlas,
        name: "atlas",
        aliases: &["overview"],
        toggle: "toggleAtlas",
    },
    SurfaceSpec {
        surface: Surface::Radial,
        name: "radial",
        aliases: &["radial-wheel"],
        toggle: "toggleRadialWheel",
    },
    SurfaceSpec {
        surface: Surface::Settings,
        name: "settings",
        aliases: &[],
        toggle: "toggleSettings",
    },
    SurfaceSpec {
        surface: Surface::System,
        name: "system",
        aliases: &[],
        toggle: "toggleDashboard",
    },
    SurfaceSpec {
        surface: Surface::Dnd,
        name: "dnd",
        aliases: &["do-not-disturb"],
        toggle: "toggleDnd",
    },
    SurfaceSpec {
        surface: Surface::Clipboard,
        name: "clipboard",
        aliases: &[],
        toggle: "toggleClipboardPanel",
    },
    SurfaceSpec {
        surface: Surface::Sync,
        name: "sync",
        aliases: &[],
        toggle: "toggleSyncPanel",
    },
    SurfaceSpec {
        surface: Surface::Wallpaper,
        name: "wallpaper",
        aliases: &[],
        toggle: "toggleWallpaperCarousel",
    },
    SurfaceSpec {
        surface: Surface::Flow,
        name: "flow",
        aliases: &[],
        toggle: "toggleFlow",
    },
    SurfaceSpec {
        surface: Surface::Lock,
        name: "lock",
        aliases: &[],
        toggle: "toggleLockScreen",
    },
    SurfaceSpec {
        surface: Surface::AiBridge,
        name: "ai-bridge",
        aliases: &["ai"],
        toggle: "toggleAiBridgePanel",
    },
    SurfaceSpec {
        surface: Surface::Power,
        name: "power",
        aliases: &["power-menu"],
        toggle: "togglePowerOverlay",
    },
    SurfaceSpec {
        surface: Surface::Scratchpad,
        name: "scratchpad",
        aliases: &["scratchpad-note"],
        toggle: "toggleScratchpadNote",
    },
    SurfaceSpec {
        surface: Surface::WorkspaceOverview,
        name: "workspace-overview",
        aliases: &["window-overview"],
        toggle: "toggleWorkspaceOverview",
    },
    SurfaceSpec {
        surface: Surface::AtlasHud,
        name: "atlas-hud",
        aliases: &["keybinds"],
        toggle: "toggleAtlasHud",
    },
];
fn surface_spec(surface: Surface) -> &'static SurfaceSpec {
    SURFACES
        .iter()
        .find(|spec| spec.surface == surface)
        .expect("every Surface has a table entry")
}
fn direct_surface_spec(name: &str) -> Option<&'static SurfaceSpec> {
    SURFACES
        .iter()
        .find(|spec| spec.name == name || spec.aliases.contains(&name))
}
#[derive(Subcommand, Debug)]
enum ProfileCommand {
    List,
    Show { name: Option<String> },
    Current,
    Use { name: String },
}
#[derive(ValueEnum, Clone, Debug)]
enum CompletionShell {
    Bash,
    Zsh,
    Fish,
}
#[derive(ValueEnum, Clone, Debug)]
enum AudioTargetArg {
    Output,
    Input,
}

#[derive(Debug)]
pub(crate) enum CliError {
    Usage(String),
    Unavailable(String),
    Timeout,
    Protocol(String),
    Daemon(String),
    Local(String),
}
impl CliError {
    fn code(&self) -> i32 {
        match self {
            Self::Usage(_) => 2,
            Self::Protocol(_) => 3,
            _ => 1,
        }
    }
    fn code_name(&self) -> &'static str {
        match self {
            Self::Usage(_) => "usage",
            Self::Unavailable(_) => "unavailable",
            Self::Timeout => "timeout",
            Self::Protocol(_) => "protocol",
            Self::Daemon(_) => "daemon",
            Self::Local(_) => "local",
        }
    }
    pub(crate) fn message(&self) -> String {
        match self {
            Self::Usage(s)
            | Self::Unavailable(s)
            | Self::Protocol(s)
            | Self::Daemon(s)
            | Self::Local(s) => s.clone(),
            Self::Timeout => "noxd request timed out".into(),
        }
    }
}

pub(crate) struct Client {
    pub(crate) socket: PathBuf,
    pub(crate) timeout: Duration,
}
pub(crate) struct EventStream {
    _write: UnixStream,
    reader: BufReader<UnixStream>,
}
impl EventStream {
    pub(crate) fn read_line(&mut self) -> io::Result<Option<String>> {
        let mut line = String::new();
        let read = self.reader.read_line(&mut line)?;
        if read == 0 {
            Ok(None)
        } else {
            Ok(Some(line))
        }
    }
}
impl Client {
    fn connect_with(&self, read_timeout: Option<Duration>) -> Result<UnixStream, CliError> {
        let socket = self.socket.clone();
        let timeout = self.timeout;
        let (sender, receiver) = std::sync::mpsc::sync_channel(1);
        std::thread::spawn(move || {
            let _ = sender.send(UnixStream::connect(socket));
        });
        let stream = match receiver.recv_timeout(timeout) {
            Ok(Ok(stream)) => stream,
            Ok(Err(e)) => {
                return Err(CliError::Unavailable(format!(
                    "noxd unavailable at {}: {}",
                    self.socket.display(),
                    sanitize(&e.to_string())
                )))
            }
            Err(_) => return Err(CliError::Timeout),
        };
        stream
            .set_read_timeout(read_timeout)
            .map_err(|e| CliError::Local(e.to_string()))?;
        stream
            .set_write_timeout(Some(self.timeout))
            .map_err(|e| CliError::Local(e.to_string()))?;
        Ok(stream)
    }

    fn write_request(
        &self,
        stream: &mut UnixStream,
        request: Request,
        id: &str,
    ) -> Result<(), CliError> {
        let envelope = RequestEnvelope {
            protocol_version: PROTOCOL_VERSION,
            request_id: id.into(),
            request,
        };
        let payload = serde_json::to_vec(&envelope).map_err(|e| CliError::Local(e.to_string()))?;
        stream
            .write_all(&payload)
            .map_err(|e| CliError::Unavailable(sanitize(&e.to_string())))?;
        stream
            .write_all(b"\n")
            .map_err(|e| CliError::Unavailable(sanitize(&e.to_string())))
    }

    fn parse_response(&self, text: &str) -> Result<Response, CliError> {
        let response: ResponseEnvelope = serde_json::from_str(text.trim())
            .map_err(|e| CliError::Protocol(format!("invalid response from noxd: {e}")))?;
        if response.protocol_version != PROTOCOL_VERSION {
            return Err(CliError::Protocol(format!(
                "protocol mismatch: noxctl supports {PROTOCOL_VERSION}, daemon responded with {}",
                response.protocol_version
            )));
        }
        if let Some(error) = response.error {
            if error.code == ErrorCode::UnsupportedProtocolVersion {
                return Err(CliError::Protocol(format!(
                    "protocol mismatch: {}",
                    error.message
                )));
            }
            return Err(CliError::Daemon(format!(
                "{} ({:?})",
                error.message, error.code
            )));
        }
        response.result.ok_or_else(|| {
            CliError::Protocol("daemon returned neither a result nor an error".into())
        })
    }

    pub(crate) fn request(&self, request: Request, id: &str) -> Result<Response, CliError> {
        let mut stream = self.connect_with(Some(self.timeout))?;
        self.write_request(&mut stream, request, id)?;
        stream.shutdown(Shutdown::Write).ok();
        let mut response = String::new();
        stream.read_to_string(&mut response).map_err(|e| {
            if matches!(
                e.kind(),
                io::ErrorKind::TimedOut | io::ErrorKind::WouldBlock
            ) {
                CliError::Timeout
            } else {
                CliError::Unavailable(sanitize(&e.to_string()))
            }
        })?;
        self.parse_response(&response)
    }

    pub(crate) fn subscribe(
        &self,
        providers: Vec<String>,
        event_types: Vec<String>,
        read_timeout: Option<Duration>,
    ) -> Result<EventStream, CliError> {
        let mut stream = self.connect_with(read_timeout)?;
        self.write_request(
            &mut stream,
            Request::Subscribe {
                providers,
                event_types,
            },
            "watch",
        )?;
        let read_stream = stream
            .try_clone()
            .map_err(|e| CliError::Local(format!("unable to clone socket: {e}")))?;
        let mut reader = BufReader::new(read_stream);
        let mut line = String::new();
        reader
            .read_line(&mut line)
            .map_err(|e| CliError::Local(format!("unable to read subscription: {e}")))?;
        if line.trim().is_empty() {
            return Err(CliError::Protocol(
                "daemon closed before acknowledging subscription".into(),
            ));
        }
        match self.parse_response(&line)? {
            Response::Subscription(_) => Ok(EventStream {
                _write: stream,
                reader,
            }),
            _ => Err(CliError::Protocol(
                "daemon returned an unexpected response to subscribe".into(),
            )),
        }
    }
}

pub(crate) fn client(cli: &Cli) -> Client {
    Client {
        socket: cli
            .socket
            .clone()
            .unwrap_or_else(noxflow_config::default_socket_path),
        timeout: Duration::from_millis(cli.timeout_ms.max(1)),
    }
}
pub(crate) fn home_dir() -> PathBuf {
    env::var_os("HOME").map(PathBuf::from).unwrap_or_default()
}
pub(crate) fn config_home() -> PathBuf {
    env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".config"))
}
pub(crate) fn cache_home() -> PathBuf {
    env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".cache"))
}
pub(crate) fn state_home() -> PathBuf {
    env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/state"))
}
pub(crate) fn command_exists(program: &str) -> bool {
    if program.contains('/') {
        return fs::metadata(program).is_ok_and(|meta| {
            meta.is_file() && {
                use std::os::unix::fs::PermissionsExt;
                meta.permissions().mode() & 0o111 != 0
            }
        });
    }
    env::var_os("PATH").is_some_and(|paths| {
        env::split_paths(&paths).any(|path| {
            fs::metadata(path.join(program)).is_ok_and(|meta| {
                use std::os::unix::fs::PermissionsExt;
                meta.is_file() && meta.permissions().mode() & 0o111 != 0
            })
        })
    })
}
pub(crate) fn print_json(value: &Value) {
    println!(
        "{}",
        serde_json::to_string_pretty(value).unwrap_or_else(|_| "null".into())
    );
}

fn validate_uuid(s: &str) -> Result<(), CliError> {
    if s.len() == 36
        && s.bytes()
            .enumerate()
            .all(|(i, b)| b.is_ascii_hexdigit() || matches!(i, 8 | 13 | 18 | 23) && b == b'-')
    {
        Ok(())
    } else {
        Err(CliError::Usage("value must be a valid UUID".into()))
    }
}
fn validate_address(s: &str) -> Result<String, CliError> {
    let p: Vec<_> = s.split(':').collect();
    if p.len() == 6
        && p.iter()
            .all(|x| x.len() == 2 && x.bytes().all(|b| b.is_ascii_hexdigit()))
    {
        Ok(s.to_ascii_uppercase())
    } else {
        Err(CliError::Usage(
            "value must be a valid Bluetooth address".into(),
        ))
    }
}
pub(crate) fn validate_name(s: &str) -> Result<(), CliError> {
    if !s.is_empty()
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-' | b'.'))
    {
        Ok(())
    } else {
        Err(CliError::Usage(
            "name contains unsupported characters".into(),
        ))
    }
}
fn action(c: &Client, a: Action, id: &str) -> Result<Response, CliError> {
    c.request(Request::RunAction { action: a }, id)
}

fn response_json(response: &Response) -> Value {
    serde_json::to_value(response).unwrap_or(Value::Null)
}
fn provider_data(response: &Response) -> Value {
    match response {
        Response::ProviderState(s) => serde_json::to_value(s).unwrap_or(Value::Null),
        Response::State(s) => serde_json::to_value(s).unwrap_or(Value::Null),
        _ => response_json(response),
    }
}
fn print_response(response: &Response, json_output: bool) {
    if json_output {
        println!(
            "{}",
            serde_json::to_string_pretty(&provider_data(response)).unwrap()
        );
        return;
    }
    match response {
        Response::State(State {
            timestamp,
            providers,
            ..
        }) => {
            println!("NoxFlow status (timestamp {timestamp})");
            for (name, p) in providers {
                println!("  {name:<12} {:?}", p.status);
            }
        }
        Response::ProviderState(p) => {
            println!("{}: {:?}", p.provider, p.status);
            for (k, v) in &p.data {
                println!("  {k}: {v}");
            }
        }
        Response::ActionAccepted(a) => println!("accepted: {:?}", a.action),
        Response::Version(v) => println!(
            "noxd {} (protocol {})",
            v.daemon_version, v.protocol_version
        ),
        Response::Pong => println!("ok"),
        other => println!(
            "{}",
            serde_json::to_string_pretty(&response_json(other)).unwrap()
        ),
    }
}
fn run_request(c: &Client, request: Request, id: &str, json_output: bool) -> Result<(), CliError> {
    print_response(&c.request(request, id)?, json_output);
    Ok(())
}

fn parse_volume(value: &str) -> Result<Action, CliError> {
    if let Some(sign) = value.chars().next().filter(|c| matches!(c, '+' | '-')) {
        let rest = &value[1..];
        if rest.is_empty() || !rest.bytes().all(|byte| byte.is_ascii_digit()) {
            return Err(CliError::Usage(
                "volume adjustment must be a signed integer".into(),
            ));
        }
        let magnitude: u16 = rest
            .parse()
            .map_err(|_| CliError::Usage("volume adjustment must be between 1 and 100".into()))?;
        if magnitude == 0 || magnitude > 100 {
            return Err(CliError::Usage(
                "volume adjustment must be between 1 and 100".into(),
            ));
        }
        let magnitude = magnitude as i16;
        return Ok(Action::AudioAdjustVolume {
            target: AudioTarget::Output,
            delta: if sign == '-' { -magnitude } else { magnitude },
        });
    };
    let n = value
        .parse::<u8>()
        .map_err(|_| CliError::Usage("volume must be 0-255 or a signed adjustment".into()))?;
    Ok(Action::AudioSetVolume {
        target: AudioTarget::Output,
        volume: n,
    })
}
fn parse_seek(seconds: f64) -> Result<i64, CliError> {
    if !seconds.is_finite() || seconds.abs() > 86_400.0 {
        Err(CliError::Usage(
            "seek must be finite and within one day".into(),
        ))
    } else {
        Ok((seconds * 1_000_000.0).round() as i64)
    }
}

fn run_logs(follow: bool, provider: Option<&str>, json_output: bool) -> Result<(), CliError> {
    if let Some(p) = provider {
        validate_name(p)?;
    }
    let mut args = vec![
        "--user",
        "-u",
        "noxd.service",
        "--no-pager",
        "-o",
        if json_output { "json" } else { "short-iso" },
    ];
    if follow {
        args.push("--follow");
    }
    let mut child = Command::new(JOURNALCTL)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| {
            CliError::Local(format!(
                "unable to run journalctl: {}",
                sanitize(&e.to_string())
            ))
        })?;
    let stderr = child.stderr.take();
    let stderr_thread = std::thread::spawn(move || {
        let mut text = String::new();
        if let Some(stderr) = stderr {
            let mut reader = BufReader::new(stderr);
            let _ = reader.read_to_string(&mut text);
        }
        text
    });
    let stdout = child
        .stdout
        .take()
        .ok_or_else(|| CliError::Local("journalctl stdout unavailable".into()))?;
    let reader = BufReader::new(stdout);
    for line in reader.lines() {
        let line = match line {
            Ok(line) => line,
            Err(error) if error.kind() == io::ErrorKind::BrokenPipe => break,
            Err(error) => return Err(CliError::Local(format!("journalctl read failed: {error}"))),
        };
        let matches = provider
            .map(|p| {
                line.contains(&format!("\"provider\":\"{p}\""))
                    || line.contains(&format!("provider={p}"))
            })
            .unwrap_or(true);
        if matches {
            println!("{line}");
            let _ = io::stdout().flush();
        }
    }
    let status = child
        .wait()
        .map_err(|e| CliError::Local(format!("journalctl wait failed: {e}")))?;
    let stderr = stderr_thread.join().unwrap_or_default();
    if !status.success() {
        let stderr = stderr.trim();
        return Err(CliError::Local(if stderr.is_empty() {
            format!("journalctl failed with {status}")
        } else {
            stderr.to_owned()
        }));
    }
    Ok(())
}

fn config_for(profile: Option<String>) -> Result<noxflow_config::Config, CliError> {
    let loader = profile
        .map(|p| ConfigLoader::new().with_profile(p))
        .unwrap_or_default();
    loader.load().map_err(|e| {
        CliError::Local(
            e.iter()
                .map(ToString::to_string)
                .collect::<Vec<_>>()
                .join("\n"),
        )
    })
}
fn profile_names() -> Result<Vec<String>, CliError> {
    let dir = resolve_config_dir().join("profiles");
    let mut names = Vec::new();
    if dir.exists() {
        for e in fs::read_dir(dir).map_err(|e| CliError::Local(e.to_string()))? {
            let p = e.map_err(|e| CliError::Local(e.to_string()))?.path();
            if p.extension().and_then(|x| x.to_str()) == Some("toml") {
                if let Some(n) = p.file_stem().and_then(|x| x.to_str()) {
                    names.push(n.to_owned())
                }
            }
        }
    }
    names.sort();
    Ok(names)
}
fn activate_profile(name: &str) -> Result<(), CliError> {
    validate_name(name)?;
    let dir = resolve_config_dir();
    fs::create_dir_all(&dir).map_err(|e| CliError::Local(e.to_string()))?;
    let path = dir.join("config.toml");
    let mut table: toml::Table = fs::read_to_string(&path)
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or_default();
    table.insert("profile".into(), toml::Value::String(name.into()));
    let text = toml::to_string_pretty(&toml::Value::Table(table))
        .map_err(|e| CliError::Local(e.to_string()))?;
    let tmp = path.with_extension("toml.tmp");
    fs::write(&tmp, text).map_err(|e| CliError::Local(e.to_string()))?;
    fs::rename(tmp, path).map_err(|e| CliError::Local(e.to_string()))
}

fn shell_script() -> PathBuf {
    env::var_os("NOXFLOW_PANEL_SWITCH")
        .map(PathBuf::from)
        .unwrap_or_else(|| config_home().join("hypr/scripts/panel-switch.sh"))
}
fn shell_command(command: &ShellCommand, json_output: bool) -> Result<(), CliError> {
    let (operation, program, args): (String, PathBuf, Vec<&str>) = match command {
        ShellCommand::Use {
            shell: ShellName::Noxflow,
        } => ("use-noxflow".into(), shell_script(), vec!["noxflow"]),
        ShellCommand::Toggle {
            target: ShellTarget::Panel,
        } => ("toggle-panel".into(), shell_script(), vec!["toggle-view"]),
        ShellCommand::Toggle {
            target: ShellTarget::ControlCenter,
        } => (
            "toggle-control-center".into(),
            PathBuf::from("/usr/bin/systemctl"),
            vec!["--user", "start", "noxflow-control-center.service"],
        ),
        ShellCommand::Toggle {
            target: ShellTarget::Notifications,
        } => (
            "toggle-notifications".into(),
            PathBuf::from("/usr/bin/systemctl"),
            vec!["--user", "start", "noxflow-notifications.service"],
        ),
        ShellCommand::Restart => ("restart".into(), shell_script(), vec!["restart"]),
        ShellCommand::Reload => ("reload".into(), shell_script(), vec!["restart"]),
        ShellCommand::Island { .. } => {
            return Err(CliError::Usage(
                "Island test command must be handled through noxd".into(),
            ))
        }
        ShellCommand::Status => {
            let status = Command::new(shell_script())
                .arg("status")
                .output()
                .map_err(|e| CliError::Local(sanitize(&e.to_string())))?;
            if !status.status.success() {
                return Err(CliError::Local(
                    String::from_utf8_lossy(&status.stderr).trim().to_owned(),
                ));
            }
            let text = String::from_utf8_lossy(&status.stdout);
            let text = text.trim_end();
            if json_output {
                print_json(&json!({"ok": true, "status": text, "operation": "status"}));
            } else {
                println!("{text}");
            }
            return Ok(());
        }
    };
    let status = Command::new(program)
        .args(&args)
        .status()
        .map_err(|e| CliError::Local(sanitize(&e.to_string())))?;
    if !status.success() {
        return Err(CliError::Local(format!(
            "shell operation failed with {status}"
        )));
    }
    if json_output {
        print_json(&json!({"ok": true, "operation": operation}));
    }
    Ok(())
}

fn shell_qml_path() -> PathBuf {
    config_home().join("noxflow/shell/shell.qml")
}

fn run_surface_spec(spec: &SurfaceSpec, json_output: bool) -> Result<(), CliError> {
    shell_ipc_call(spec.toggle)?;
    if json_output {
        print_json(&json!({"ok": true, "surface": spec.name, "action": "toggle"}));
    }
    Ok(())
}
fn toggle_surface(surface: &Surface, json_output: bool) -> Result<(), CliError> {
    run_surface_spec(surface_spec(*surface), json_output)
}
fn toggle_direct_surface(surface: &str, json_output: bool) -> Result<(), CliError> {
    let spec = direct_surface_spec(surface)
        .ok_or_else(|| CliError::Usage(format!("unknown shell surface: {surface}")))?;
    run_surface_spec(spec, json_output)
}

fn shell_ipc_call(function: &str) -> Result<(), CliError> {
    let output = Command::new("quickshell")
        .args([
            "ipc",
            "-p",
            shell_qml_path().to_str().unwrap_or(""),
            "call",
            "noxctl",
            function,
        ])
        .output()
        .map_err(|e| CliError::Local(sanitize(&e.to_string())))?;
    let stdout = String::from_utf8_lossy(&output.stdout);
    let stderr = String::from_utf8_lossy(&output.stderr);
    // quickshell ipc still exits 0 when the target function does not exist
    // (for example, a stale shell instance that has not reloaded new QML).
    // Treat that response as a failed call so callers can fall back or report.
    if stdout.contains("Function not found") || stderr.contains("Function not found") {
        return Err(CliError::Local(format!(
            "shell IPC call {function} failed: function not found (restart the shell service)"
        )));
    }
    if output.status.success() {
        Ok(())
    } else {
        let detail = stderr.trim();
        Err(CliError::Local(if detail.is_empty() {
            format!("shell IPC call {function} failed with {}", output.status)
        } else {
            detail.to_owned()
        }))
    }
}

fn island_action(command: IslandCommand) -> Result<Action, CliError> {
    Ok(match command {
        IslandCommand::Volume { value } => Action::IslandTestVolume { volume: value },
        IslandCommand::Mute { state } => Action::IslandTestOutputMute {
            muted: matches!(state, IslandMuteState::Muted),
        },
        IslandCommand::Mic { state } => Action::IslandTestInputMute {
            muted: matches!(state, IslandMuteState::Muted),
        },
        IslandCommand::Brightness { percentage } => {
            if percentage > 100 {
                return Err(CliError::Usage(
                    "synthetic brightness must be between 0 and 100".into(),
                ));
            }
            Action::IslandTestBrightness { percentage }
        }
    })
}

fn execute(cli: Cli) -> Result<(), CliError> {
    let c = client(&cli);
    let json_output = cli.json;
    match cli.command {
        CommandGroup::Studio(args) => studio::run(args, json_output),
        CommandGroup::Settings {
            command: Some(command),
        } => settings::run(&c, json_output, command),
        CommandGroup::Settings { command: None } => toggle_direct_surface("settings", json_output),
        CommandGroup::Watch(args) => tools::run_watch(&c, json_output, args),
        CommandGroup::Ai { command } => tools::run_ai(&c, json_output, command),
        CommandGroup::Work(args) => work::run(json_output, args),
        CommandGroup::Bridge { command } => tools::run_bridge(json_output, command),
        CommandGroup::Snapshot { label } => tools::run_snapshot(json_output, label),
        CommandGroup::Brief => tools::run_brief(&c, json_output),
        CommandGroup::Theme { command } => theme::run(&c, json_output, command),
        CommandGroup::Demo => tools::run_demo(json_output),
        CommandGroup::Completions { shell } => {
            let mut cmd = Cli::command();
            match shell {
                CompletionShell::Bash => generate(Bash, &mut cmd, "noxctl", &mut io::stdout()),
                CompletionShell::Zsh => generate(Zsh, &mut cmd, "noxctl", &mut io::stdout()),
                CompletionShell::Fish => generate(Fish, &mut cmd, "noxctl", &mut io::stdout()),
            };
            Ok(())
        }
        CommandGroup::Launcher => toggle_direct_surface("launcher", json_output),
        CommandGroup::Dashboard => toggle_direct_surface("dashboard", json_output),
        CommandGroup::Capture => toggle_direct_surface("capture", json_output),
        CommandGroup::Control => toggle_direct_surface("control", json_output),
        CommandGroup::QuickSettings => toggle_direct_surface("quick-settings", json_output),
        CommandGroup::Notifications => toggle_direct_surface("notifications", json_output),
        CommandGroup::Calendar => toggle_direct_surface("calendar", json_output),
        CommandGroup::MediaPanel => toggle_direct_surface("media", json_output),
        CommandGroup::Close => {
            shell_ipc_call("closePanel")?;
            if json_output {
                print_json(&json!({"ok": true, "action": "close"}));
            }
            Ok(())
        }
        CommandGroup::Status { provider } => run_request(
            &c,
            provider
                .map(|p| Request::GetProviderState { provider: p })
                .unwrap_or(Request::GetState),
            "status",
            json_output,
        ),
        CommandGroup::Provider { command } => match command {
            ProviderCommand::List => {
                run_request(&c, Request::GetState, "provider-list", json_output)
            }
            ProviderCommand::Status { provider } => {
                validate_name(&provider)?;
                run_request(
                    &c,
                    Request::GetProviderState { provider },
                    "provider-status",
                    json_output,
                )
            }
        },
        CommandGroup::Audio { command } => {
            let r = match command {
                AudioCommand::Status => {
                    return run_request(
                        &c,
                        Request::GetProviderState {
                            provider: "audio".into(),
                        },
                        "audio-status",
                        json_output,
                    )
                }
                AudioCommand::Volume { value } => parse_volume(&value)?,
                AudioCommand::Mute {
                    command: ToggleCommand::Toggle,
                } => Action::AudioToggleMute {
                    target: AudioTarget::Output,
                },
                AudioCommand::Mic {
                    command: ToggleCommand::Toggle,
                } => Action::AudioToggleMute {
                    target: AudioTarget::Input,
                },
                AudioCommand::Default { target, selector } => {
                    if selector.is_empty() {
                        return Err(CliError::Usage("selector cannot be empty".into()));
                    };
                    Action::AudioSetDefault {
                        target: match target {
                            AudioTargetArg::Output => AudioTarget::Output,
                            AudioTargetArg::Input => AudioTarget::Input,
                        },
                        selector,
                    }
                }
            };
            let x = action(&c, r, "audio-action")?;
            print_response(&x, json_output);
            Ok(())
        }
        CommandGroup::Brightness { command } => {
            let r = match command {
                BrightnessCommand::Status => {
                    return run_request(
                        &c,
                        Request::GetProviderState {
                            provider: "brightness".into(),
                        },
                        "brightness-status",
                        json_output,
                    )
                }
                BrightnessCommand::Set { percentage } => Action::BrightnessSet { percentage },
                BrightnessCommand::Adjust { delta } => {
                    if delta == 0 {
                        return Err(CliError::Usage(
                            "brightness adjustment cannot be zero".into(),
                        ));
                    };
                    Action::BrightnessAdjust { delta }
                }
            };
            let x = action(&c, r, "brightness-action")?;
            print_response(&x, json_output);
            Ok(())
        }
        CommandGroup::Power { command } => match command {
            PowerCommand::Status => run_request(
                &c,
                Request::GetProviderState {
                    provider: "power".into(),
                },
                "power-status",
                json_output,
            ),
            PowerCommand::Lock => {
                let x = action(&c, Action::Lock, "power-lock")?;
                print_response(&x, json_output);
                Ok(())
            }
            PowerCommand::Suspend => {
                let x = action(&c, Action::Suspend, "power-suspend")?;
                print_response(&x, json_output);
                Ok(())
            }
            PowerCommand::Reboot => {
                let x = action(&c, Action::Reboot, "power-reboot")?;
                print_response(&x, json_output);
                Ok(())
            }
            PowerCommand::PowerOff => {
                let x = action(&c, Action::PowerOff, "power-off")?;
                print_response(&x, json_output);
                Ok(())
            }
            PowerCommand::Profile {
                command: PowerProfileCommand::List,
            } => run_request(
                &c,
                Request::GetProviderState {
                    provider: "power".into(),
                },
                "power-profile-list",
                json_output,
            ),
            PowerCommand::Profile {
                command: PowerProfileCommand::Set { profile },
            } => {
                validate_name(&profile)?;
                let x = action(&c, Action::PowerProfileSet { profile }, "power-profile-set")?;
                print_response(&x, json_output);
                Ok(())
            }
        },
        CommandGroup::Network { command } => {
            let r = match command {
                NetworkCommand::Status => {
                    return run_request(
                        &c,
                        Request::GetProviderState {
                            provider: "network".into(),
                        },
                        "network-status",
                        json_output,
                    )
                }
                NetworkCommand::Wifi { action } => Action::NetworkWifiSetEnabled {
                    enabled: matches!(action, WifiAction::Enable),
                },
                NetworkCommand::Connect { ssid, passphrase } => {
                    Action::NetworkConnect { ssid, passphrase }
                }
                NetworkCommand::Forget { ssid } => Action::NetworkForget { ssid },
                NetworkCommand::Disconnect => Action::NetworkDisconnectWifi,
                NetworkCommand::Refresh => Action::NetworkRefresh,
                NetworkCommand::Vpn { action, uuid } => {
                    validate_uuid(&uuid)?;
                    Action::NetworkVpnSetEnabled {
                        uuid,
                        enabled: matches!(action, WifiAction::Enable),
                    }
                }
            };
            let x = action(&c, r, "network-action")?;
            print_response(&x, json_output);
            Ok(())
        }
        CommandGroup::Bluetooth { command } => {
            let r = match command {
                BluetoothCommand::Status => {
                    return run_request(
                        &c,
                        Request::GetProviderState {
                            provider: "bluetooth".into(),
                        },
                        "bluetooth-status",
                        json_output,
                    )
                }
                BluetoothCommand::Power { action } => Action::BluetoothSetPowered {
                    powered: matches!(action, BluetoothPower::On),
                },
                BluetoothCommand::Discover { action } => Action::BluetoothSetDiscovering {
                    discovering: matches!(action, DiscoverAction::Start),
                },
                BluetoothCommand::Pair { address } => Action::BluetoothPair {
                    device_id: validate_address(&address)?,
                },
                BluetoothCommand::Connect { address } => Action::BluetoothConnect {
                    device_id: validate_address(&address)?,
                },
                BluetoothCommand::Disconnect { address } => Action::BluetoothDisconnect {
                    device_id: validate_address(&address)?,
                },
                BluetoothCommand::PairingResponse {
                    request_id,
                    accept,
                    reject,
                    passkey,
                } => {
                    if accept == reject {
                        return Err(CliError::Usage(
                            "specify exactly one of --accept or --reject".into(),
                        ));
                    }
                    Action::BluetoothPairingResponse {
                        request_id,
                        accepted: accept,
                        passkey: if accept { passkey } else { None },
                    }
                }
                BluetoothCommand::CancelPairing { request_id } => {
                    Action::BluetoothCancelPairing { request_id }
                }
                BluetoothCommand::Trust { address } => Action::BluetoothSetTrusted {
                    device_id: validate_address(&address)?,
                    trusted: true,
                },
                BluetoothCommand::Untrust { address } => Action::BluetoothSetTrusted {
                    device_id: validate_address(&address)?,
                    trusted: false,
                },
            };
            let x = action(&c, r, "bluetooth-action")?;
            print_response(&x, json_output);
            Ok(())
        }
        CommandGroup::Media { command } => {
            let r = match command {
                MediaCommand::Panel => return toggle_direct_surface("media", json_output),
                MediaCommand::Status => {
                    return run_request(
                        &c,
                        Request::GetProviderState {
                            provider: "media".into(),
                        },
                        "media-status",
                        json_output,
                    )
                }
                MediaCommand::Play => Action::MediaPlay,
                MediaCommand::Pause => Action::MediaPause,
                MediaCommand::PlayPause => Action::MediaPlayPause,
                MediaCommand::Previous => Action::MediaPrevious,
                MediaCommand::Next => Action::MediaNext,
                MediaCommand::Seek { seconds } => Action::MediaSeek {
                    offset_us: parse_seek(seconds)?,
                },
                MediaCommand::Player {
                    command: PlayerCommand::List,
                } => {
                    return run_request(
                        &c,
                        Request::GetProviderState {
                            provider: "media".into(),
                        },
                        "media-player-list",
                        json_output,
                    )
                }
                MediaCommand::Player {
                    command: PlayerCommand::Select { player },
                } => {
                    validate_name(&player)?;
                    Action::MediaSelectPlayer { player }
                }
            };
            let x = action(&c, r, "media-action")?;
            print_response(&x, json_output);
            Ok(())
        }
        CommandGroup::Panel { command } => match command {
            PanelCommand::List => {
                let surfaces: Vec<&str> = SURFACES.iter().map(|spec| spec.name).collect();
                if json_output {
                    print_json(&json!(surfaces));
                } else {
                    for surface in surfaces {
                        println!("{surface}")
                    }
                }
                Ok(())
            }
            PanelCommand::Toggle { surface } => toggle_surface(&surface, json_output),
        },
        CommandGroup::Shell {
            command: ShellCommand::Island { command },
        } => {
            let x = action(&c, island_action(command)?, "shell-island-test")?;
            print_response(&x, json_output);
            Ok(())
        }
        CommandGroup::Shell { command } => shell_command(&command, json_output),
        CommandGroup::Profile { command } => match command {
            ProfileCommand::List => {
                let names = profile_names()?;
                if json_output {
                    print_json(&json!(names));
                } else {
                    for n in names {
                        println!("{n}")
                    }
                }
                Ok(())
            }
            ProfileCommand::Current => {
                let cfg = config_for(None)?;
                let value = cfg.profile.unwrap_or_else(|| "(none)".into());
                if json_output {
                    print_json(&json!({"profile": value}));
                } else {
                    println!("{value}")
                }
                Ok(())
            }
            ProfileCommand::Show { name } => {
                let cfg = config_for(name)?;
                println!("{}", display_config(&cfg));
                Ok(())
            }
            ProfileCommand::Use { name } => {
                activate_profile(&name)?;
                let x = action(
                    &c,
                    Action::SetProfile {
                        profile: name.clone(),
                    },
                    "profile-use",
                );
                match x {
                    Ok(r) => print_response(&r, json_output),
                    Err(CliError::Unavailable(message)) => {
                        if json_output {
                            print_json(&json!({
                                "profile": name,
                                "applied": false,
                                "daemon": "unavailable",
                                "message": message,
                            }));
                        }
                    }
                    Err(e) => return Err(e),
                };
                if !json_output {
                    println!("profile activated: {name}")
                }
                Ok(())
            }
        },
        CommandGroup::Config { profile } => {
            let cfg = config_for(profile)?;
            println!("{}", display_config(&cfg));
            Ok(())
        }
        CommandGroup::Logs { follow, provider } => {
            run_logs(follow, provider.as_deref(), json_output)
        }
        CommandGroup::Doctor { full, perf, fix } => doctor::run(&c, json_output, full, perf, fix),
    }
}

fn handle_complete_env() {
    let Ok(shell) = env::var("COMPLETE") else {
        return;
    };
    if shell.is_empty() || shell == "0" {
        return;
    }
    let mut cmd = Cli::command();
    let mut stdout = io::stdout();
    match shell.as_str() {
        "bash" => generate(Bash, &mut cmd, "noxctl", &mut stdout),
        "zsh" => generate(Zsh, &mut cmd, "noxctl", &mut stdout),
        "fish" => generate(Fish, &mut cmd, "noxctl", &mut stdout),
        other => {
            eprintln!("noxctl: unsupported completion shell: {other}");
            std::process::exit(2);
        }
    }
    std::process::exit(0);
}

fn main() {
    install_panic_hook("noxctl");
    handle_complete_env();
    let wants_json = env::args().skip(1).any(|arg| arg == "--json");
    let cli = match Cli::try_parse() {
        Ok(cli) => cli,
        Err(error) => {
            let code = error.exit_code();
            if error.use_stderr() && wants_json {
                let payload = json!({
                    "ok": false,
                    "error": {
                        "code": "usage",
                        "message": error.to_string(),
                        "exitCode": code,
                    },
                });
                eprintln!(
                    "{}",
                    serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into())
                );
            } else {
                let _ = error.print();
            }
            std::process::exit(code);
        }
    };
    let as_json = cli.json;
    if let Err(error) = execute(cli) {
        if as_json {
            let payload = json!({
                "ok": false,
                "error": {
                    "code": error.code_name(),
                    "message": error.message(),
                    "exitCode": error.code(),
                },
            });
            eprintln!(
                "{}",
                serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into())
            );
        } else {
            eprintln!("noxctl: {}", error.message());
        }
        std::process::exit(error.code())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn uuid_validation_is_strict() {
        assert!(validate_uuid("01234567-89ab-cdef-0123-456789abcdef").is_ok());
        assert!(validate_uuid("not uuid").is_err());
    }
    #[test]
    fn address_validation_is_strict() {
        assert_eq!(
            validate_address("aa:bb:cc:dd:ee:ff").unwrap(),
            "AA:BB:CC:DD:EE:FF"
        );
        assert!(validate_address("bad").is_err());
    }
    #[test]
    fn volume_and_seek_are_bounded() {
        assert!(matches!(
            parse_volume("+5"),
            Ok(Action::AudioAdjustVolume { delta: 5, .. })
        ));
        assert!(parse_volume("+0").is_err());
        assert!(matches!(
            parse_volume("-5"),
            Ok(Action::AudioAdjustVolume { delta: -5, .. })
        ));
        assert!(parse_volume("--5").is_err());
        assert!(parse_volume("--32768").is_err());
        assert_eq!(parse_seek(-1.5).unwrap(), -1_500_000);
        assert!(parse_seek(f64::NAN).is_err());
    }

    #[test]
    fn island_commands_build_synthetic_actions() {
        assert_eq!(
            island_action(IslandCommand::Volume { value: 55 }).unwrap(),
            Action::IslandTestVolume { volume: 55 }
        );
        assert_eq!(
            island_action(IslandCommand::Mute {
                state: IslandMuteState::Muted
            })
            .unwrap(),
            Action::IslandTestOutputMute { muted: true }
        );
    }
}
