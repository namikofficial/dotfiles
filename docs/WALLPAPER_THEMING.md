# Wallpaper + Theming Pipeline

## What happens on wallpaper change

`~/.config/hypr/scripts/set-wallpaper.sh` now does this on every change:

1. Picks from the handpicked wallpaper pool:
- `~/Pictures/wallpaper/handpicked/1080p`
- `~/Pictures/wallpaper/handpicked/4k`

2. Applies wallpaper with safer defaults:
- `WALLPAPER_RESIZE_MODE=fit` (default)
- `WALLPAPER_TRANSITION_TYPE=fade` (default)
- Clears frame before draw to avoid ghosting artifacts
- Flattens transparent PNG/WEBP to prevent old wallpaper bleed-through
- Builds a monitor-sized padded canvas first, so images are not cropped or stretched by default

3. Triggers sync:
- lockscreen wallpaper sync
- deterministic `nox-theme.py` compilation from wallpaper bytes
- runtime color files for Rofi/Kitty/Hyprlock
- unified palette contract for wlogout, SDDM, clipboard, and scratchpad
- GTK3/GTK4 override CSS generation
- generated adapters only; user-owned VS Code settings are not rewritten

## Runtime color files

Generated under `~/.cache/hypr/`:

- `theme-colors-rofi.rasi`
- `theme-colors-kitty.conf`
- `theme-colors-hyprlock.conf`
- `theme-palette.json`
- `theme-palette.env`
- `theme-colors-sddm.js`
- `theme-colors-tmux.conf`
- `theme-nvim.lua`
- `noxflow-vscode-color-theme.json`

The canonical palette is versioned as `nox-theme-schema-v1` and records the
wallpaper SHA-256, selected scheme, deterministic selection explanation,
adaptive surface effects, motion metadata, and a contrast validation report.
Compatibility aliases such as `bg`, `surface`, `surface_alt`, `text`, `muted`,
`accent`, `accent_soft`, `danger`, `success`, `bg_soft`, `accent2`, and `warn`
remain available to existing adapters. `hypr/scripts/nox-theme.py` is the
single palette owner; `theme-sync.sh` only renders compatibility adapters.

## Apply outcome receipt

Each theme apply writes `~/.cache/hypr/theme-apply-receipt.json`
atomically as its final step. The bounded JSON receipt records:

- `schema` (`nox-theme-receipt-v1`), UTC `timestamp`, and `generation`
  (SHA-256 of the applied palette, or a checksum/`unknown` fallback).
- `status`: `success` when the apply process exited cleanly, otherwise
  `failure`.
- `targets`: one entry per essential or optional fanout with `group`
  (`essential` or `optional`), `status` (`success`, `skipped`, or `failure`),
  and a short `detail` token.

Essential targets are `palette`, `palette-env`, `theme-targets`, `hyprland`,
`kitty`, `nvim`, and `tmux`. A missing or failed essential target makes the
apply fail. Optional targets are `hooks`, `vscode`, `sddm`, `gsettings`,
`papirus`, `hyprland-live`, `kitty-live`, `tmux-live`, and `nvim-live`.
Unavailable optional targets are recorded as `skipped` and do not block the
remaining fanout; optional failures are recorded explicitly without replacing
generated outputs wholesale. Targets not reached after an early essential
failure are recorded as `skipped` with detail `not-reached`.

Generated files continue to use atomic replacement. Existing good outputs are
left in place when a renderer, VS Code theme generator, or optional integration
fails, and the prior receipt remains intact if writing the new receipt fails.

## App Hook Layer

`theme-sync.sh` also runs executable hooks from:
- `~/.config/hypr/scripts/theme-hooks.d/*.sh`

Each hook receives palette env vars (`THEME_BG`, `THEME_TEXT`, `THEME_ACCENT`, etc.), so additional utilities can be auto-themed without editing core scripts.

Current default hooks:
- `10-btop-theme.sh` -> generates/updates `~/.config/btop/themes/NoxflowDynamic.theme` and sets `color_theme = "NoxflowDynamic"`.
- `20-zathura-theme.sh` -> writes `~/.config/zathura/theme.generated` and auto-includes it from `~/.config/zathura/zathurarc`.
- `30-shell-tools-theme.sh` -> generates:
  - `~/.cache/hypr/theme-shell.zsh` (`FZF_DEFAULT_OPTS`, `BAT_THEME`, `LG_CONFIG_FILE`)
  - `~/.config/bat/themes/NoxflowDynamic.tmTheme`
  - `~/.config/lazygit/theme.generated.yml`
- `40-discord-theme.sh` -> generates Discord-family CSS theme files:
  - `~/.config/vesktop/themes/NoxflowDynamic.theme.css`
  - `~/.config/discord/themes/NoxflowDynamic.theme.css`
  - `~/.config/Vencord/themes/NoxflowDynamic.theme.css`
  - `~/.config/BetterDiscord/themes/NoxflowDynamic.theme.css`

Core UI consumers also read the generated palette directly:

- wlogout runtime CSS
- SDDM `palette.js` when the installed theme is writable or `sudo -n` is available
- clipboard browser and scratchpad dashboard GTK styles

## Scripts

- Apply next wallpaper:
`~/.config/hypr/scripts/set-wallpaper.sh --next`

- Reload the current wallpaper-derived theme stack without changing wallpaper:
`~/.config/hypr/scripts/theme-pass.sh`

- Hyprland shortcuts:
  `Super + Shift + O` -> next wallpaper
  `Super + Ctrl + Shift + Y` -> reload theme, Kitty, Hyprland, panel, and caches

- Curate current rotating pool for your monitor ratio/resolution:
`~/.config/hypr/scripts/wallpaper-curate.sh ~/Pictures/wallpaper/handpicked`

- Add an image to the handpicked pool (creates 4k copy + 1080p LANCZOS variant):
`~/.config/hypr/scripts/wallpaper-add.sh <path-to-image>`

- List current pool and browse manually-curated sources:
`./setup/wallpaper-handpicked.sh` (from the repository root)

## Environment knobs

- `WALLPAPER_RESIZE_MODE` (`fit`, `crop`, `stretch`)
- `WALLPAPER_TRANSITION_TYPE` (default `fade`)
- `WALLPAPER_TRANSITION_FPS`
- `WALLPAPER_TRANSITION_DURATION`
- `WALLPAPER_TRANSITION_STEP`
- `WALLPAPER_DIRS` (colon-separated pool list; default: `~/Pictures/wallpaper/handpicked/{1080p,4k}`)
- `WALLPAPER_ROTATE_MODE` (`daily` default, or `interval`)
- `WALLPAPER_ROTATE_CHECK_INTERVAL` (seconds, daily mode check cadence, default `600`)
- `WALLPAPER_ROTATE_INTERVAL` (seconds, interval mode only, default `1800`)
- `WALLPAPER_ROTATE_STATE_FILE` (daily mode state file, default `~/.cache/hypr/wallpaper-last-rotate-date`)
- `WALLPAPER_CANVAS_MODE` (`blurpad` default, `solidpad`, `raw`)

## VS Code theme

`hypr/scripts/vscode-theme.py` owns the theme; `theme-sync.sh` only calls it.
It is a pure function of `theme-palette.json` (nested `colors.*` roles, with the
legacy flat keys as fallback): no wallpaper access, no user settings, no clock.

- **Own surface ramp.** Chrome (activity, title, status bar), tab strip, editor,
  side bar/panel, hover, raised and floating layers are derived from the
  palette's tint hue, in both modes. Light themes step darker, dark themes
  lighter, so regions separate by surface, with borders only as reinforcement.
- **Syntax.** TextMate rules plus semantic token colors. Each role takes its hue
  from the palette's hue-correct terminal ramp, clamped near a fixed anchor so
  roles stay at least 25 degrees apart, and shares one visual weight. Contrast
  fitting moves lightness only. Comments are italic, keywords upright.
- **Accent discipline.** The status bar is neutral. Filled accent is reserved for
  primary buttons, badges, remote sessions and debugging; the accent otherwise
  marks focus and the active tab/activity indicator.
- **Fail closed.** The emitted theme is validated (contrast floors on every
  emitted foreground, composited selections, surface steps, border visibility,
  syntax hue separation, valid hex) before anything is written. On failure the
  previous theme stays installed and `theme-sync.sh` prints a warning.
  Unchanged output is not rewritten.
- **Light and dark.** `package.json` `uiTheme` follows the palette mode. After a
  light/dark flip, run **Developer: Reload Window** once so VS Code re-reads it.

Light-mode palettes (`nox-theme.py`) use their own surface ladder: canvas, base,
three darker steps and a near-white floating layer, a hue taken from the
wallpaper's pale colors, borders darker than the canvas, soft text and AA
contrast for every accent and terminal color. Dark output is unchanged.

Checks: `python3 -I -m unittest discover -s tests/theme`. Visual check (needs a
running Hyprland session; uses a throwaway VS Code profile and briefly takes the
focused workspace):

```sh
tests/theme/render-vscode.sh ~/.cache/hypr/theme-palette.json /tmp/vscode-render
tests/theme/render-vscode.sh tests/theme/fixtures/palettes/light.json /tmp/vscode-render-light
```

## Notes

- Kitty dynamic colors require `kitty` remote control support in running sessions (`kitty @ set-colors -a ...`).
- Hyprlock reads `~/.cache/hypr/theme-colors-hyprlock.conf` via `source = ...` in `hypr/hyprlock.conf`.
- GTK overrides are written to:
  - `~/.config/gtk-3.0/gtk.css`
  - `~/.config/gtk-4.0/gtk.css`
- VS Code settings are never mutated by the wallpaper pipeline.
- `wal`, `matugen`, and `pywalfox` are not co-run with NoxFlow's compiler;
  integrations must consume the canonical JSON as explicit adapters.
- tmux loads `~/.cache/hypr/theme-colors-tmux.conf` after its structural config.
- Neovim loads `~/.cache/hypr/theme-nvim.lua` from its small core module and
  reapplies highlights after colorscheme changes/focus events.
- VS Code receives an isolated generated extension at
  `~/.vscode/extensions/noxflow.dynamic-theme-0.0.1`; select **NoxFlow Dynamic**
  once from the Color Theme picker. The wallpaper pipeline never rewrites
  `settings.json`. See [VS Code theme](#vs-code-theme).
- Discord/Vesktop dynamic theming is applied when the client theme directories are available.
- PrismLauncher uses `ApplicationTheme=system` in `~/.local/share/PrismLauncher/prismlauncher.cfg`; it follows the system/Qt theme rather than panel CSS.
- If you want absolutely no visual transition artifacts, set:
`WALLPAPER_TRANSITION_TYPE=none`

## Why colors were not updating earlier

- Dynamic palette files were being imported in lower-priority order in some theme files, so static defaults won.
- Fix applied: dynamic imports now override base defaults (Rofi).

## Toolkit Scope Clarification

- GTK currently has stable major lines `GTK2`, `GTK3`, `GTK4`.
- There is no mainstream `GTK5/6/7/8` stack to target today.
- Your setup now covers GTK3/4 + Qt5/6 + terminal/UI tools with hook extensibility.
