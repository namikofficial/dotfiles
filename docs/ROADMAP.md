# Roadmap

Only unfinished work belongs here. Completed investigations and historical
plans are intentionally not repeated.

Each item names the code that still has to change, so an agent can check the
claim against the tree instead of taking it on trust.

## P1 — shell ownership

- Replace the multipurpose `NoxIsland` with a narrow, reduced-motion-aware
  Activity Capsule; remove launcher/calendar/hover-dashboard ownership from
  it. The island still owns the launcher
  (`shell/noxflow/island/IslandHost.qml`: `openLauncher`, `closeLauncher`,
  `toggleLauncher`) and the calendar/dashboard layers.

## P1 — live theme runtime

- Publish the complete adapter set atomically. `hypr/scripts/theme-sync.sh`
  still writes each adapter in place (`cat >"$rofi_colors"`,
  `cat >"$kitty_colors"`, `cat >"$tmux_colors"`), so a failure halfway
  through leaves a mixed theme on screen. Stage the files and move them into
  place as a set; add rollback and rapid-switch tests.
- Keep a last-known-good theme state. `shell/noxflow/theme/Tokens.qml`
  watches the palette file and falls back to the static profile on first
  boot, but a failed later hydration has no valid previous palette to fall
  back to.

## P2 — source-of-truth cleanup

- Keep the daemon configuration and its schema in step. The Rust schema in
  `core/noxflow-config` is authoritative; `config/default.toml` documents
  it and `configs/noxflow/config.toml` is the installed instance, and both
  are checked by `core/noxflow-config/tests/repository_config.rs`. A new
  setting belongs in the schema first.
- Extend keybind generation to cover the remaining non-Lua helper bindings and
  conflict checks.

## P3 — workstation portability

- Remove the checkout-specific absolute paths from the canonical OpenCode
  configuration after replacing them with a verified portable install path.
- Review remaining `~/Documents/code/dotfiles` examples in shell startup,
  cheatsheets, and historical records; current runtime paths are resolved from
  the installed NoxFlow launcher or managed links.

## Verification still required

- Quickshell runtime smoke test on the active session.
- Wallpaper corpus coverage for dark, bright, monochrome, saturated and noisy
  images, including adapter syntax and rollback failure paths.
- Device/session checks for live theme reload, focus, click-through masks and
  safe-mode exclusivity.
