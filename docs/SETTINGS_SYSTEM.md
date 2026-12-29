# Settings System

Runtime settings are strongly typed in `core/noxflow-config/src/settings.rs` and
persisted by `noxd` at `$XDG_STATE_HOME/noxflow/settings.json` with atomic
`0600` writes. The daemon seeds every default at startup and validates each
update against the schema before acknowledging it.

`noxctl settings` is the CLI entrypoint and talks to `noxd` over the private
IPC socket. `noxctl settings schema` prints the JSON Schema without needing a
running daemon.

## Commands

```sh
noxctl settings list
noxctl settings get appearance.glass_mode
noxctl settings set appearance.radius 12
noxctl settings set appearance.theme_variant vibrant
noxctl settings set shell.reduced_motion true
noxctl settings reset appearance.radius
noxctl settings reset
noxctl settings validate
noxctl settings schema
```

Set values are JSON literals for booleans, numbers and objects. String-typed
settings accept either a JSON string or the raw unquoted value, so both
`frosted` and `"frosted"` are valid.

## Schema

The exported schema covers appearance profiles, density, glass mode, theme
mode/variant, locked palette, bar mode/layout, animation speed, island,
calendar, AI endpoint/model, the live Hyprland tuner, Flow State, soundscape,
night light, power profiles (`power.auto_profile`, `power.default_profile`)
and battery conservation (`battery.conservation`). Enum values, integer ranges
and numeric ranges are validated by `noxd` before the value is stored.

`battery.conservation` maps to an 80% charge threshold when the battery
exposes `/sys/class/power_supply/*/charge_control_end_threshold` (or the older
`charge_stop_threshold`). Run `sudo ./setup/install-charge-limit-udev.sh` once
to let the desktop user's group write that attribute; batteries without a
firmware charge limit report the feature as unsupported instead of silently
ignoring the toggle.

## Applying and previewing themes

```sh
noxctl theme preview
noxctl theme variant vibrant
noxctl theme mode dark
noxctl theme lock on
noxctl theme apply --force
```

Theme mode, variant and lock updates are stored through `noxctl settings` and
then fan out through `hypr/scripts/theme-sync.sh` when it is installed.

## Shell helpers

- `hypr/scripts/settings-hub.sh`: Settings Hub menu.
- `hypr/scripts/settings/editor.sh`: typed settings editor.
- `hypr/scripts/settings/adjust.sh`, `cycle.sh`: numeric/cyclic updates.
- `hypr/scripts/settings/profile-picker.sh`: appearance density picker.
- `hypr/scripts/settings/app-routing-editor.sh`: legacy app-routing editor.
- `hypr/scripts/settings/apply.sh`: legacy generated overlay renderer.
- `hypr/scripts/settings/doctor.sh`: legacy drift checks.
- `hypr/scripts/settings/keybind-check.sh`: duplicate keybind detector.
- `setup/apply-system-profile.sh`: root-level system profile apply.

## Keybinds

- `Super + ,` -> open settings hub
- Settings re-apply is available from `settings-hub.sh last`; `Super + Shift + ,` is currently used for minimized-window restore.
- `Super + Ctrl + ,` -> quick toggle notification sounds (`shell.sound_enabled`)
- `Super + Alt + ,` -> open the settings editor

## System Profile

Apply templates for `/etc/modprobe.d`, boot entries, and Timeshift timer:

```sh
sudo ./setup/apply-system-profile.sh <root-partuuid>
```

This script creates timestamped backups before replacing files.
