# Workstation architecture

This is the short, current map of the dotfiles. Historical audits and design
experiments under `docs/audits/` and `docs/shell-redesign/` are background, not
authoritative operating instructions.

## Runtime ownership

| Concern | Normal owner | Boundary |
| --- | --- | --- |
| Compositor | Hyprland | `hypr/hyprland.lua` and `hypr/conf/` |
| Desktop shell | NoxFlow | `shell/noxflow/shell.qml` |
| Shell IPC/providers | `noxd` | Rust workspace and Unix socket |
| Major surfaces | `PanelController` + `MorphSurface` | `shell/noxflow/core/` |
| Wi-Fi/DHCP/DNS | iwd + systemd-networkd + systemd-resolved | `docs/NETWORK_STACK_POLICY.md` |
| Wallpaper daemon | hyprpaper | `hypr/scripts/set-wallpaper.sh` |
| Wallpaper/theme compiler | `nox-theme.py` | `hypr/scripts/nox-theme.py` |
| Theme adapters | `theme-sync.sh` and hook directory | generated files under `$XDG_CACHE_HOME`/`$HOME/.cache` |
| Fallback shell | Wayle | explicit safe-mode only; never co-runs with NoxFlow |
| Clipboard history | Author Clipboard daemon and `author-clipboard-ctl` | NoxFlow adapts backend JSON; cliphist watchers are startup recovery only |
| Package installation | `setup/install-packages.sh` | base + desktop by default; specialty profiles are opt-in |

## Installation and maintenance ownership

`setup/bootstrap.sh` owns rollback-aware links and copied NoxFlow binaries.
The compatibility scripts `bootstrap-noxflow.sh` and
`install-noxflow-foundation.sh` delegate to it with `--noxflow-only`; the first
also enables and starts the shell. `setup/normalize-links.sh` owns the stable
`~/.config/dotfiles/repo` checkout link and separate OpenCode, pi, shared-skill,
plugin, and fontconfig links. Package manifests live in
`setup/package-profiles/`; `setup/package-drift.sh` compares declared packages
with explicitly installed packages and is read-only.

Profiles are `base`, `desktop`, `development`, `android`, `game-development`,
`local-ai`, `virtualization`, `recovery`, and `optional-applications`. AUR
entries use matching `*-aur.txt` manifests. Run the installer with one or more
`--profile NAME` options; it never removes undeclared packages.

`setup/storage-report.sh` only reports cache and data directory sizes.
`setup/maintenance.sh` exposes explicit cache-pruning commands. Its Docker
operation prunes dangling images only. Database files, AI sessions, credentials,
Android SDKs, model weights, and Docker volumes are not maintenance targets.

## Shell composition

NoxFlow keeps one daemon client and typed provider models at the composition
root. `PanelController` owns major-panel exclusivity and `MorphSurface` is the
single major-panel layer-surface per monitor. Dedicated surfaces (launcher,
calendar, notifications, control centre, media, clipboard, wallpaper and
share) remain separate components.

The current island is a migration boundary. New work must not add launcher,
calendar, dashboard or settings responsibilities to `NoxIsland.qml`. The
target is a narrow Activity Capsule fed by one shell-level activity stream;
the remaining migration is tracked in `ROADMAP.md`.

`setup/noxflow-shell-launcher.sh` exports the resolved checkout as
`NOXFLOW_DOTFILES_ROOT`; QML that invokes repository tools uses that runtime
value instead of assuming the checkout is under a particular home path.

## Theme data flow

```text
wallpaper bytes
  -> nox-theme.py (SHA-256, deterministic policy, contrast validation)
  -> ~/.cache/hypr/theme-palette.json (nox-theme-schema-v1)
  -> theme-sync.sh (Rofi/Kitty/Hyprlock/GTK/legacy hook adapters)
```

`nox-theme.py` is the only palette calculator. Adapters must consume the
canonical JSON or its compatibility environment; they must not quantize the
wallpaper again or rewrite user-owned settings. Theme generation is skipped
when the caller has no valid wallpaper and returns a non-zero status when the
semantic contrast report fails.

## Change rules

- Prefer typed IPC/events over QML subprocesses.
- Keep generated/runtime state out of Git; durable decisions belong in docs.
- Keep package profiles declarative and do not uninstall automatically.
- Make one normal owner explicit for every service or integration.
- Verify the narrowest affected surface before claiming success.
