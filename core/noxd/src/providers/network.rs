//! Native iwd + systemd-networkd network provider.
//!
//! State and actions use iwd's D-Bus API (`net.connman.iwd`) and
//! systemd-networkd's `org.freedesktop.network1` link state. Interface
//! addresses come from `getifaddrs(3)`. No Wi-Fi or IP CLI process is ever
//! spawned; D-Bus signals from both services drive refreshes.

use crate::{EventBus, ProviderEvent};
use noxflow_ipc::{ProviderState, ProviderStatus};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, HashMap},
    ffi::CStr,
    io,
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc, Mutex,
    },
    thread,
    time::{Duration, Instant},
};
use zbus::{
    blocking::{Connection, MessageIterator, Proxy},
    zvariant::{OwnedObjectPath, OwnedValue},
    MatchRule,
};

pub const PROVIDER: &str = "network";
const IWD_SERVICE: &str = "net.connman.iwd";
const IWD_ROOT: &str = "/";
const OBJECT_MANAGER: &str = "org.freedesktop.DBus.ObjectManager";
const IWD_STATION: &str = "net.connman.iwd.Station";
const IWD_DEVICE: &str = "net.connman.iwd.Device";
const IWD_NETWORK: &str = "net.connman.iwd.Network";
const IWD_KNOWN: &str = "net.connman.iwd.KnownNetwork";
const IWD_ADAPTER: &str = "net.connman.iwd.Adapter";
const IWD_AGENT_MANAGER: &str = "net.connman.iwd.AgentManager";
const IWD_AGENT_PATH: &str = "/net/connman/iwd/noxd_agent";
const NETWORK1_SERVICE: &str = "org.freedesktop.network1";
const NETWORK1_PATH: &str = "/org/freedesktop/network1";
const NETWORK1_MANAGER: &str = "org.freedesktop.network1.Manager";
const NETWORK1_LINK: &str = "org.freedesktop.network1.Link";
const RECONCILE_INTERVAL: Duration = Duration::from_secs(30);

type ManagedObjects = HashMap<OwnedObjectPath, HashMap<String, HashMap<String, OwnedValue>>>;

#[derive(Debug, Clone, PartialEq, Default)]
pub struct NetworkState {
    pub connectivity: String,
    pub connectivity_check_available: bool,
    pub connectivity_check_enabled: bool,
    pub nm_state: String,
    pub networking_enabled: bool,
    pub wifi_enabled: Option<bool>,
    pub wifi_hardware_enabled: Option<bool>,
    pub active_connection: Option<Value>,
    pub ethernet: Vec<Value>,
    pub connected_ssid: Option<String>,
    pub connected_bssid: Option<String>,
    pub frequency: Option<u32>,
    pub channel: Option<u32>,
    pub signal_strength: Option<u8>,
    pub available_wifi: Vec<Value>,
    pub ipv4: Vec<String>,
    pub ipv6: Vec<String>,
    pub metered: String,
    pub vpn: Vec<Value>,
}

impl NetworkState {
    pub fn snapshot(&self, status: ProviderStatus) -> ProviderState {
        ProviderState {
            provider: PROVIDER.into(),
            status,
            data: BTreeMap::from([
                ("connectivity".into(), json!(self.connectivity)),
                (
                    "connectivity_check_available".into(),
                    json!(self.connectivity_check_available),
                ),
                (
                    "connectivity_check_enabled".into(),
                    json!(self.connectivity_check_enabled),
                ),
                ("nm_state".into(), json!(self.nm_state)),
                ("networking_enabled".into(), json!(self.networking_enabled)),
                ("wifi_enabled".into(), option_json(self.wifi_enabled)),
                (
                    "wifi_hardware_enabled".into(),
                    option_json(self.wifi_hardware_enabled),
                ),
                (
                    "active_connection".into(),
                    self.active_connection.clone().unwrap_or(Value::Null),
                ),
                ("ethernet".into(), json!(self.ethernet)),
                (
                    "connected_ssid".into(),
                    option_json(self.connected_ssid.as_deref()),
                ),
                ("signal_strength".into(), option_json(self.signal_strength)),
                (
                    "connected_bssid".into(),
                    option_json(self.connected_bssid.as_deref()),
                ),
                ("frequency".into(), option_json(self.frequency)),
                ("channel".into(), option_json(self.channel)),
                ("available_wifi".into(), json!(self.available_wifi)),
                ("ipv4".into(), json!(self.ipv4)),
                ("ipv6".into(), json!(self.ipv6)),
                ("metered".into(), json!(self.metered)),
                ("vpn".into(), json!(self.vpn)),
            ]),
        }
    }
}

fn option_json<T: serde::Serialize>(value: T) -> Value {
    serde_json::to_value(value).unwrap_or(Value::Null)
}

#[derive(Debug, Clone)]
pub enum CommandRequest {
    WifiSetEnabled(bool),
    ConnectSaved(String),
    Connect { ssid: String, passphrase: String },
    Forget(String),
    DisconnectWifi,
    Refresh,
    VpnSetEnabled { uuid: String, enabled: bool },
}

#[derive(Clone)]
pub struct Control {
    sender: mpsc::Sender<CommandRequest>,
}

impl Control {
    pub fn send(&self, command: CommandRequest) -> io::Result<()> {
        self.sender
            .send(command)
            .map_err(|_| io::Error::new(io::ErrorKind::BrokenPipe, "network provider stopped"))
    }
}

pub fn start(bus: EventBus, stop: Arc<AtomicBool>) -> (thread::JoinHandle<()>, Control) {
    let (sender, receiver) = mpsc::channel();
    let control = Control { sender };
    let thread = thread::spawn(move || run(bus, stop, receiver));
    (thread, control)
}

fn run(bus: EventBus, stop: Arc<AtomicBool>, receiver: mpsc::Receiver<CommandRequest>) {
    let mut previous: Option<NetworkState> = None;
    let mut signal_rx: Option<mpsc::Receiver<()>> = None;
    let mut unavailable = false;
    let mut last_refresh = Instant::now() - RECONCILE_INTERVAL;
    let mut force_publish = false;
    let (connection, agent) = match build_connection() {
        Ok((connection, agent)) => (Some(connection), Some(agent)),
        Err(_) => (None, None),
    };
    while !stop.load(Ordering::Relaxed) {
        while let Ok(command) = receiver.try_recv() {
            let result = match (connection.as_ref(), agent.as_ref()) {
                (Some(connection), Some(agent)) => execute(connection, agent, &command),
                _ => Err(io::Error::new(
                    io::ErrorKind::NotFound,
                    "iwd D-Bus service is unavailable",
                )),
            };
            match result {
                Ok(()) if matches!(command, CommandRequest::Refresh) => {
                    force_publish = true;
                    last_refresh = Instant::now() - RECONCILE_INTERVAL;
                }
                Ok(()) => {}
                Err(error) => {
                    let message = error.to_string();
                    eprintln!(
                        "{{\"provider\":\"network\",\"event\":\"action_failed\",\"error\":{}}}",
                        json!(message)
                    );
                    let mut data = BTreeMap::from([
                        ("action".into(), json!(action_name(&command))),
                        ("code".into(), json!(action_error_code(&message))),
                        ("message".into(), json!(user_action_error(&message))),
                    ]);
                    if let Some(ssid) = action_ssid(&command) {
                        data.insert("ssid".into(), json!(ssid));
                    }
                    let snapshot = previous
                        .clone()
                        .unwrap_or_default()
                        .snapshot(ProviderStatus::Available);
                    let _ = bus.publish(NetworkEvent {
                        event_type: "action_failed".into(),
                        data,
                        snapshot,
                    });
                }
            }
        }
        let refresh = signal_rx
            .as_ref()
            .map(|rx| rx.try_recv().is_ok())
            .unwrap_or(true)
            || last_refresh.elapsed() >= RECONCILE_INTERVAL;
        if refresh {
            last_refresh = Instant::now();
            match read_snapshot(connection.as_ref()) {
                Ok(state) => {
                    let changed = force_publish || previous.as_ref() != Some(&state);
                    if changed {
                        let _ = bus.publish(NetworkEvent {
                            event_type: "state_changed".into(),
                            data: state.snapshot(ProviderStatus::Available).data,
                            snapshot: state.snapshot(ProviderStatus::Available),
                        });
                    } else {
                        let _ = bus.update_snapshot(state.snapshot(ProviderStatus::Available));
                    }
                    previous = Some(state);
                    force_publish = false;
                    unavailable = false;
                    if signal_rx.is_none() {
                        signal_rx = subscribe_signals();
                    }
                }
                Err(_) => {
                    if !unavailable {
                        let _ = bus.update_snapshot(
                            NetworkState::default().snapshot(ProviderStatus::Unavailable),
                        );
                        unavailable = true;
                    }
                    signal_rx = None;
                    thread::sleep(Duration::from_millis(500));
                }
            }
        } else {
            // Respond quickly to provider commands/signals without a 2 s
            // subprocess poll. Sleeping only affects this provider thread.
            thread::sleep(Duration::from_millis(25));
        }
    }
}

struct NetworkEvent {
    event_type: String,
    data: BTreeMap<String, Value>,
    snapshot: ProviderState,
}
impl ProviderEvent for NetworkEvent {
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

fn subscribe_signals() -> Option<mpsc::Receiver<()>> {
    let (tx, rx) = mpsc::channel();
    let mut rules = Vec::new();
    for service in [IWD_SERVICE, NETWORK1_SERVICE] {
        if let Ok(rule) = MatchRule::builder()
            .msg_type(zbus::message::Type::Signal)
            .sender(service)
        {
            rules.push(rule.build());
        }
    }
    if rules.is_empty() {
        return None;
    }
    thread::spawn(move || {
        let Ok(connection) = Connection::system() else {
            return;
        };
        let mut threads = Vec::new();
        for rule in rules {
            let tx = tx.clone();
            let connection = connection.clone();
            threads.push(thread::spawn(move || {
                let Ok(mut messages) =
                    MessageIterator::for_match_rule(rule, &connection, Some(64))
                else {
                    return;
                };
                while messages.next().is_some() {
                    if tx.send(()).is_err() {
                        break;
                    }
                }
            }));
        }
        for thread in threads {
            let _ = thread.join();
        }
    });
    Some(rx)
}

#[derive(Clone)]
struct PendingSecret {
    ssid: String,
    passphrase: String,
}

#[derive(Clone)]
struct IwdAgent {
    pending: Arc<Mutex<Option<PendingSecret>>>,
}

impl IwdAgent {
    fn new() -> Self {
        Self {
            pending: Arc::new(Mutex::new(None)),
        }
    }

    fn set(&self, ssid: String, passphrase: String) {
        *self
            .pending
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(PendingSecret { ssid, passphrase });
    }

    fn clear(&self) {
        *self
            .pending
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = None;
    }
}

#[zbus::interface(name = "net.connman.iwd.Agent")]
impl IwdAgent {
    fn request_passphrase(
        &self,
        _network: OwnedObjectPath,
        ssid: String,
    ) -> Result<String, zbus::fdo::Error> {
        let pending = self
            .pending
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        match pending.as_ref() {
            Some(secret) if secret.ssid == ssid => Ok(secret.passphrase.clone()),
            _ => Err(zbus::fdo::Error::Failed(
                "no passphrase is available for this network".into(),
            )),
        }
    }

    fn request_private_key_passphrase(
        &self,
        _network: OwnedObjectPath,
        _ssid: String,
    ) -> Result<String, zbus::fdo::Error> {
        Err(zbus::fdo::Error::Failed(
            "private-key passphrases are not cached by noxd".into(),
        ))
    }

    fn request_user_password(
        &self,
        _network: OwnedObjectPath,
        _ssid: String,
    ) -> Result<String, zbus::fdo::Error> {
        Err(zbus::fdo::Error::Failed(
            "802.1x credentials are not cached by noxd".into(),
        ))
    }

    fn cancel(&self, _reason: String) {
        self.clear();
    }

    fn release(&self) {
        self.clear();
    }
}

fn build_connection() -> io::Result<(Connection, IwdAgent)> {
    let agent = IwdAgent::new();
    let connection = zbus::blocking::connection::Builder::system()
        .map_err(io::Error::other)?
        .serve_at(IWD_AGENT_PATH, agent.clone())
        .map_err(io::Error::other)?
        .build()
        .map_err(io::Error::other)?;
    if let Ok(manager) = Proxy::new(
        &connection,
        IWD_SERVICE,
        IWD_ROOT,
        IWD_AGENT_MANAGER,
    ) {
        if let Ok(path) = OwnedObjectPath::try_from(IWD_AGENT_PATH) {
            let _: Result<(), _> = manager.call("RegisterAgent", &(path,));
        }
    }
    Ok((connection, agent))
}

fn manager_proxy<'a>(connection: &'a Connection, service: &'a str) -> zbus::Result<Proxy<'a>> {
    Proxy::new(connection, service, IWD_ROOT, OBJECT_MANAGER)
}

fn iwd_objects(connection: &Connection) -> zbus::Result<ManagedObjects> {
    manager_proxy(connection, IWD_SERVICE)?.call("GetManagedObjects", &())
}

fn string_property(properties: &HashMap<String, OwnedValue>, key: &str) -> Option<String> {
    properties
        .get(key)
        .and_then(|value| value.downcast_ref::<String>().ok())
}

fn bool_property(properties: &HashMap<String, OwnedValue>, key: &str) -> Option<bool> {
    properties
        .get(key)
        .and_then(|value| value.downcast_ref::<bool>().ok())
}

fn path_property(properties: &HashMap<String, OwnedValue>, key: &str) -> Option<String> {
    properties
        .get(key)
        .and_then(|value| value.try_clone().ok())
        .and_then(|value| OwnedObjectPath::try_from(value).ok())
        .map(|path| path.to_string())
}

fn station_path(objects: &ManagedObjects) -> Option<OwnedObjectPath> {
    objects
        .iter()
        .filter(|(_, interfaces)| interfaces.contains_key(IWD_STATION))
        .min_by_key(|(path, interfaces)| {
            let connected = interfaces
                .get(IWD_STATION)
                .and_then(|props| string_property(props, "State"))
                .map(|state| state == "connected")
                .unwrap_or(false);
            (!connected, path.to_string())
        })
        .map(|(path, _)| path.clone())
}

fn device_properties<'a>(
    objects: &'a ManagedObjects,
    station: &OwnedObjectPath,
) -> Option<&'a HashMap<String, OwnedValue>> {
    objects.get(station).and_then(|interfaces| interfaces.get(IWD_DEVICE))
}

struct NetworkRecord {
    path: String,
    ssid: String,
    kind: String,
    connected: bool,
    saved: bool,
}

fn collect_networks(
    objects: &ManagedObjects,
    station: &OwnedObjectPath,
    saved_names: &std::collections::HashSet<String>,
) -> Vec<NetworkRecord> {
    let station_path = station.as_str();
    objects
        .iter()
        .filter_map(|(path, interfaces)| {
            let properties = interfaces.get(IWD_NETWORK)?;
            let device = path_property(properties, "Device").unwrap_or_default();
            if !device.is_empty() && device != station_path {
                return None;
            }
            let ssid = string_property(properties, "Name")?;
            Some(NetworkRecord {
                path: path.to_string(),
                ssid: ssid.clone(),
                kind: string_property(properties, "Type").unwrap_or_else(|| "psk".into()),
                connected: bool_property(properties, "Connected").unwrap_or(false),
                saved: saved_names.contains(&ssid),
            })
        })
        .collect()
}

fn known_networks(objects: &ManagedObjects) -> HashMap<String, String> {
    objects
        .iter()
        .filter_map(|(path, interfaces)| {
            let properties = interfaces.get(IWD_KNOWN)?;
            let name = string_property(properties, "Name")?;
            Some((name, path.to_string()))
        })
        .collect()
}

pub fn strength_from_dbm(raw: i16) -> u8 {
    let dbm = f64::from(raw) / 100.0;
    (dbm + 100.0).round().clamp(0.0, 100.0) as u8
}

fn iwd_summary(connection: &Connection) -> zbus::Result<(NetworkState, Option<String>)> {
    let objects = iwd_objects(connection)?;
    let station = station_path(&objects);
    let mut state = NetworkState {
        connectivity_check_available: true,
        connectivity_check_enabled: true,
        networking_enabled: true,
        metered: "unknown".into(),
        ..Default::default()
    };
    let Some(station_path) = station else {
        return Ok((state, None));
    };
    let station_proxy = Proxy::new(
        connection,
        IWD_SERVICE,
        station_path.as_str(),
        IWD_STATION,
    )?;
    let station_state: String = station_proxy.get_property("State").unwrap_or_default();
    let connected_path = station_proxy
        .get_property::<OwnedObjectPath>("ConnectedNetwork")
        .ok()
        .map(|path| path.to_string())
        .filter(|path| path != "/");
    let interface = device_properties(&objects, &station_path)
        .and_then(|props| string_property(props, "Name"));
    let device_powered = device_properties(&objects, &station_path)
        .and_then(|props| bool_property(props, "Powered"));
    let adapter_powered = device_properties(&objects, &station_path)
        .and_then(|props| path_property(props, "Adapter"))
        .and_then(|adapter| {
            objects
                .get(&OwnedObjectPath::try_from(adapter).ok()?)
                .and_then(|interfaces| interfaces.get(IWD_ADAPTER))
                .and_then(|props| bool_property(props, "Powered"))
        });
    state.wifi_enabled = adapter_powered.or(device_powered);
    state.wifi_hardware_enabled = state.wifi_enabled;

    let known = known_networks(&objects);
    let saved_names: std::collections::HashSet<String> = known.keys().cloned().collect();
    let networks = collect_networks(&objects, &station_path, &saved_names);
    let network_map: HashMap<String, &NetworkRecord> =
        networks.iter().map(|net| (net.path.clone(), net)).collect();

    let ordered: Vec<(OwnedObjectPath, i16)> = station_proxy
        .call("GetOrderedNetworks", &())
        .unwrap_or_default();
    let mut ordered_paths = std::collections::HashSet::new();
    let mut available_wifi = Vec::new();
    for (path, dbm) in &ordered {
        let key = path.to_string();
        ordered_paths.insert(key.clone());
        let Some(network) = network_map.get(&key) else {
            continue;
        };
        let strength = strength_from_dbm(*dbm);
        available_wifi.push(json!({
            "ssid": network.ssid,
            "strength": strength,
            "security": network.kind,
            "secure": network.kind != "open",
            "saved": network.saved,
            "connected": network.connected || connected_path.as_deref() == Some(network.path.as_str()),
        }));
    }
    for network in &networks {
        if ordered_paths.contains(&network.path) {
            continue;
        }
        available_wifi.push(json!({
            "ssid": network.ssid,
            "strength": 0,
            "security": network.kind,
            "secure": network.kind != "open",
            "saved": network.saved,
            "connected": network.connected || connected_path.as_deref() == Some(network.path.as_str()),
        }));
    }
    state.available_wifi = available_wifi;
    let connected_network = connected_path
        .as_deref()
        .and_then(|path| network_map.get(path).copied())
        .or_else(|| networks.iter().find(|network| network.connected));
    if let Some(network) = connected_network {
        state.connected_ssid = Some(network.ssid.clone());
        state.signal_strength = ordered
            .iter()
            .find(|(path, _)| path.as_str() == network.path)
            .map(|(_, dbm)| strength_from_dbm(*dbm))
            .or(Some(0));
    }

    let link = interface
        .as_deref()
        .and_then(|name| networkd_link_state(connection, name).ok());
    if let Some(link) = link {
        state.connectivity = link.connectivity.clone();
        state.nm_state = if link.online || link.routable {
            "connected".into()
        } else {
            "disconnected".into()
        };
        state.ipv4 = link.ipv4.clone();
        state.ipv6 = link.ipv6.clone();
    }
    if state.connected_ssid.is_some() || station_state == "connected" {
        state.connectivity = if state.connectivity == "none" || state.connectivity.is_empty() {
            "full".into()
        } else {
            state.connectivity.clone()
        };
    }
    if let Some(ssid) = state.connected_ssid.clone() {
        let online = state.connectivity == "full" || state.nm_state == "connected";
        state.active_connection = Some(json!({
            "id": ssid,
            "uuid": ssid,
            "type": "wifi",
            "state": if online { "connected" } else { "connecting" },
            "vpn": false,
            "default": online,
            "interface": interface.clone().unwrap_or_default(),
            "ipv4": state.ipv4,
            "ipv6": state.ipv6,
        }));
    }
    if state.ethernet.is_empty() {
        state.ethernet = ethernet_links(connection).unwrap_or_default();
    }
    Ok((state, interface))
}

#[derive(Default)]
struct LinkState {
    connectivity: String,
    online: bool,
    routable: bool,
    ipv4: Vec<String>,
    ipv6: Vec<String>,
}

fn networkd_link_state(connection: &Connection, interface: &str) -> zbus::Result<LinkState> {
    let manager = Proxy::new(
        connection,
        NETWORK1_SERVICE,
        NETWORK1_PATH,
        NETWORK1_MANAGER,
    )?;
    let (_index, path): (i32, OwnedObjectPath) =
        manager.call("GetLinkByName", &(interface,))?;
    let link = Proxy::new(
        connection,
        NETWORK1_SERVICE,
        path.as_str(),
        NETWORK1_LINK,
    )?;
    let online_state: String = link.get_property("OnlineState").unwrap_or_default();
    let operational_state: String = link.get_property("OperationalState").unwrap_or_default();
    let address_state: String = link.get_property("AddressState").unwrap_or_default();
    let online = online_state == "online";
    let routable = operational_state == "routable" || address_state == "routable";
    let connectivity = if online && routable {
        "full"
    } else if routable || online_state == "partial" {
        "limited"
    } else {
        "none"
    };
    let (ipv4, ipv6) = interface_addresses(interface).unwrap_or_default();
    Ok(LinkState {
        connectivity: connectivity.into(),
        online,
        routable,
        ipv4,
        ipv6,
    })
}

fn ethernet_links(connection: &Connection) -> zbus::Result<Vec<Value>> {
    let manager = Proxy::new(
        connection,
        NETWORK1_SERVICE,
        NETWORK1_PATH,
        NETWORK1_MANAGER,
    )?;
    let links: Vec<(i32, String, OwnedObjectPath)> = manager.call("ListLinks", &())?;
    let mut ethernet = Vec::new();
    for (_index, name, path) in links {
        if name.starts_with("wl") || name == "lo" {
            continue;
        }
        if let Ok(link) = Proxy::new(connection, NETWORK1_SERVICE, path.as_str(), NETWORK1_LINK) {
            let operational: String = link.get_property("OperationalState").unwrap_or_default();
            let carrier: String = link.get_property("CarrierState").unwrap_or_default();
            if operational != "routable" && carrier == "no-carrier" {
                continue;
            }
            ethernet.push(json!({
                "interface": name,
                "state": operational,
                "carrier": carrier == "carrier",
            }));
        }
    }
    Ok(ethernet)
}

struct IfAddrsGuard(*mut libc::ifaddrs);
impl Drop for IfAddrsGuard {
    fn drop(&mut self) {
        unsafe { libc::freeifaddrs(self.0) };
    }
}

fn prefix_bits(bytes: &[u8]) -> u8 {
    bytes
        .iter()
        .map(|byte| byte.count_ones() as u8)
        .sum::<u8>()
}

pub fn interface_addresses(interface: &str) -> io::Result<(Vec<String>, Vec<String>)> {
    let mut raw: *mut libc::ifaddrs = std::ptr::null_mut();
    if unsafe { libc::getifaddrs(&mut raw) } != 0 {
        return Err(io::Error::last_os_error());
    }
    if raw.is_null() {
        return Ok((Vec::new(), Vec::new()));
    }
    let _guard = IfAddrsGuard(raw);
    let mut ipv4 = Vec::new();
    let mut ipv6 = Vec::new();
    let mut current = raw;
    while !current.is_null() {
        let entry = unsafe { &*current };
        if !entry.ifa_name.is_null() && !entry.ifa_addr.is_null() {
            let name = unsafe { CStr::from_ptr(entry.ifa_name) }
                .to_string_lossy();
            if name == interface {
                let family = unsafe { (*entry.ifa_addr).sa_family as i32 };
                if family == libc::AF_INET {
                    let addr = unsafe { &*(entry.ifa_addr as *const libc::sockaddr_in) };
                    let host = std::net::Ipv4Addr::from(addr.sin_addr.s_addr.to_ne_bytes());
                    let prefix = if entry.ifa_netmask.is_null() {
                        32
                    } else {
                        let mask = unsafe { &*(entry.ifa_netmask as *const libc::sockaddr_in) };
                        prefix_bits(&mask.sin_addr.s_addr.to_ne_bytes())
                    };
                    ipv4.push(format!("{host}/{prefix}"));
                } else if family == libc::AF_INET6 {
                    let addr = unsafe { &*(entry.ifa_addr as *const libc::sockaddr_in6) };
                    let host = std::net::Ipv6Addr::from(addr.sin6_addr.s6_addr);
                    let prefix = if entry.ifa_netmask.is_null() {
                        128
                    } else {
                        let mask = unsafe { &*(entry.ifa_netmask as *const libc::sockaddr_in6) };
                        prefix_bits(&mask.sin6_addr.s6_addr)
                    };
                    ipv6.push(format!("{host}/{prefix}"));
                }
            }
        }
        current = entry.ifa_next;
    }
    Ok((ipv4, ipv6))
}

fn read_snapshot(connection: Option<&Connection>) -> io::Result<NetworkState> {
    let fallback;
    let connection = match connection {
        Some(connection) => connection,
        None => {
            fallback = Connection::system().map_err(io::Error::other)?;
            &fallback
        }
    };
    let (state, _interface) = iwd_summary(connection).map_err(io::Error::other)?;
    Ok(state)
}

fn execute(connection: &Connection, agent: &IwdAgent, command: &CommandRequest) -> io::Result<()> {
    if let CommandRequest::VpnSetEnabled { .. } = command {
        return Err(io::Error::new(
            io::ErrorKind::Unsupported,
            "VPN control is not provided by iwd; use the system VPN manager",
        ));
    }
    let objects = iwd_objects(connection).map_err(|error| io::Error::other(error.to_string()))?;
    let station = station_path(&objects).ok_or_else(|| {
        io::Error::new(io::ErrorKind::NotFound, "no iwd station available")
    })?;
    match command {
        CommandRequest::WifiSetEnabled(enabled) => {
            let adapter_path = device_properties(&objects, &station)
                .and_then(|props| path_property(props, "Adapter"))
                .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "no iwd adapter available"))?;
            let adapter = Proxy::new(connection, IWD_SERVICE, adapter_path.as_str(), IWD_ADAPTER)
                .map_err(|error| io::Error::other(error.to_string()))?;
            adapter
                .set_property("Powered", *enabled)
                .map_err(|error| io::Error::other(error.to_string()))
        }
        CommandRequest::Refresh => {
            let station_proxy = Proxy::new(
                connection,
                IWD_SERVICE,
                station.as_str(),
                IWD_STATION,
            )
            .map_err(|error| io::Error::other(error.to_string()))?;
            let _: () = station_proxy
                .call("Scan", &())
                .map_err(|error| io::Error::other(error.to_string()))?;
            Ok(())
        }
        CommandRequest::ConnectSaved(ssid) => connect_network(connection, &objects, &station, ssid),
        CommandRequest::Connect { ssid, passphrase } => {
            if passphrase.is_empty() {
                connect_network(connection, &objects, &station, ssid)
            } else {
                agent.set(ssid.clone(), passphrase.clone());
                let result = connect_network(connection, &objects, &station, ssid);
                agent.clear();
                result
            }
        }
        CommandRequest::Forget(ssid) => {
            let known = known_networks(&objects);
            let path = known
                .get(ssid)
                .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "network is not saved"))?;
            let proxy = Proxy::new(connection, IWD_SERVICE, path.as_str(), IWD_KNOWN)
                .map_err(|error| io::Error::other(error.to_string()))?;
            let _: () = proxy
                .call("Forget", &())
                .map_err(|error| io::Error::other(error.to_string()))?;
            Ok(())
        }
        CommandRequest::DisconnectWifi => {
            let station_proxy = Proxy::new(
                connection,
                IWD_SERVICE,
                station.as_str(),
                IWD_STATION,
            )
            .map_err(|error| io::Error::other(error.to_string()))?;
            let _: () = station_proxy
                .call("Disconnect", &())
                .map_err(|error| io::Error::other(error.to_string()))?;
            Ok(())
        }
        CommandRequest::VpnSetEnabled { .. } => unreachable!(),
    }
}

fn connect_network(
    connection: &Connection,
    objects: &ManagedObjects,
    station: &OwnedObjectPath,
    ssid: &str,
) -> io::Result<()> {
    let network = objects
        .iter()
        .find_map(|(path, interfaces)| {
            let props = interfaces.get(IWD_NETWORK)?;
            (string_property(props, "Name").as_deref() == Some(ssid)).then(|| path.clone())
        })
        .ok_or_else(|| {
            io::Error::new(
                io::ErrorKind::NotFound,
                "network is not visible; scan and try again",
            )
        })?;
    let _ = station;
    let proxy = Proxy::new(connection, IWD_SERVICE, network.as_str(), IWD_NETWORK)
        .map_err(|error| io::Error::other(error.to_string()))?;
    let _: () = proxy
        .call("Connect", &())
        .map_err(|error| io::Error::other(format!("iwd rejected the network connection: {error}")))?;
    Ok(())
}

fn action_name(command: &CommandRequest) -> &'static str {
    match command {
        CommandRequest::WifiSetEnabled(_) => "wifi_power",
        CommandRequest::ConnectSaved(_) | CommandRequest::Connect { .. } => "connect",
        CommandRequest::Forget(_) => "forget",
        CommandRequest::DisconnectWifi => "disconnect",
        CommandRequest::Refresh => "refresh",
        CommandRequest::VpnSetEnabled { .. } => "vpn",
    }
}

fn action_ssid(command: &CommandRequest) -> Option<&str> {
    match command {
        CommandRequest::ConnectSaved(ssid)
        | CommandRequest::Connect { ssid, .. }
        | CommandRequest::Forget(ssid) => Some(ssid),
        _ => None,
    }
}

fn action_error_code(message: &str) -> &'static str {
    let message = message.to_ascii_lowercase();
    if message.contains("credential")
        || message.contains("passphrase")
        || message.contains("password")
        || message.contains("authentication")
    {
        "credentials_rejected"
    } else if message.contains("no iwd station")
        || message.contains("adapter")
        || message.contains("device not found")
    {
        "adapter_unavailable"
    } else if message.contains("timeout") || message.contains("timed out") {
        "timeout"
    } else if message.contains("not found") || message.contains("network") {
        "network_unavailable"
    } else {
        "action_failed"
    }
}

fn user_action_error(message: &str) -> &'static str {
    match action_error_code(message) {
        "credentials_rejected" => "Wi‑Fi password was rejected. Check it and try again.",
        "adapter_unavailable" => "The Wi‑Fi adapter is unavailable.",
        "timeout" => "The Wi‑Fi connection timed out. Try again.",
        "network_unavailable" => "That network is no longer available. Rescan and try again.",
        _ => "The Wi‑Fi action failed. Try again.",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_contains_required_network_fields() {
        let state = NetworkState {
            connectivity: "portal".into(),
            connected_ssid: Some("Cafe".into()),
            signal_strength: Some(72),
            metered: "metered".into(),
            ..Default::default()
        };
        let snapshot = state.snapshot(ProviderStatus::Available);
        assert_eq!(snapshot.data["connectivity"], json!("portal"));
        assert_eq!(snapshot.data["connected_ssid"], json!("Cafe"));
        assert_eq!(snapshot.data["signal_strength"], json!(72));
    }

    #[test]
    fn dbm_strength_maps_to_percentage() {
        assert_eq!(strength_from_dbm(-3700), 63);
        assert_eq!(strength_from_dbm(-5100), 49);
        assert_eq!(strength_from_dbm(-9500), 5);
        assert_eq!(strength_from_dbm(0), 100);
    }

    #[test]
    fn classifies_connection_errors_without_exposing_credentials() {
        assert_eq!(
            action_error_code("iwd rejected the Wi-Fi credentials: authentication failed"),
            "credentials_rejected"
        );
        assert_eq!(
            user_action_error("iwd rejected the Wi-Fi credentials: secret-passphrase"),
            "Wi‑Fi password was rejected. Check it and try again."
        );
        assert!(!user_action_error("password=secret-passphrase").contains("secret-passphrase"));
    }

    #[test]
    fn loopback_interface_has_addresses() {
        let (ipv4, ipv6) = interface_addresses("lo").unwrap_or_default();
        assert!(
            ipv4.iter().any(|addr| addr.starts_with("127.")),
            "expected 127.0.0.0/8 on lo, got {ipv4:?} / {ipv6:?}"
        );
    }

    #[test]
    fn no_shell_commands_are_used_for_network_state() {
        // Guardrail: state and actions stay on D-Bus / libc, never a CLI.
        let source = include_str!("network.rs");
        let process_spawn = ["Command", "::", "new"].concat();
        let iwd_cli = ["iw", "ctl"].concat();
        assert!(!source.contains(&process_spawn));
        assert!(!source.contains(&iwd_cli));
    }
}
