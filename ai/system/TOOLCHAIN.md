# Toolchain (canonical detail)

Companion to `GLOBAL.md` §Environment traps. Workstation: Arch, Hyprland,
zsh interactive / agent shells are non-interactive `/usr/bin/bash` snapshots.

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

- Present: `rg`, `fd`, `bat`, `eza`, `ast-grep`/`sg`, `tokei`, `delta`, `fzf`,
  `jq`, `sd`, `xh`, `just`, `uv`, `ruff`, `pnpm`, `bun`, `node` (nvm),
  `cargo`, `docker`, `procs`, `dust`, `duf`, `btm`, `hyperfine`, `lazygit`,
  `atuin`, `zoxide`, `tldr`, `rtk` (~/.local/bin/rtk), `sops` + `age`.
- Absent (aliases may lie): `yq`, `gum`, `glow`, `kubectl`, `podman`,
  `watchexec`, `cargo-nextest`. Do not build plans on them.

## RTK stance (the one policy)

- Use `rtk` wrappers for noisy output: `rtk git|gh|docker|cargo|pnpm|tsc`,
  `rtk test <cmd>`, `rtk err <cmd>`, `rtk log <cmd>`.
- Raw command when exact bytes matter: patch hunks, checksums,
  `git diff --check`, quoted output. `rtk proxy <cmd>` = raw.
- Never wrap secret-bearing commands; never hide failures — preserve exit codes.
- On failure: read compact output, inspect RTK's full-log path if given,
  narrow the diagnostic. Do not rerun unchanged failing commands.

## Package managers

- Pinned versions differ per repo (pnpm 10.33.2 vs pnpm 11.x; see
  `REPO_MAP.md`). Always use the repo's `packageManager`/corepack pin; never
  guess `npm` vs `pnpm`. Node version likewise from `engines`/`.nvmrc`.
- Many repos drive tasks through `just`: run `just --list` before inventing
  commands. Building is Makefile-based in dotfiles; cargo in Rust repos.

## Secrets

- `sops` + `age` only. Age key lives in the dotfiles private tree; never
  decrypt/print/commit secret material unless explicitly asked.
- Docs/AGENTS may name variables, never values. Grep `.env` by variable
  name only; do not dump env files into context or logs.
