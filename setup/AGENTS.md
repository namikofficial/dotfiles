# Setup and shell-script guidance

`setup/` owns bootstrap, installation, health, and verification control planes.
Scripts must be non-interactive, fail fast, preserve user state, and avoid
destructive cleanup or credential access unless explicitly requested.
Health checks should assess NoxFlow and the active clipboard backend.
`./setup/check-noxflow-load.sh` reads the running shell journal and probes the
current session read-only for the noxd subscription, idle locker and portals.
Pass `--restart` to validate a fresh shell load.

After shell-script changes run:

```sh
./setup/check-shell.sh --all
```

`./setup/release-gate.sh [verify-static|verify-integration|verify-live|all]`
runs the repository, integration, or live checks in isolated output. A failed
check reports the first 24 lines of stdout and stderr when present.
The live gate checks the shell's current daemon state through IPC.
The integration gate exercises the lock and monitor scripts with mocked
backends. Those cases do not lock or reconfigure the current session.
`tests/smoke/test-noxflow-surfaces.sh` closes every surface through explicit
IPC and asserts through `hyprctl layers -j` that no transient shell layer
remains; the notification centre shortcut is `Super+Ctrl+N`.

For generated keybind documentation run
`./setup/generate-keybind-docs.py` followed by
`./setup/check-keybind-docs.sh`. Prefer reversible backups and exact paths in
link/installer scripts.
