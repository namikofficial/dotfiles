# Toolchain (canonical detail)

Companion to `GLOBAL.md` §Environment traps. Workstation: Arch, Hyprland,
zsh interactive / agent shells are non-interactive `/usr/bin/bash` snapshots.
Observed studio pins: Node 24 LTS (`v24.20.0`), `pnpm@11.20.0`.

## Shell traps

- Interactive aliases do not exist in agent shells: `cat`→bat, `ls`→eza,
  `grep`→rg/smart-case, `ssh`→kitten ssh are zsh-only. The agent snapshot
  also unaliases `grep`/`find`/`pkill`. Call `rg`, `fd`, `command ls` by name.
- `cp`/`mv`/`rm` have no interactive guard: explicit paths only, never bare
  wildcards. Prefer Read/Edit/Write tools over shell file writes.
- Agent PATH is reduced: `adb` commonly missing. Prefix Android work with
  `export PATH="$HOME/Android/Sdk/platform-tools:$PATH"`.
- Claude's Bash tool uses `/usr/bin/bash`; do not assume zsh functions,
  `~/.zshrc` exports, or nvm-loaded node versions are active — source or
  invoke absolute paths when a version matters.

## Installed / absent

- Present: `rg`, `fd`, `bat`, `eza`, `ast-grep`/`sg`, `delta`, `fzf`,
  `jq`, `sd`, `xh`, `just`, `uv`, `ruff`, `pnpm`, `bun`, `node` (nvm, Node 24),
  `cargo`, `docker`, `hyperfine`, `lazygit`, `atuin`, `zoxide`, `tldr`,
  `rtk` (~/.local/bin/rtk), `sops` + `age`/`age-keygen`,
  `noxctl` (~/.local/bin/noxctl -> dotfiles `target/release/noxctl`),
  `ngk` (~/.local/bin/ngk).
- Absent (aliases may lie): `yq`, `gum`, `glow`, `kubectl`, `podman`,
  `watchexec`, `cargo-nextest`, `tokei`, `procs`, `dust`, `duf`, `btm`.
  `rclone` is optional (currently absent): studio offsite backup skips the
  `rclone_remote` leg cleanly when unconfigured/unavailable and still uses
  SSH `nox` rsync when configured. Do not build plans on absent tools.

## RTK stance (the one policy)

- Use `rtk` wrappers for noisy output: `rtk git|gh|docker|cargo|pnpm|tsc`,
  `rtk test <cmd>`, `rtk err <cmd>`, `rtk log <cmd>`.
- Raw command when exact bytes matter: patch hunks, checksums,
  `git diff --check`, quoted output. `rtk proxy <cmd>` = raw.
- Never wrap secret-bearing commands; never hide failures — preserve exit codes.
- On failure: read compact output, inspect RTK's full-log path if given,
  narrow the diagnostic. Do not rerun unchanged failing commands.

## NoxOrigin studio toolchain

- **Active Node/TS repos** (`noxorigin`, `noxorigin-website`, `nox-tickets`,
  `seo-marketing-automation` / `@noxorigin/growth-os`) pin **Node 24 LTS**
  (`.nvmrc` 24, `engines.node >=24 <25`) and **`pnpm@11.20.0`**
  (`engines.pnpm >=11 <12`). Run tools through corepack/pnpm at the repo pin.
  Archived/legacy repos keep older pins (e.g. pnpm 10.x); never port a
  sibling's pin.
- **Lint/format:** Biome via `@noxorigin/biome-config` (and
  `@noxorigin/tsconfig`). ESLint/Prettier were removed; `nox-tickets` keeps
  Semgrep. Safe fixes only via the repo's `just fix` (`pnpm fix`); inspect
  `git diff` before committing.
- **Shared packages:** `@noxorigin/*` are `1.0.0`, sourced from
  `noxorigin/noxorigin/packages/*` or the local Verdaccio registry
  `127.0.0.1:4873` (`@noxorigin:registry=http://127.0.0.1:4873` in sibling
  repos; CI mirror `https://npm.pkg.github.com`). Inside `noxorigin` use
  `workspace:*`. `verdaccio-local.service` backs local resolution; never
  commit auth tokens.
- **Games / `ngk`:** `ngk` (`~/.local/bin/ngk`, built from
  `nox-game-kit`) drives `ngk check`, `ngk release`, `ngk play-upload`,
  `ngk release-gate`, `ngk changelog`, `ngk marketing check`, and
  `ngk portfolio sync`. It invokes `/usr/bin/godot` and `./gradlew`, defaults
  `ANDROID_HOME` to `$HOME/Android/Sdk`, and pins JDK 17 via `NGK_JAVA_HOME`.
  `play-upload` hard-blocks Play Production.
- **Studio control plane:** `noxctl studio` (alias `noxctl s`) from
  `dotfiles/cli/noxctl`, modular Rust: `doctor`, `sync-truth`, `changelog`,
  `state-sync`, `repo-map`, `brief`, `backup`, `hooks`, `timers`, `sync-ci`,
  `rollback`. Commands accept `--dry-run`; JSON where implemented.
  `state-sync --check` and `repo-map --check` are the drift gates.
- **Local services / units:** `verdaccio-local.service` (`127.0.0.1:4873`),
  `noxorigin-growth-os.service` (`127.0.0.1:4311`), plus 7 studio systemd
  units/timers (`noxctl-sync`, `noxctl-docs-sync`, `noxctl-brief`,
  `noxorigin-backup`, `noxctl-doctor` timers with their services, and
  supporting `noxorigin-backup-verify`/`nox-playbook@` units). Manage unit
  symlinks with `noxctl studio timers install|status`; never edit `~/.config/systemd/user`
  by hand.
- **Studio-scoped Git hooks:** `dotfiles/git/hooks` installed via
  `noxctl studio hooks install|status|check` only for `noxorigin/`,
  `noxloops/`, and `dotfiles/` (CLIENT and FROZEN repos exempt). Hooks
  enforce Conventional Commits, staged-secret/generated-file guards, block
  direct push to `main`, and snapshot repo metadata after commits.
- **Backups:** `noxctl studio backup` uses `age` encryption (recipients from
  `.sops.yaml`; identity `~/.config/sops/age/keys.txt` or `SOPS_AGE_KEY_FILE`),
  dumps local Postgres plus remote `noxorigin*` DBs over SSH alias `nox`,
  archives keystores/`.env`/unpushed git bundles with `14d/8w/12m` retention,
  and optionally syncs offsite via SSH `nox` rsync and an `rclone` remote.
  Config: `~/.config/noxctl/backup.toml`; `--verify-restore` decrypts the
  latest dump into a private temp file and runs `pg_restore --list`.

## Package managers

- Active NoxOrigin repos use Node 24 LTS + `pnpm@11.20.0` as above; other
  repos keep their own `packageManager`/`.nvmrc` pin. Always use the repo's
  pin; never guess `npm` vs `pnpm`. Node version likewise from
  `engines`/`.nvmrc`.
- Many repos drive tasks through `just`: run `just --list` before inventing
  commands. Building is Makefile-based in dotfiles; cargo in Rust repos.

## Secrets

- `sops` + `age` only. Age key lives in the dotfiles private tree or
  `SOPS_AGE_KEY_FILE`; never decrypt/print/commit secret material unless
  explicitly asked.
- Docs/AGENTS may name variables, never values. Grep `.env` by variable
  name only; do not dump env files into context or logs. Never commit
  keystores, `.env` (non-example), or `AGE-SECRET-KEY-*`.
