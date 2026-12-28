# Settings System

Runtime settings are strongly typed in `core/noxflow-config/src/settings.rs`
and persisted by `noxd` at `$XDG_STATE_HOME/noxflow/settings.json`. Use
`noxctl settings` to read, write, validate, and apply them; see
`docs/SETTINGS_SYSTEM.md`.

```sh
noxctl settings list
noxctl settings get appearance.glass_mode
noxctl settings set appearance.radius 12
noxctl settings validate
noxctl settings schema
```

The JSON files in this directory are the legacy flat-file inputs still read by
the Hyprland overlay helpers under `hypr/scripts/settings/`:

- `schema.json`: legacy nested schema description.
- `defaults.json`: baseline values tracked in git.
- `state.json`: user-selected overrides tracked in git.
- `state.local.json`: optional local-only overrides (gitignored).
- `profiles/*.json`: machine and motion profile overlays.
