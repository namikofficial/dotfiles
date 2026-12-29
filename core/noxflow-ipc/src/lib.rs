//! The versioned JSON contract shared by noxd, noxctl, and Quickshell.
//!
//! The Unix socket transport uses UTF-8 newline-delimited JSON (NDJSON): every
//! request and response is one compact JSON object terminated by `\\n`.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

pub const PROTOCOL_VERSION: u32 = 1;
pub const SUPPORTED_PROTOCOL_VERSIONS: &[u32] = &[PROTOCOL_VERSION];
pub const SOCKET_DIRECTORY: &str = "noxflow";
pub const SOCKET_NAME: &str = "noxd.sock";
/// Synthetic event emitted to a subscriber whose bounded queue overflowed.
pub const SUBSCRIPTION_LAGGED_EVENT: &str = "subscription_lagged";
/// Provider label carried by synthetic lag notices (not a registered provider).
pub const SUBSCRIPTION_LAGGED_PROVIDER: &str = "subscription";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct RequestEnvelope {
    #[serde(rename = "version")]
    pub protocol_version: u32,
    #[serde(rename = "id")]
    pub request_id: String,
    #[serde(flatten)]
    pub request: Request,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "method", content = "params", rename_all = "snake_case")]
pub enum Request {
    Ping,
    GetVersion,
    GetState,
    GetProviderState {
        provider: String,
    },
    Subscribe {
        providers: Vec<String>,
        event_types: Vec<String>,
    },
    Unsubscribe {
        subscription_id: String,
    },
    SetSetting {
        key: String,
        value: Value,
    },
    GetSetting {
        key: String,
    },
    GetSettings,
    RunAction {
        action: Action,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Action {
    WorkspaceFocus {
        workspace: String,
    },
    WorkspaceCycle {
        delta: i16,
    },
    Lock,
    Suspend,
    Reboot,
    PowerOff,
    RefreshProviders,
    SetProfile {
        profile: String,
    },
    AudioSetVolume {
        target: AudioTarget,
        volume: u8,
    },
    AudioAdjustVolume {
        target: AudioTarget,
        delta: i16,
    },
    AudioToggleMute {
        target: AudioTarget,
    },
    AudioSetStreamVolume {
        id: u32,
        volume: u8,
    },
    AudioSetDefault {
        target: AudioTarget,
        selector: String,
    },
    BrightnessSet {
        percentage: u8,
    },
    BrightnessAdjust {
        delta: i16,
    },
    PowerProfileSet {
        profile: String,
    },
    PowerSetChargeLimit {
        percent: u8,
    },
    NetworkWifiSetEnabled {
        enabled: bool,
    },
    NetworkConnectSaved {
        ssid: String,
    },
    NetworkConnect {
        ssid: String,
        passphrase: String,
    },
    NetworkForget {
        ssid: String,
    },
    NetworkDisconnectWifi,
    NetworkRefresh,
    NetworkVpnSetEnabled {
        uuid: String,
        enabled: bool,
    },
    BluetoothSetPowered {
        powered: bool,
    },
    BluetoothSetDiscovering {
        discovering: bool,
    },
    BluetoothConnect {
        device_id: String,
    },
    BluetoothPair {
        device_id: String,
    },
    BluetoothDisconnect {
        device_id: String,
    },
    BluetoothPairingResponse {
        request_id: String,
        accepted: bool,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        passkey: Option<String>,
    },
    BluetoothCancelPairing {
        request_id: String,
    },
    BluetoothSetTrusted {
        device_id: String,
        trusted: bool,
    },
    MediaPlay,
    MediaPause,
    MediaPlayPause,
    MediaPrevious,
    MediaNext,
    MediaSeek {
        offset_us: i64,
    },
    MediaSelectPlayer {
        player: String,
    },
    IslandTestVolume {
        volume: u8,
    },
    IslandTestOutputMute {
        muted: bool,
    },
    IslandTestInputMute {
        muted: bool,
    },
    IslandTestBrightness {
        percentage: u8,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum AudioTarget {
    Output,
    Input,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ResponseEnvelope {
    #[serde(rename = "version")]
    pub protocol_version: u32,
    #[serde(rename = "id")]
    pub request_id: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub result: Option<Response>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<IpcError>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "type", content = "data", rename_all = "snake_case")]
pub enum Response {
    Pong,
    Version(VersionInfo),
    State(State),
    ProviderState(ProviderState),
    Subscription(Subscription),
    SettingUpdated(SettingUpdated),
    Setting(SettingValue),
    Settings(SettingsMap),
    ActionAccepted(ActionAccepted),
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct VersionInfo {
    pub daemon_version: String,
    pub protocol_version: u32,
    pub supported_protocol_versions: Vec<u32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct State {
    pub timestamp: u64,
    #[serde(default)]
    pub providers: BTreeMap<String, ProviderState>,
    #[serde(default)]
    pub settings: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ProviderState {
    pub provider: String,
    pub status: ProviderStatus,
    #[serde(default)]
    pub data: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum ProviderStatus {
    Available,
    Unavailable,
    Degraded,
    Pending,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Subscription {
    pub subscription_id: String,
    pub stream_id: String,
    pub sequence: u64,
    #[serde(default)]
    pub snapshots: BTreeMap<String, ProviderState>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SettingUpdated {
    pub key: String,
    pub value: Value,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ActionAccepted {
    pub action: Action,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SettingValue {
    pub key: String,
    pub value: Value,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct SettingsMap {
    pub settings: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct EventEnvelope {
    #[serde(rename = "version")]
    pub protocol_version: u32,
    pub timestamp: u64,
    pub stream_id: String,
    pub sequence: u64,
    pub provider: String,
    pub event_type: String,
    pub schema_version: u32,
    #[serde(default)]
    pub data: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct IpcError {
    pub code: ErrorCode,
    pub message: String,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub details: BTreeMap<String, String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum ErrorCode {
    InvalidRequest,
    UnsupportedProtocolVersion,
    UnknownMethod,
    InvalidParams,
    UnknownProvider,
    UnknownSetting,
    UnknownAction,
    Unsupported,
    NotSubscribed,
    LimitExceeded,
    SubscriptionLagged,
    Internal,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DecodeError {
    InvalidJson(String),
    MissingRequestId,
    UnsupportedProtocolVersion { request_id: String, requested: u32 },
    InvalidRequest(String),
}

pub fn decode_request(input: &str) -> Result<RequestEnvelope, DecodeError> {
    let value: Value =
        serde_json::from_str(input).map_err(|error| DecodeError::InvalidJson(error.to_string()))?;
    let request_id = value
        .get("id")
        .and_then(Value::as_str)
        .ok_or(DecodeError::MissingRequestId)?
        .to_owned();
    let requested_version = value
        .get("version")
        .and_then(Value::as_u64)
        .ok_or_else(|| DecodeError::InvalidRequest("missing version".into()))?;
    let Ok(version) = u32::try_from(requested_version) else {
        return Err(DecodeError::InvalidRequest(format!(
            "protocol version {requested_version} exceeds u32::MAX"
        )));
    };
    if !SUPPORTED_PROTOCOL_VERSIONS.contains(&version) {
        return Err(DecodeError::UnsupportedProtocolVersion {
            request_id,
            requested: version,
        });
    }
    serde_json::from_value(value).map_err(|error| DecodeError::InvalidRequest(error.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn request_round_trips() {
        let envelope = RequestEnvelope {
            protocol_version: 1,
            request_id: "req-7".into(),
            request: Request::RunAction {
                action: Action::Lock,
            },
        };
        let json = serde_json::to_string(&envelope).unwrap();
        assert_eq!(decode_request(&json).unwrap(), envelope);
    }

    #[test]
    fn workspace_actions_round_trip() {
        for action in [
            Action::WorkspaceFocus {
                workspace: "3".into(),
            },
            Action::WorkspaceCycle { delta: -1 },
        ] {
            let envelope = RequestEnvelope {
                protocol_version: 1,
                request_id: "workspace-1".into(),
                request: Request::RunAction { action },
            };
            let json = serde_json::to_string(&envelope).unwrap();
            assert_eq!(decode_request(&json).unwrap(), envelope);
        }
    }

    #[test]
    fn power_profile_action_round_trips() {
        let envelope = RequestEnvelope {
            protocol_version: 1,
            request_id: "power-1".into(),
            request: Request::RunAction {
                action: Action::PowerProfileSet {
                    profile: "performance".into(),
                },
            },
        };
        let json = serde_json::to_string(&envelope).unwrap();
        assert_eq!(decode_request(&json).unwrap(), envelope);
    }

    #[test]
    fn power_charge_limit_action_round_trips() {
        let envelope = RequestEnvelope {
            protocol_version: 1,
            request_id: "power-limit-1".into(),
            request: Request::RunAction {
                action: Action::PowerSetChargeLimit { percent: 80 },
            },
        };
        let json = serde_json::to_string(&envelope).unwrap();
        assert_eq!(decode_request(&json).unwrap(), envelope);
    }

    #[test]
    fn network_actions_round_trip() {
        let envelope = RequestEnvelope {
            protocol_version: 1,
            request_id: "network-1".into(),
            request: Request::RunAction {
                action: Action::NetworkVpnSetEnabled {
                    uuid: "01234567-89ab-cdef-0123-456789abcdef".into(),
                    enabled: false,
                },
            },
        };
        let json = serde_json::to_string(&envelope).unwrap();
        assert_eq!(decode_request(&json).unwrap(), envelope);
    }

    #[test]
    fn iwd_network_actions_round_trip() {
        let actions = [
            Action::NetworkConnectSaved {
                ssid: "Saved Home Wi-Fi".into(),
            },
            Action::NetworkConnect {
                ssid: "Phone Hotspot".into(),
                passphrase: "secret-password".into(),
            },
            Action::NetworkForget {
                ssid: "Old Network".into(),
            },
        ];
        for action in actions {
            let envelope = RequestEnvelope {
                protocol_version: 1,
                request_id: "network-iwd".into(),
                request: Request::RunAction { action },
            };
            let json = serde_json::to_string(&envelope).unwrap();
            assert_eq!(decode_request(&json).unwrap(), envelope);
        }
    }

    #[test]
    fn bluetooth_actions_round_trip() {
        let envelope = RequestEnvelope {
            protocol_version: 1,
            request_id: "bluetooth-1".into(),
            request: Request::RunAction {
                action: Action::BluetoothSetTrusted {
                    device_id: "AA:BB:CC:DD:EE:FF".into(),
                    trusted: true,
                },
            },
        };
        let json = serde_json::to_string(&envelope).unwrap();
        assert_eq!(decode_request(&json).unwrap(), envelope);
    }

    #[test]
    fn unknown_fields_are_ignored() {
        let request =
            decode_request(r#"{"version":1,"id":"1","method":"ping","future":true}"#).unwrap();
        assert_eq!(request.request, Request::Ping);
    }

    #[test]
    fn unsupported_version_is_detected() {
        assert_eq!(
            decode_request(r#"{"version":99,"id":"abc","method":"ping"}"#),
            Err(DecodeError::UnsupportedProtocolVersion {
                request_id: "abc".into(),
                requested: 99
            })
        );
    }

    #[test]
    fn version_above_u32_max_is_rejected_without_truncation() {
        // u32::MAX + 1 used to truncate to 0 and u32::MAX + 2 to version 1.
        for raw in [u64::from(u32::MAX) + 1, u64::from(u32::MAX) + 2, u64::MAX] {
            let payload = format!(r#"{{"version":{raw},"id":"huge","method":"ping"}}"#);
            match decode_request(&payload) {
                Err(DecodeError::InvalidRequest(message)) => {
                    assert!(message.contains("exceeds u32::MAX"), "{message}");
                }
                other => panic!("version {raw} must be rejected, got {other:?}"),
            }
        }
    }

    #[test]
    fn response_references_request_id() {
        let response = ResponseEnvelope {
            protocol_version: 1,
            request_id: "req-1".into(),
            result: Some(Response::Pong),
            error: None,
        };
        let json = serde_json::to_value(response).unwrap();
        assert_eq!(json["id"], "req-1");
        assert_eq!(json["result"]["type"], "pong");
    }

    #[test]
    fn event_contains_required_metadata() {
        let event = EventEnvelope {
            protocol_version: 1,
            timestamp: 123,
            stream_id: "test-stream".into(),
            sequence: 1,
            provider: "audio".into(),
            event_type: "volume_changed".into(),
            schema_version: 1,
            data: BTreeMap::new(),
        };
        let json = serde_json::to_value(event).unwrap();
        assert_eq!(json["timestamp"], 123);
        assert_eq!(json["provider"], "audio");
        assert_eq!(json["event_type"], "volume_changed");
    }

    #[test]
    fn island_test_actions_round_trip() {
        for action in [
            Action::IslandTestVolume { volume: 42 },
            Action::IslandTestOutputMute { muted: true },
            Action::IslandTestInputMute { muted: false },
            Action::IslandTestBrightness { percentage: 73 },
        ] {
            let envelope = RequestEnvelope {
                protocol_version: 1,
                request_id: "island-test".into(),
                request: Request::RunAction { action },
            };
            let json = serde_json::to_string(&envelope).unwrap();
            assert_eq!(decode_request(&json).unwrap(), envelope);
        }
    }

    #[test]
    fn bluetooth_pairing_actions_round_trip() {
        for action in [
            Action::BluetoothPair {
                device_id: "AA:BB:CC:DD:EE:FF".into(),
            },
            Action::BluetoothPairingResponse {
                request_id: "pair-1".into(),
                accepted: true,
                passkey: Some("123456".into()),
            },
            Action::BluetoothCancelPairing {
                request_id: "pair-1".into(),
            },
        ] {
            let envelope = RequestEnvelope {
                protocol_version: PROTOCOL_VERSION,
                request_id: "bluetooth-pairing-test".into(),
                request: Request::RunAction { action },
            };
            let json = serde_json::to_string(&envelope).unwrap();
            assert_eq!(decode_request(&json).unwrap(), envelope);
        }
    }

    /// Every payload shape the QML actually sends must decode.
    ///
    /// `shell/noxflow/tests/test_action_contract.js` checks that each action
    /// *name* exists. This checks the *shape*: a mistyped or missing field
    /// (`brightness_set` carrying `value` instead of `percentage`, say) makes
    /// serde reject the whole request, so the button does nothing and the name
    /// check still passes.
    ///
    /// The values below are the literal shapes found at the `runAction({...})`
    /// call sites, with runtime expressions replaced by a representative value.
    #[test]
    fn qml_payload_shapes_decode() {
        let payloads = [
            r#"{"audio_toggle_mute":{"target":"output"}}"#,
            r#"{"audio_toggle_mute":{"target":"input"}}"#,
            r#"{"audio_adjust_volume":{"target":"output","delta":5}}"#,
            r#"{"audio_set_volume":{"target":"output","volume":40}}"#,
            r#"{"audio_set_volume":{"target":"input","volume":100}}"#,
            r#"{"audio_set_stream_volume":{"id":42,"volume":65}}"#,
            r#"{"audio_set_default":{"target":"output","selector":"Built-in Audio Analog Stereo"}}"#,
            r#"{"audio_set_default":{"target":"input","selector":"Built-in Audio Analog Stereo"}}"#,
            // The bar sends `percentage`; the plan's item 1.7 rewrote the OCR
            // path, but a rename here would silently break the brightness OSD.
            r#"{"brightness_set":{"percentage":50}}"#,
            r#"{"brightness_adjust":{"delta":-5}}"#,
            r#"{"network_wifi_set_enabled":{"enabled":true}}"#,
            r#"{"network_vpn_set_enabled":{"uuid":"vpn-1","enabled":true}}"#,
            r#"{"network_forget":{"ssid":"Airtel_shub_5G"}}"#,
            r#"{"network_refresh":{}}"#,
            r#"{"power_profile_set":{"profile":"performance"}}"#,
            r#"{"lock":{}}"#,
            r#"{"suspend":{}}"#,
            r#"{"reboot":{}}"#,
            r#"{"power_off":{}}"#,
            r#"{"media_next":{}}"#,
            r#"{"media_previous":{}}"#,
            r#"{"media_play_pause":{}}"#,
            r#"{"refresh_providers":{}}"#,
            r#"{"bluetooth_connect":{"device_id":"AA:BB:CC:DD:EE:FF"}}"#,
            r#"{"bluetooth_disconnect":{"device_id":"AA:BB:CC:DD:EE:FF"}}"#,
            r#"{"bluetooth_pair":{"device_id":"AA:BB:CC:DD:EE:FF"}}"#,
            r#"{"bluetooth_set_powered":{"powered":true}}"#,
            r#"{"bluetooth_set_discovering":{"discovering":false}}"#,
            r#"{"bluetooth_cancel_pairing":{"request_id":"pair-1"}}"#,
            r#"{"bluetooth_pairing_response":{"request_id":"pair-1","accepted":true}}"#,
        ];

        for body in payloads {
            let payload = format!(
                r#"{{"version":1,"id":"shape","method":"run_action","params":{{"action":{body}}}}}"#
            );
            decode_request(&payload).unwrap_or_else(|e| panic!("{body} must decode: {e:?}"));
        }
    }

    /// The unit-variant actions the bar sends must decode in both forms.
    ///
    /// A live probe showed noxd accepts `{"media_next":{}}` and the bare string
    /// `"media_next"` equally; an audit had claimed the object form was
    /// rejected. Both are pinned here so that claim cannot come back.
    #[test]
    fn unit_variant_actions_decode_in_both_forms() {
        for name in [
            "lock",
            "suspend",
            "reboot",
            "power_off",
            "media_next",
            "media_previous",
            "media_play_pause",
            "refresh_providers",
            "network_refresh",
        ] {
            let object = format!(
                r#"{{"version":1,"id":"unit","method":"run_action","params":{{"action":{{"{name}":{{}}}}}}}}"#
            );
            decode_request(&object)
                .unwrap_or_else(|e| panic!("object form of {name} must decode: {e:?}"));

            let string = format!(
                r#"{{"version":1,"id":"unit","method":"run_action","params":{{"action":"{name}"}}}}"#
            );
            decode_request(&string)
                .unwrap_or_else(|e| panic!("string form of {name} must decode: {e:?}"));
        }
    }

    #[test]
    fn unit_variant_action_string_wire_frames_decode() {
        let cases = [
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"lock"}}"#,
                Action::Lock,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"suspend"}}"#,
                Action::Suspend,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"reboot"}}"#,
                Action::Reboot,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"power_off"}}"#,
                Action::PowerOff,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"refresh_providers"}}"#,
                Action::RefreshProviders,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"media_play_pause"}}"#,
                Action::MediaPlayPause,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"media_next"}}"#,
                Action::MediaNext,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"media_previous"}}"#,
                Action::MediaPrevious,
            ),
            (
                r#"{"version":1,"id":"wire","method":"run_action","params":{"action":"network_refresh"}}"#,
                Action::NetworkRefresh,
            ),
        ];
        for (wire, action) in cases {
            let decoded = decode_request(wire).unwrap_or_else(|e| panic!("{wire}: {e:?}"));
            assert_eq!(
                decoded,
                RequestEnvelope {
                    protocol_version: PROTOCOL_VERSION,
                    request_id: "wire".into(),
                    request: Request::RunAction { action },
                }
            );
        }
    }

    #[test]
    fn audio_set_stream_volume_round_trips() {
        let envelope = RequestEnvelope {
            protocol_version: PROTOCOL_VERSION,
            request_id: "stream-volume-1".into(),
            request: Request::RunAction {
                action: Action::AudioSetStreamVolume { id: 42, volume: 65 },
            },
        };
        let json = serde_json::to_string(&envelope).unwrap();
        assert_eq!(
            serde_json::to_value(&envelope).unwrap()["params"]["action"]["audio_set_stream_volume"],
            serde_json::json!({ "id": 42, "volume": 65 })
        );
        assert_eq!(decode_request(&json).unwrap(), envelope);
    }

    #[test]
    fn shell_local_action_names_are_not_action_variants() {
        // Guard rail for NF-02: every QML runAction payload must be either a
        // canonical typed daemon action or a shell-local call. The four
        // names below were sent to noxd by previous versions of the shell
        // and silently decoded as nothing (or succeeded against an
        // unrelated handler). They have no daemon owner and must remain
        // absent from the Action enum so they fail decoding instead of
        // being silently dropped.
        for action_name in [
            "window_focus",
            "clipboard_copy",
            "notification_action",
            "toggle_launcher",
        ] {
            let payload = format!(
                r#"{{"version":1,"id":"nf02-{name}","method":"run_action","params":{{"action":{{"{name}":{{}}}}}}}}"#,
                name = action_name,
            );
            let err = decode_request(&payload)
                .expect_err(&format!("{action_name} must not decode as a typed Action"));
            assert!(
                matches!(err, DecodeError::InvalidRequest(_)),
                "expected InvalidRequest for unsupported action {action_name}, got {err:?}"
            );
        }
    }
}
