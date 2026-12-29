# `noxctl` command reference

`noxctl` is the supported command-line client for the NoxFlow daemon. It uses
versioned newline-delimited JSON over the private Unix socket; it never
evaluates user input as a shell command.

Global options:

```sh
noxctl --help
noxctl --json status
noxctl --socket "$XDG_RUNTIME_DIR/noxflow/noxd.sock" --timeout-ms 1000 status
```

Every command supports `--json`. Errors are structured as JSON when `--json`
is set:

```json
{"ok":false,"error":{"code":"unavailable","message":"...","exitCode":1}}
```

Exit codes are stable: `0` means success, `1` means daemon/IPC/provider or
local operational failure, `2` means invalid arguments, and `3` means the
daemon and client do not share a protocol version. Socket connection,
read/write, and response handling are bounded by a two-second default timeout.

## Shell and provider commands

```sh
noxctl launcher
noxctl calendar
noxctl quick-settings
noxctl notifications
noxctl media panel
noxctl close
noxctl status
noxctl provider status audio
noxctl audio volume +5
noxctl brightness set 70
noxctl network wifi enable
noxctl bluetooth connect AA:BB:CC:DD:EE:FF
noxctl bluetooth pairing-response <request-id> --accept
noxctl bluetooth cancel-pairing <request-id>
noxctl media play-pause
noxctl profile list
noxctl config --profile focus
noxctl shell use noxflow
noxctl shell restart
noxctl shell reload
```

Direct panel aliases map to the same single surface table used by
`noxctl panel list`:

```sh
noxctl panel list
noxctl panel toggle calendar
noxctl panel toggle ai-bridge
noxctl panel toggle power
```

Power operations map to daemon actions:

```sh
noxctl power status
noxctl power profile set performance
noxctl power lock
noxctl power suspend
noxctl power reboot
noxctl power off
```

## Typed settings

Runtime settings are persisted by `noxd` and validated against the schema in
`core/noxflow-config`:

```sh
noxctl settings list
noxctl settings get appearance.glass_mode
noxctl settings set appearance.radius 12
noxctl settings reset appearance.radius
noxctl settings reset
noxctl settings validate
noxctl settings schema
```

## Theme, workspace and tooling

```sh
noxctl theme preview
noxctl theme variant vibrant
noxctl theme mode dark
noxctl theme lock on
noxctl theme apply --force
noxctl brief
noxctl snapshot --label after-upgrade
noxctl work ~/Documents/code/dotfiles
noxctl work --dry-run dotfiles
```

`work` resolves a project path, repository name or git worktree branch and
opens a four-window tmux session (`nvim`, `agent`, `dev`, `git`).

## Live events, AI and browser bridge

```sh
noxctl watch --provider audio --event-type state_changed
noxctl watch --provider power --count 5
noxctl ai status
noxctl ai models
noxctl ai ask "Summarize the current branch"
noxctl bridge
noxctl bridge status
noxctl bridge peek-ws9
noxctl bridge playbook list
```

## Logs and diagnostics

```sh
noxctl logs
noxctl logs --follow
noxctl logs --provider hyprland
noxctl demo
noxctl doctor
noxctl doctor --full
noxctl doctor --perf --json
noxctl doctor --fix
```

`doctor --perf` benchmarks Zsh startup time, NoxFlow stack RSS, idle wakeups,
`scx_lavd` scheduler activity and NVIDIA D3cold runtime state.

`logs --follow` streams journal lines incrementally instead of buffering the
whole journal query.

## Studio workflow

```sh
noxctl studio verify-sync --dry-run
noxctl studio doctor
```

`studio verify-sync` synchronizes the canonical `scripts/verify*` adapters
from `scripts/` into studio repositories. `studio` accepts `--json` and
`--dry-run`; `noxctl s` is an alias.

## Shell completion

Generate completion scripts directly from the command definition. The same
definition is available through `COMPLETE=zsh noxctl`, which
`setup/refresh-completions.sh` caches under `~/.cache/zsh/completions`:

```sh
noxctl completions zsh > "${ZDOTDIR:-$HOME}/.zfunc/_noxctl"
noxctl completions bash > ~/.local/share/bash-completion/completions/noxctl
noxctl completions fish > ~/.config/fish/completions/noxctl.fish
```

`setup/refresh-completions.sh` refreshes cached completions for `noxctl`, `gh`,
`just`, `cargo`, `rustup`, `pnpm`, `docker`, `kubectl`, `tailscale`, `omp`,
`mise` and `rg`, skipping tools that are not installed.

The `shell` group exposes only fixed NoxFlow session operations such as
`shell use`, `shell restart`, `shell reload`, and `shell toggle`; it does not
accept arbitrary programs or command strings.
