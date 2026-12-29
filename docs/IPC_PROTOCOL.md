# NoxFlow IPC protocol

This document defines protocol version `1` between `noxd`, `noxctl`, and
Quickshell. Transport is newline-delimited JSON over the Unix domain socket:

```text
$XDG_RUNTIME_DIR/noxflow/noxd.sock
```

If `XDG_RUNTIME_DIR` is unset, the current implementation falls back to
`/tmp/noxflow/noxd.sock`.

## Envelopes

Every request has a client-generated string `id` and a numeric `version`.
Responses echo the request `id`. A response contains exactly one of `result`
or `error`.

```json
{"version":1,"id":"req-1","method":"ping"}
```

```json
{"version":1,"id":"req-1","result":{"type":"pong"}}
```

Events are unsolicited messages. They always include the protocol version,
Unix timestamp in seconds, provider name, event type, and optional data:

```json
{"version":1,"timestamp":1710000000,"stream_id":"123-...","sequence":42,"provider":"audio","event_type":"volume_changed","schema_version":1,"data":{"volume":42}}
```

Unknown JSON fields must be ignored by clients. Clients should likewise ignore
unknown result types, event types, and provider data introduced in compatible
versions.

## Requests

Supported methods and parameters are:

| Method | Parameters |
| --- | --- |
| `ping` | none |
| `get_version` | none |
| `get_state` | none |
| `get_provider_state` | `provider` |
| `subscribe` | `providers`, `event_types` |
| `unsubscribe` | `subscription_id` |
| `set_setting` | `key`, JSON `value` |
| `run_action` | typed `action` object |

Examples:

```json
{"version":1,"id":"req-2","method":"get_version"}
{"version":1,"id":"req-3","method":"get_provider_state","params":{"provider":"audio"}}
{"version":1,"id":"req-4","method":"subscribe","params":{"providers":["audio"],"event_types":["volume_changed"]}}
{"version":1,"id":"req-5","method":"set_setting","params":{"key":"profile","value":"focus"}}
{"version":1,"id":"req-6","method":"run_action","params":{"action":{"set_profile":{"profile":"focus"}}}}
```

`run_action` is intentionally an enum of named actions: `lock`, `suspend`,
`reboot`, `power_off`, `refresh_providers`, `set_profile`, and typed audio
volume/mute/default-device actions. There is no IPC
operation for executing a shell command or passing an executable and its
arguments.

## Subscribing to providers

`subscribe` accepts a list of provider names. The providers `noxd` actually
registers are exactly the modules under `core/noxd/src/providers/`:

`hyprland`, `audio`, `brightness`, `power`, `network`, `bluetooth`, and `media`.

**`EventBus::subscribe` does not validate provider names.** An unknown name is
stored in the subscriber's filter and the subscription is acknowledged; the
client simply never receives an event for it. A typo or a provider that was
never implemented therefore looks like a healthy subscription while delivering
nothing.

Callers must not rely on the daemon to catch this. The NoxFlow shell keeps a
client-side allowlist in `shell/noxflow/Protocol.js` that mirrors the module
list above, and a test asserts the two stay in step. Adding a provider name
requires adding the daemon module in the same change.

Audio actions use `audio_set_volume`, `audio_adjust_volume`,
`audio_toggle_mute`, and `audio_set_default`, with `target` set to `output` or
`input`. Device selectors are PipeWire node IDs or node names.

Brightness actions use `brightness_set` and `brightness_adjust`. The brightness
provider reports the selected safe internal backlight, current percentage,
configured minimum and step, and explicit external-backend availability.

Power actions use `power_profile_set` and `power_set_charge_limit`. The `power`
provider reports UPower battery and AC state, nullable time and health values,
UPower warning level, critical state, battery charge-limit capability/state,
and the active/available power-profiles-daemon profiles. A missing battery is
represented by `battery_present: false`; a missing power-profiles-daemon leaves
the provider degraded and profile changes return
the structured `unsupported` error.

Network actions are `network_wifi_set_enabled`, `network_connect_saved`,
`network_connect`, `network_forget`, `network_disconnect_wifi`,
`network_refresh`, and `network_vpn_set_enabled`. iwd profiles are selected
by SSID. `network_connect` accepts an SSID and passphrase for interactive
hotspot/new-network onboarding; the passphrase is never persisted by noxd or
returned in the accepted-action response. VPN actions are delegated to the
configured system VPN manager. The `network`
provider reports connectivity, active connection and Ethernet state, Wi-Fi
state and scan results, connected SSID, signal strength, IPv4/IPv6 addresses,
metering, and VPN state.

Bluetooth actions are `bluetooth_set_powered`, `bluetooth_set_discovering`,
`bluetooth_pair`, `bluetooth_pairing_response`, `bluetooth_cancel_pairing`,
`bluetooth_connect`, `bluetooth_disconnect`, and `bluetooth_set_trusted`.
`bluetooth_pair`, `bluetooth_connect`, and `bluetooth_disconnect` acknowledge
immediately and report completion or failure through events while the BlueZ
call runs in the provider worker.
Bluetooth device IDs are canonical uppercase Bluetooth addresses. Discovery
exposes both nearby unpaired devices and already paired devices. Pairing is a
user-initiated asynchronous flow: the provider emits a `pairing_request` event
with a request ID, device identity, method, and any displayable passkey; the
shell answers with `bluetooth_pairing_response` or cancels with
`bluetooth_cancel_pairing`. Passkeys are never persisted or written to logs.
Discovery starts on all adapters and stops after 30 seconds unless stopped
earlier. The provider reports adapter state, paired/discovered devices,
normalized device categories, connection/trust state, optional RSSI, and
nullable Battery1 percentages.

Media actions are `media_play`, `media_pause`, `media_play_pause`,
`media_previous`, `media_next`, `media_seek` (signed microsecond offset), and
`media_select_player`. The `media` provider reports available players, the
active player, playback status, title, artists, album, artwork URL or cache
reference, position, duration, volume, shuffle, and repeat where supported.
It listens to MPRIS D-Bus lifecycle/property events; position is the last
event-observed value with a `position_updated_at` timestamp because MPRIS does
not emit `PropertiesChanged` for continuous position updates. Remote artwork is
never downloaded unless `media.artwork_cache_enabled` is explicitly true.

A successful subscription acknowledgement includes the subscription ID, the
daemon stream ID, the sequence boundary, and matching provider snapshots:

```json
{"version":1,"id":"req-4","result":{"type":"subscription","data":{"subscription_id":"sub-1","stream_id":"123-...","sequence":41,"snapshots":{"audio":{"provider":"audio","status":"available","data":{"volume":42}}}}}}
```

Subsequent matching events are unsolicited messages. Their sequence numbers
are greater than the acknowledgement boundary. A changed stream ID means the
daemon restarted and the client should refresh its snapshot.

## Responses and errors

`get_version` returns the daemon version, active protocol version, and the list
of supported protocol versions. For an unsupported version, the daemon returns
a response such as:

```json
{"version":1,"id":"req-7","error":{"code":"unsupported_protocol_version","message":"unsupported protocol version","details":{"requested_version":"2","supported_versions":"[1]"}}}
```

Error codes are `invalid_request`, `unsupported_protocol_version`,
`unknown_method`, `invalid_params`, `unknown_provider`, `unknown_setting`,
`unknown_action`, `unsupported`, `not_subscribed`, and `internal`. Error objects are stable
and structured; `details` may gain fields over time.

## Rust types

The canonical Serde definitions live in
[`core/noxflow-ipc/src/lib.rs`](../core/noxflow-ipc/src/lib.rs). Both Rust
clients use this crate; Quickshell can consume the JSON representation without
linking to Rust.
