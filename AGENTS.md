# Dotfiles repository guidance

This repository contains independent workstation configuration surfaces. Read
the nearest nested `AGENTS.md` before editing a scoped area:

- `shell/noxflow/AGENTS.md` — Quickshell/QML desktop shell.
- `core/AGENTS.md` — Rust workspace and `cli/noxctl`.
- `setup/AGENTS.md` — bootstrap, health, and shell scripts.
- `configs/opencode/AGENTS.md` — OpenCode models, agents, MCP, skills, and links.

## Personal agent instructions

This file is deliberately self-contained: it carries no absolute path into a
personal home directory, so a clone of the repository is usable by anyone.

Personal instructions — a local tool-use contract, a private checklist —
belong to the machine that owns them, not to the tracked tree:

- `~/.codex/AGENTS.md` holds your global instructions and applies to every
  repository. Put personal instructions there.
- `AGENTS.local.md` in this directory is an untracked per-checkout overlay.
  Git ignores it and no agent discovers it automatically, so reference it from
  your global instructions if you want it applied.

Do not add an absolute path such as `/home/<user>/...` to a tracked file
here.

## Repository map

- `shell/noxflow/`: NoxFlow shell; `shell.qml` is the entry point.
- `core/` and `cli/noxctl/`: desktop daemon, IPC, config/state, diagnostics, and CLI.
- `setup/`: workstation bootstrap, health, installers, and verification control planes.
- `ssh/`: the managed `~/.ssh/config` source; installed by `setup/install-ssh-config.sh`.
- `configs/opencode/`: canonical OpenCode configuration and local plugins.
- `configs/pi/`: canonical pi model catalogue for the local llama.cpp router.
- `system/llama-router/`: llama.cpp router preset template, renderer and control script.
- `ai/`: shared system prompts, templates, and assistant skills.
- `cli/noxctl/src/studio/`, `git/hooks/`, `scripts/studio/`, and `systemd/studio/`: studio workstation operations, scoped Git checks, and user unit sources.

## Invariants

- NoxFlow owns the desktop shell.
- Shell IPC flows through `NoxdClient.qml` to the `noxd` Unix socket.
- OpenCode's canonical config is `configs/opencode/opencode.local-llamacpp.json`,
  linked to `~/.config/opencode/opencode.json` by `setup/normalize-links.sh`.
- pi's canonical model catalogue is `configs/pi/models.json`, linked to
  `~/.pi/agent/models.json` by `setup/normalize-links.sh`.
- The local llama.cpp router runs with `--models-max 1` and keeps one model
  resident. The llama.cpp default of four is an immediate VRAM OOM on the
  6 GB card. Lane context sizes are measured ceilings; do not widen them.
- Use `noxctl settings` for validated settings updates; do not edit generated local state.
- The NVIDIA hybrid laptop pins the compositor to Intel DRM and uses NVIDIA for compute plus the external HDMI display (`nvidia_drm.modeset=1`); never hardcode DRM card numbers.
- `private/scripts` is an optional SSH-backed submodule; do not require it for checks.

## Working rules

1. Inspect the current branch, status, nearest instructions, callers, and tests before editing.
2. Preserve unrelated dirty work and stage exact paths only when staging is requested.
3. Run the cheapest relevant verification after each scoped change; never claim an unobserved result.
4. Use `git diff --check` on changed text. Do not publish, push, commit, or alter credentials unless the user explicitly requests it.
5. For home/system discovery, name exact roots and use shallow depth/excludes.
   Never recursively search `.codex/sessions`, browser profiles, caches,
   dependencies, build output, `.git`, or credential stores. Byte-cap unknown
   output and summarize structured data mechanically.

Common checks are `./setup/check-shell.sh --all` (`./setup/check-dotfiles.sh`
is an alias for it), `./setup/release-gate.sh verify-static`,
`./setup/test-bootstrap-safety.sh`, `cargo check --workspace`, and
`cargo test --workspace`; use only those relevant to the changed surface.

## Studio workstation

- Build or test the CLI from `cli/noxctl` with `cargo build --release` and `cargo test`.
- `noxctl studio` (alias `noxctl s`) accepts `--json` and `--dry-run` on all commands. Use `state-sync --check` and `repo-map --check` to inspect tracked drift.
- `noxctl studio tag --repo <path> --channel prod|dev [--dry-run] [--no-push]` creates and pushes an annotated `vX.Y.Z` (prod) or `vX.Y.Z-dev.<sha>` (dev) tag. It validates that package.json, apps/app/app.json, project.godot/export_presets.cfg, ngk.toml, Cargo.toml, or Gradle versionName agree, and fails production tagging when the version tag already exists at another commit. Used by every repo's `just ship-dev` / `just ship-prod`.
- `noxctl studio hooks install` uses repository-local hook settings. `hooks check` reports missing installations. Pre-push checks cannot protect a remote branch when Git hooks are bypassed, so use server-side branch protection where required.
- `noxctl studio timers install` installs user unit links and reloads the manager. Start or enable the intended units separately when qualifying live schedules. Staging deploys require `NOX_STUDIO_STAGING_DEPLOY=1` in the optional `~/.config/noxctl/sync.env` and a clean website checkout on `dev`.
- `noxctl studio backup --dry-run` shows the backup plan. Use `systemd/studio/backup.toml.example` as the template for database access, extra source paths and offsite destinations. `backup --verify-restore` decrypts the latest dump for each database into an automatically removed private file and checks its table of contents with `pg_restore`.
- Run `noxctl studio rollback all --dry-run` to review workstation rollback. Generated data, identity files, databases and backups are outside rollback.
