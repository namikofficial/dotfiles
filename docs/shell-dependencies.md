# Shell dependencies

Required:

- `quickshell`, Qt6 image formats/multimedia/5compat
- `noxd` and `noxctl` built from this repository (`setup/bootstrap.sh --install-noxflow`)
- Hyprland and its IPC socket
- PipeWire/WirePlumber (`wpctl` or `pactl`)
- iwd (`iwctl`)
- systemd-networkd (`networkctl`)
- BlueZ (`bluetoothctl`, optional provider degradation is supported)

Optional:

- `gcalcli` for the calendar adapter
- `grim` and `notify-send` for capture/status feedback

Package declarations are grouped in `setup/package-profiles/`; the normal
workstation install selects `base` and `desktop`.
