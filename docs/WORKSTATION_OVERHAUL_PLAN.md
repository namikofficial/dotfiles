# Workstation, Dotfiles & Codebases Overhaul Plan (2026 Bleeding-Edge Flagship Edition)

> **Generated:** 2026-12-28  
> **Scope:** `dotfiles` (Hyprland `0.57.2` Lua + native scrolling/glow/shaders/events, NoxFlow Quickshell Liquid Glass + `ScreencopyView` + native PAM Lockscreen, `noxd` + `noxctl`, Arch `scx_lavd`, `mise`, `mergiraf`, `wayfreeze`+`satty`, local Whisper push-to-talk, Zsh/Kitty/Tmux/Starship/Neovim/VS Code/Obsidian/Chrome/MIME, `setup/`, `systemd/`, `system/`, AI configs & skills) + sibling codebases under `~/Documents/code/`  
> **Status:** Ready for agent execution (all **169** decisions locked across 5 rounds; every upgrade folded in-place into Waves 1–5 for single-pass component edits)

---

## 0. Agent Quick-Start Protocol & Non-Negotiable Guardrails

Any coding agent (Antigravity, OpenCode, OMP, Claude, Codex) handed this file can begin executing immediately by following this protocol:

1. **Read nearest `AGENTS.md` before editing any scoped area:**
   - Root: `AGENTS.md` | Shell UI: `shell/noxflow/AGENTS.md` | Rust workspace: `core/AGENTS.md` | Setup: `setup/AGENTS.md` | OpenCode/AI: `configs/opencode/AGENTS.md`
2. **Branch & dirty-tree hygiene:**
   - Preserve the pre-existing dirty edit in `ai/system/REPO_MAP.md` (`+ noxorigin/ashpact`) unless explicitly told to stage it.
   - Create and work on a dedicated feature branch in `dotfiles`: `git checkout -b overhaul/2026-12`.
3. **Strict safety guardrails (NEVER violate without explicit user confirmation):**
   - **NEVER** `git push`, `git push --force`, rewrite git history (`git-filter-repo`), rotate external API keys, or delete untracked user data without explicit user sign-off.
   - **NEVER** write an absolute home path (`/home/<user>/...`) into any tracked file in `dotfiles` (breaks `setup/test-installed-defaults.sh`). Always use `$HOME`, `~`, or repo-relative paths.
   - **NEVER** require the optional `private/scripts` submodule for `dotfiles` verification checks (keep all secret/script integrations gracefully guarded when absent).
   - **NEVER** bypass `noxd` IPC for system/audio/Bluetooth/power/media/privacy state — **`noxd` is the single backend source of truth** for both NoxFlow QML and `noxctl`.
   - **NEVER** widen `llama-router` `--models-max 1` or lane context ceilings (6 GB NVIDIA VRAM hard ceiling) or hardcode DRM card numbers.
   - **NEVER** rebind `Super+V` away from Clipboard Manager (Push-to-Talk dictation uses `Super+Alt+V` or `Super+Shift+V`, verified conflict-free in `40-binds-launch.lua`).
4. **Per-wave verification gate:** Complete every verification command at the bottom of a Wave before advancing.
5. **Parallel execution with `omp-offload`:**
   - **Important `omp v19.8.14` note:** `find` is NOT a valid built-in tool name in `--tools`. Use `--tools "read,grep,glob,bash"` for read-only work, or omit `--tools` with `--auto-approve` for edits. Only parallelize on **strictly disjoint files**.

---

## 1. Workstation Baseline & Performance Targets (Observed 2026-12-28)

| Metric | Observed Baseline | Overhaul Target |
| --- | --- | --- |
| Compositor | Hyprland `0.57.2` (`hypr/hyprland.lua`), `hyprctl configerrors` clean | Native 0.57 Lua scrolling/events/glow/blur-variants/triple-buffering/FP16 CM + `hypr-dynamic-cursors` + `hyprfocus` + GLSL shaders + zero-flicker boot |
| Kernel Scheduling | Default Arch scheduler | **`scx_lavd`** (`sched-ext` BPF via `scx-scheds`/`scx_loader`) — zero dropped frames or audio crackle under 100% CPU `cargo`/`docker` builds |
| Shell Stack RSS | `quickshell` ~301 MiB + `noxd` ~282 MiB ≈ **583 MiB** | **< 250 MiB** combined (lazy modals, zero-copy `Arc` EventBus, zero poll storm, `cava` paused when silent, `MALLOC_ARENA_MAX=2`) |
| Shell Cold Start | ~160ms median (+ 12s weekly sync block & `terminfo[kcbt]` warning) | **< 100ms** (`mise` replacing `nvm`, modular `zsh/conf.d/`), zero warnings, zero blocking hooks |
| Static/Runtime Gates | `test-installed-defaults.sh` **FAIL**; 4 failed `systemd --user` units | `make verify` **100% PASS**; **0** failed `systemd --user` units; Section 9 Visual Acceptance **PASS** |
| Disk Clutter | `target/` 4.3 GB, `.opencode/node_modules/` 62 MB, 205 `.bak.*`, `archive-code/` 17 GB, `trackMe/` 244 MB APKs | Reclaim **~14+ GB** without losing any tracked or unique WIP |

---

## 2. Locked Architecture Contracts (All 169 Decisions)

### Contract A — 2026 Liquid Glass & Refined Minimal Visual System
- **Liquid Glass + Instant Fallback:** Genuine refractive glass edge distortion & backdrop blur in NoxFlow using Quickshell **`ScreencopyView` + Qt6 `ShaderEffect` (`.qsb`)** behind Dynamic Island, Bar, and Lockscreen — with instant Settings toggle between **Liquid Glass / Frosted Glass / Clean Solid** (`NoxGlassCard` 1px top specular rim + layered shadows).
- **Live Interactive Hyprland Tuner:** Real-time sliders/toggles inside `SettingsPanel` for gaps, rounding, blur size/passes/variants, border, gradient window glow, animation speed, Glass mode, and Bar layout (**Top Floating Pills** / **Edge-to-Edge Sleek** / **Caelestia Vertical Left Rail**), persisted via `noxd`.
- **Hyprland 0.55–0.57 Native Visuals & Physics:** Default `rounding = 14`, `gaps_in = 6`, `gaps_out = 12`, `border_size = 1`, smart gaps on single-window coding workspaces, `inactive_opacity = 0.96`, `dim_inactive = true` (`0.06`), `motion_blur.enabled = false`, **Matugen-synced Gradient Window Glow** (`0.56`), **0.57 Blur Variants**, ultra-subtle **0.57 Window Wobble** on floating/PiP windows only (`no_wobble` on tiled windows), **FP16 Color Management / ICC profile** support (`0.55+`), and native vector **`hyprcursor`** (`HYPRCURSOR_THEME`, size `24`) + accent-synced icon theme (`Papirus-Dark`/`Tela`).
- **Motion, Icons & Soundscape:** Tighter Hyprland springs; uniform `250ms` `ColorAnimation` across **all** `Tokens.qml` color tokens; `15ms/item` staggered list entrances; smooth sliding active-tab pills; **100% Nerd Font glyphs** (`Theme.Tokens.iconFont`) across all controls; subtle Linear/macOS micro-sounds enabled by default for screenshot shutter, notifications, and Pomodoro/build finish (toggleable in Settings).
- **100% NoxFlow Native Desktop OS:** Completely remove `hypr/rofi/`, `hypr/wlogout/`, and `hypr/hyprlock.conf` — replaced by NoxFlow's **Native Quickshell PAM Lockscreen** (keystroke-reactive glass ripple + spring-shake + live `cava` + media-aware idle inhibition), **Power Overlay**, **Context-Aware Launcher 2.0**, and **Live `ScreencopyView` 60fps Workspace Overview & `Alt+Tab`** (zero `hyprexpo` plugin dependency).

### Contract B — Matugen / OKLCH Perceptual Theme Engine (Every Desktop, GUI & TUI App)
Single perceptual **Matugen / OKLCH Material-3** tonal engine in `hypr/scripts/theme-sync.sh` (WCAG contrast guarantee, variants `Tonal Spot`/`Vibrant`/`Fidelity`/`Monochrome`, **Dark / Light** toggle, `lockedPalette` guard, frame extraction for `mpvpaper` live wallpapers) fanning out live to:
1. **NoxFlow QML** (bar, island, modals, native PAM lockscreen, wallpaper carousel, ambient overlay — separate `runtimeThemeActive` & `lockedPalette` so reconnects/Settings never clobber it)
2. **Hyprland** (active/inactive borders, **Gradient Window Glow**, shadow tint, `hyprfocus` pulse)
3. **Terminal & Every Daily TUI:** Kitty (+ aligned fallback), Tmux (Refined Glass pills), Starship, Neovim (`colors/noxflow.lua` transparent + `lualine` + `noice.nvim` + `SIGUSR1` live reload), `delta`, `bat`, `lazygit`, `btop`, `yazi`, `fzf`, and `cava`
4. **Daily GUI Apps & Toolkits:** GTK3/GTK4 CSS, Qt palette, **VS Code** (`workbench.colorCustomizations` live snippet), **Obsidian** (dynamic CSS snippet), **Chrome** (dynamic Material You theme), **Discord/Vencord** & **Spotify/Spicetify** (if installed), and **`sddm/noxflow`**

### Contract C — Single-Source-of-Truth `noxd` + Flagship `noxctl` Architecture
- **Single Backend Invariant:** ALL system/audio/per-app-mixer/mic-camera-privacy/Bluetooth/power/media/lock/settings/dev-resources/live-build-activity state flows strictly through **`noxd` IPC** (shared by both NoxFlow QML and `noxctl`).
- **Hard cutover from the legacy shell settings CLI:** Strongly-typed Rust structs in `core/noxflow-config` with enum/range validation + JSON Schema export; `noxd` seeds `"settings"` on startup and saves atomically (`0600`); update every caller in `dotfiles` to `noxctl settings` and delete the legacy shell settings script.
- **Zero-copy EventBus & Native Providers:** `Arc<ProviderState>` envelopes + explicit `SubscriptionLagged` notice + `MALLOC_ARENA_MAX=2` in `noxd.service`. Native D-Bus (`iwd`/`networkd`), PipeWire (including **per-app volume streams** + **mic/camera/screen-share active privacy state**), media-aware session-lock/idle-inhibitor, live agent/build activity tracker, and on-demand Dev Resources (`PORTS.md` + Docker + sparklines) providers replace all shell polling; async artwork worker; sender-filtered MPRIS D-Bus rule.
- **Real Power & Profile Actions:** `Lock` (triggers native NoxFlow PAM Lockscreen via IPC/session), `Suspend`/`Reboot`/`PowerOff` (`org.freedesktop.login1` D-Bus with inhibitor awareness), `SetProfile`, `RefreshProviders`, `audio.send` error propagation.
- **Flagship `noxctl` CLI:** `logs --follow` streaming; `--json` everywhere (including structured errors); single surface table; `clap_complete` dynamic `CompleteEnv` completions on zsh `fpath`; plus `settings`, `watch`, `power`, `ai`, `work <project>`, `bridge`, `snapshot`, `brief`, `theme {apply,preview,variant,mode,lock}`, `shell reload`, `demo`, `studio {verify-sync,doctor}`, and unified `doctor [--full] [--json] [--perf] [--fix]`.

### Contract D — Single-Owner Setup, Private Submodule Secrets, Canonical Skills & Zero-Drift Docs
- **Single Installer Owner:** `setup/bootstrap.sh` owns all linking, unit installation (including `noxd.service`), snapshot hooks, and calls `setup/normalize-links.sh`, `setup/sync-skills.sh`, and `setup/refresh-completions.sh`. `Makefile` delegates install targets to `bootstrap.sh`.
- **Zero-Leak Secrets (`private/scripts` submodule):** SOPS/age-encrypted secret templates live in the optional `private/scripts` submodule and materialize to `~/.config/dotfiles/secrets.env` (`0600`) + `direnv` templates, guarded by a fast `pre-commit` secret-leak check. All `dotfiles` checks pass even when `private/scripts` is absent.
- **Canonical Skills Catalog:** Flat `ai/skills/<skill-name>/SKILL.md` linked by one idempotent `setup/sync-skills.sh` into `~/.agents/skills`, `~/.config/opencode/skills`, `~/.claude/skills`, and `~/.omp/agent/skills` without ever mutating tracked repo dirs.
- **Zero-Drift Docs:** Auto-generate `docs/KEYBINDS.md` and `SHELL_CHEATSHEET.md` sections from source (`hypr/conf/*.lua`, `aliases.zsh`, `tmux.conf`, `nvim/keymaps.lua`) and enforce freshness in `make verify`.

---

## 3. Wave 1 — P0 Security, Portability & Broken Infrastructure

### W1.1 — Zero-Leak Secrets (`private/scripts` SOPS + `secrets.env`) & History Purge Runbook
- **Files:** `zshrc:912`, `private/scripts/` (optional SOPS template), `.gitignore`, `docs/RUNBOOK.md`
- **Changes:** Remove literal `TINYFISH_API_KEY` from `zshrc:912`; source optional `~/.config/dotfiles/secrets.env` (`0600`, materialized from SOPS/age templates in `private/scripts/` when present) + `direnv` template; append manual key-rotation & `git-filter-repo` runbook to `docs/RUNBOOK.md` (do NOT rewrite history automatically).
- **Verify:** `git grep -i TINYFISH_API_KEY` returns zero literal key values.

### W1.2 — Fix Recursive Lazy `fzf` Loader
- **Files:** `zshrc:427-452` (migrated to `zsh/conf.d/50-tools.zsh` in W3.5)
- **Changes:** Set `_fzf_integration_loaded=1` before eval and invoke `command fzf --zsh` guarded by `(( $+commands[fzf] ))`.
- **Verify:** `zsh -i -c 'type fzf; fzf --version'` exits 0 cleanly.

### W1.3 — Fix `bootstrap.sh` (`noxd.service`, Remove `rofi`/`wlogout`, Delegate `Makefile`, Isolate Safety Tests)
- **Files:** `setup/bootstrap.sh`, `Makefile`, `setup/test-bootstrap-safety.sh`; delete `hypr/rofi/` and `hypr/wlogout/`
- **Changes:** Link `systemd/user/noxd.service` in `bootstrap.sh`; remove rofi linking & delete `hypr/rofi/` + `hypr/wlogout/`; invoke `normalize-links.sh`, `sync-skills.sh`, and `refresh-completions.sh` from `bootstrap.sh` with optional snapshot hook; make `Makefile` install targets delegate to `bootstrap.sh`; isolate `test-bootstrap-safety.sh` against a temp repo copy asserting `noxd.service` link/rollback and zero real-checkout mutation.
- **Verify:** `./setup/test-bootstrap-safety.sh` passes with zero checkout mutation.

### W1.4 — Fix Portability Gates & Tracked Absolute Symlinks
- **Files:** `ai/system/PORTS.md:3`, `ssh/config:1-2`, `setup/install-ssh-config.sh:9`, `code/vscode-user-settings.json:24`, `setup/test-installed-defaults.sh`, `setup/release-gate.sh`
- **Changes:** Remove hardcoded `/home/<user>/...` from `ai/system/PORTS.md:3` & `code/vscode-user-settings.json:24` (portable `~/.config/sops/age/keys.txt`); fix stale `install-ssh-config.sh` comment; extend `test-installed-defaults.sh` & `release-gate.sh verify-static` to reject tracked symlinks targeting `/...`, tracked `*.bak.*`, tracked `configs/omp/*.lock`, and common secret patterns.
- **Verify:** `bash setup/test-installed-defaults.sh && ./setup/release-gate.sh verify-static` exit 0.

### W1.5 — Fix `omp-offload` Skill Bug
- **Files:** `ai/skills/omp-offload/SKILL.md`
- **Changes:** Replace `--tools "read,grep,glob,find,lsp,bash"` with `--tools "read,grep,glob,bash"` (and note `--no-lsp`).
- **Verify:** `omp -p --no-session --no-lsp --tools "read,grep,glob,bash" --max-time 30s "Reply with OK"` exits 0.

### Wave 1 Gate
```bash
./setup/check-shell.sh --all && bash setup/test-installed-defaults.sh && ./setup/test-bootstrap-safety.sh
```

---

## 4. Wave 2 — Bleeding-Edge NoxFlow Desktop OS, Hyprland 0.57 Native Features & Matugen Pipeline

### W2.1 — Fix Critical NoxFlow QML Bugs & Delete Dead Files
- **Files:** `shell/noxflow/bar/Bar.qml:84,87,358-361`, `shell/noxflow/island/IslandRoutes.js:36-77,129-137`, `shell/noxflow/core/PanelController.qml:121-131`, `shell/noxflow/surfaces/launcher/Launcher.qml:279,462,495-497`, `shell/noxflow/components/IconButton.qml:31`, `shell/noxflow/bar/UpdatePill.qml`; delete `Diagnostics.qml`, `components/Surface.qml`
- **Changes:** Fix stuck island hover (`Bar.qml:358-361` — always pass `hovered`); deduplicate `quick-settings` trigger; wire `"updates"` trigger & geometry updates; route `workspace`/`health`/`connectivity`/`provider-health` to real panels; fix `PanelController.qml`; fix `Launcher.qml` scan latch & stray `""`; set `font.family: Theme.Tokens.iconFont` in `IconButton.qml:31` (12 broken buttons) and replace emoji/ASCII in `Capture.qml` with Nerd Font glyphs; delete dead files, unused `InstanceTracker`s, `ingressWarning`, and `guardsSeeded`.

### W2.2 — `Tokens.qml` Semantic Ladder, Liquid/Frosted/Solid Modes & Matugen Runtime State
- **Files:** `shell/noxflow/theme/Tokens.qml`, `shell/noxflow/config/Appearance.qml`, `shell/noxflow/shell.qml:145`, `shell/noxflow/surfaces/settings/SettingsPanel.qml:173`
- **Changes:** Single semantic surface ladder (`surfaceBase`, `surfaceCard`, `surfaceElevated`, `surfacePopover`, `glassOverlay`, `glassRimTop`, `shadowAmbient`); uniform `250ms` `ColorAnimation` on **all** color tokens; populate `textDisabled`/`surfaceInverse*`/`outlineStrong` in `loadRuntimeTheme`; delete dead `p.neutral` branch; support Matugen Dark/Light + scheme variants + **Liquid Glass / Frosted / Solid** mode; separate `runtimeThemeActive` & `lockedPalette` so reconnects/Settings never clobber wallpaper colors; align corner radii (`14/12/10`).

### W2.3 — Liquid Glass `ShaderEffect` Primitives (`NoxLiquidGlass`, `NoxGlassCard`, `NoxMotion`, `NoxScrollBar`, `NoxFocusRing`, `NoxSound`, Clamped `Tooltip`)
- **Files:** `shell/noxflow/components/`, `shell/noxflow/shaders/` (Qt6 `.frag` -> `.qsb`)
- **Changes:**
  1. `NoxLiquidGlass.qml`: genuine **Liquid Glass** refractive edge distortion & real-time backdrop blur using Quickshell **`ScreencopyView` + Qt6 `ShaderEffect` (`.qsb`)** for Dynamic Island, Bar, and Lockscreen, with instant fallback to `NoxGlassCard` (1px specular rim + layered shadow) or Solid mode.
  2. `NoxMotion.qml`: shared hover/press tokens, `15ms/item` staggered list entrances, sliding active-tab pill indicator.
  3. `NoxScrollBar.qml` (themed thin overlay scrollbar across all Flickables), `NoxFocusRing.qml` (`ControlTile` + all controls), content-sized screen-edge-clamped `Tooltip.qml`, consistent `Qt.PointingHandCursor`, improved `Toggle` off-state contrast.
  4. `NoxSound.qml`: subtle Linear/macOS micro-sounds enabled by default for screenshot shutter, notifications, and Pomodoro/build finish (toggleable in Settings).

### W2.4 — Cut `quickshell` RSS & Eliminate Subprocess Polling
- **Files:** `shell/noxflow/shell.qml:351-520`, `shell/noxflow/core/MorphSurface.qml:341-342`, `shell/noxflow/models/`
- **Changes:** Lazy-mount `Dashboard`, `SettingsPanel`, `Capture`, `Atlas`, `PowerOverlay`, `WallpaperCarousel`, `ScratchpadNote`, and `WorkspaceOverview` behind `Loader { active: isOpen || closing }`; clamp `MorphSurface` Calendar (650px) & Sync (680px) to `availableHeight`; remove QML `pw-dump` (1s) and `session-lock-state.sh` (1s) polling in favor of **`noxd` IPC providers** (Contract C); replace per-monitor 3s `node ctl.js` spawns with single shared `AiBridgeModel` (15–30s adaptive HTTP/socket ping, paused when inactive); run `CavaModel` (`cava` raw stdout) **only while audio plays** (0% CPU when silent); cache `WeatherModel` ≥30 min.

### W2.5 — Native PAM Lockscreen, Live `ScreencopyView` Overview/`Alt+Tab`, Power Overlay, Launcher 2.0, Clipboard 2.0, Capture 2.0 (`wayfreeze`+`satty`), Carousel, Scratchpad & `Atlas`
- **Files:** `shell/noxflow/surfaces/{lockscreen,overview,power,launcher,clipboard,capture,wallpaper,scratchpad,atlas}/`, `hypr/conf/40-binds-launch.lua`; retire `hypr/hyprlock.conf`
- **Changes:**
  1. **Native Quickshell PAM Lockscreen (`LockScreen.qml`):** Replaces `hyprlock` via `WlSessionLock` + PAM — Liquid Glass styling, **keystroke-reactive glass ripple/glow**, wrong-password spring-shake, PAM ring, live `cava` spectrum, weather/calendar/battery/Caps-Lock, and **media-aware idle inhibition**.
  2. **Live 60fps `ScreencopyView` Workspace Overview (`Super+Tab` / 3-finger up) & `Alt+Tab` Switcher:** Real-time video window thumbnails natively in QML (zero `hyprexpo` plugin breakage) + live window hover previews on Bar workspace pills.
  3. **Power Overlay (`Super+X`):** Keyboard-navigable (`h/j/k/l`, `1-5`, `Esc`) Lock/Suspend/Reboot/PowerOff/Logout backed by `noxd`.
  4. **Context-Aware Launcher 2.0 (replaces Rofi):** Staggered entrances + prefix modes: Apps & recent screenshots (default), `>` commands/`noxctl` (`>power`, `>monitor`, `>theme`, `>flow`, `>shader`, `>demo`), `@` projects (`noxctl work`), `#` Tmux sessions, `/` Chrome tabs (`nox-browser-bridge`), `!timer <dur>` Island Pomodoro, `=` calculator, `:` Nerd icons, `?` keybinds.
  5. **Clipboard Manager 2.0 (`Super+V` — strictly preserved!):** Live image thumbnails, inline hex-color swatch dots, pinned snippets, instant paste-on-Enter (`wtype`/`ydotool`).
  6. **Pro-Grade Capture 2.0 (`Capture.qml` + `wayfreeze` + `satty`):** Instant `wayfreeze` compositor freeze -> `grim`+`slurp` -> CleanShot-style floating bottom-right preview with 1-click Copy / **Annotate in `satty`** (with 1-click API-key blur redaction & callouts) / Pin-to-Screen / OCR (`tesseract`/`nox-ocr`) / **Eyedropper (`hyprpicker` OKLCH/hex/WCAG)** / **Screen Translate** / **"Ask AI about Region"** (cropped region -> local vision/Gemini/OMP).
  7. **Wallpaper Carousel (`Super+W`) + Empty-Workspace Ambient Overlay:** Horizontal frosted thumbnail strip with hover preview, palette swatches, "Lock palette", Dark/Light & Matugen variant picker, static vs `mpvpaper` live wallpaper toggle, multi-monitor mode + auto-hiding empty-workspace clock/media overlay.
  8. **Quick Floating Scratchpad (`Super+N`)** synced to Obsidian inbox + **Live Keybind HUD (`Atlas.qml`, `Super+?`)** auto-parsed from `hypr/conf/*.lua`, `tmux.conf`, and `nvim/keymaps.lua`.

### W2.6 — Switchable Bar, Dynamic Island (OSDs + Live Build/Agent Activity + Voice Waveform + Per-App Audio + Privacy Dot), Flow State, Live Hyprland Tuner & Dev Dashboard
- **Files:** `shell/noxflow/bar/`, `shell/noxflow/island/`, `shell/noxflow/surfaces/{notifications,media,controlcentre,settings,dashboard,aibridge}/`
- **Changes:**
  1. **Switchable Bar (`Top Floating Pills` / `Edge-to-Edge` / `Caelestia Vertical Left Rail`):** Liquid Glass pills, animated active-workspace morphing pill with live `ScreencopyView` hover preview, populated `special:*` indicators, calm contextual battery/thermal/dGPU-awake pill, **pulsing amber Mic/Camera/Screen-Share Privacy Dot** (from `noxd`), and auto-dimmed ultra-minimal mode in fullscreen/Flow State.
  2. **Dynamic Island:** Spring morphing; mouse-wheel volume/brightness scrub; live OSD pills (Volume, Brightness, Mic-Mute, Caps-Lock, Power-Profile, Keyboard-Backlight); **Live Agent & Build Activity Pill** pulsing softly while `omp`/`opencode`/`cargo`/`pnpm` runs in background (elapsed time + progress + click-to-jump to that Tmux pane); **Live Voice Dictation Waveform Pill** when Push-to-Talk (`Super+Alt+V`) is held; Media Card 2.0 with blurred album-art glow, live `cava` spectrum, 1-click output switcher, and **Per-App Volume Sliders** (Chrome/Spotify/Discord via `noxd` PipeWire provider).
  3. **Flow State (`Super+Shift+F`):** Focus profile + DND + ultra-minimal dimmed bar + optional Grayscale Focus shader + Island Pomodoro timer, cleanly restoring previous state on exit.
  4. **Notifications 2.0:** App grouping + "Dismiss app group", auto-DND on fullscreen/screen-share, "Copy OTP" action, click-to-focus routing for `long-cmd-notify`.
  5. **Live Interactive Hyprland Tuner (`SettingsPanel.qml`):** Real-time sliders for gaps, rounding, blur size/passes/variants, border, gradient glow, animation speed, Bar layout, **Liquid/Frosted/Solid** mode, Matugen variant/Dark-Light, and soundscape toggle — all persisted via `noxd`.
  6. **Quick Settings & `AiBridgePanel` 2.0:** Sliding active-tab pill; Monitor Layout Switcher; `hyprsunset` night-light + auto schedule; GLSL Shader toggles (**Anti-Flashbang**, **Grayscale Focus**, **Warm Reading**); 1-click **Demo Workspace** privacy preset; Power Profile + 80% battery conservation; Bluetooth battery % + Wi-Fi signal bars + 1-click reconnect + Tailscale/VPN exit-node toggle; `hypr-phone` widget (`special:phone`); Weather + Calendar Agenda; `AiBridgePanel` with live Chrome tabs, "Copy Markdown link", 1-click restart.
  7. **Developer Dashboard (`Dashboard.qml`):** **AI Mission Control** (`llama-router` model + 6 GB VRAM gauge + active agent Tmux panes + 1-click lane switch) + **Live Dev Resource Drawer** (real-time CPU/RAM/VRAM/Wi-Fi sparklines, top 5 memory hogs with 1-click kill, and **Active Dev Ports from `PORTS.md` & Docker Containers** with 1-click open/stop — fed by `noxd`).

### W2.7 — Hyprland 0.57 Native Lua Layouts, Events, Privacy, Plugins, Shaders, Gestures & Zero-Flicker Boot
- **Files:** `hypr/conf/{10-general,20-monitors,30-animations,40-binds-launch,50-binds-layout,70-windowrules,95-plugins}.lua`, `hypr/shaders/` (new), `uwsm/`, `hypr/scripts/session-critical.sh`
- **Changes:**
  1. **Hyprland 0.55–0.57 Native Core (`10-general.lua`, `30-animations.lua`, `20-monitors.lua`):**
     - `render:new_render_scheduling = true` (dynamic triple buffering = zero Intel iGPU stutter).
     - `cursor:warp_on_monitor_change = true` + 0.57 **focus-click input swallowing** + **FP16 Color Management / ICC profile** support (`20-monitors.lua`).
     - `groupbar:disable_when_only = true` (clean auto-hiding stacked tabs inside any tile).
     - `dim_inactive = true` (`0.06`), `motion_blur.enabled = false`, **Matugen-synced Gradient Window Glow** (`0.56`), **0.57 Blur Variants**, ultra-subtle **0.57 Window Wobble** ONLY on floating/PiP windows (`no_wobble` on tiled windows), tighter springs, smart gaps, `swww`/`awww` shader transitions + optional battery/fullscreen-aware `mpvpaper`.
  2. **Native 0.55–0.57 Lua Scrolling Layout & Spatial Workspace Worlds (`hl.on(...)`):**
     - Configure native Hyprland Lua scrolling layout (`scroll_move`, `fit_into_view`, `expel`, `consume`, `auto_consuming`) — zero third-party `hyprscrolling` plugin!
     - Wire native `hl.on(...)` hooks: WS 2 (Code) auto-uses scrolling + smart gaps; Screen-Share auto-enables DND + `noscreenshare`; Media auto-enables cinema/warm rules — zero bash/socat daemons!
  3. **Minimal High-Value Plugins (`95-plugins.lua`):** `hypr-dynamic-cursors` (subtle velocity tilt + shake-to-find) and `hyprfocus` (crisp focus-lock pulse).
  4. **Privacy, Demo Workspace & GLSL Shaders (`hypr/shaders/`, `70-windowrules.lua`):**
     - `noscreenshare` rules on `.env`/SOPS/password/Obsidian/banking windows + **0.57 Native Workspace Sharing** + 1-key **"Demo Workspace"** preset.
     - GLSL shaders: `anti-flashbang.glsl` (per-window dark invert), `grayscale-focus.glsl`, `warm-reading.glsl`.
     - App-aware per-workspace rules (Chrome/Docs -> WS 1, Kitty/Neovim -> WS 2, AI/Agents -> WS 3, Comms/Music -> WS 4), centered blurred floating dialogs/file-pickers, `special:{term,ai,music,phone}` scratchpads, **1-Key Picture-in-Picture (`Super+Shift+P`)**, and 1:1 macOS-grade 3/4-finger trackpad gestures.
  5. **Zero-Flicker Boot:** Audit `sddm/noxflow` -> `uwsm` -> `hyprland.lua` -> `noxflow-shell.service` sequencing for seamless fade-in.

### W2.8 — Matugen/OKLCH Full-Ecosystem `theme-sync.sh`, `hyprcursor`, Icons, `sddm/noxflow` & `hypr/scripts/` Cleanup
- **Files:** `hypr/scripts/theme-sync.sh`, `theme/`, `sddm/noxflow/`, `fontconfig/fonts.conf`, `cursor/`, `hypr/scripts/`
- **Changes:**
  1. Upgrade `theme-sync.sh` to Matugen/OKLCH perceptual Material-3 engine (Dark/Light, variants, `lockedPalette`, `mpvpaper` frame extraction) fanning out to NoxFlow, Hyprland (borders + Gradient Glow), Kitty, Tmux, Starship, Neovim (`SIGUSR1`), `delta`, `bat`, `lazygit`, `btop`, `yazi`, `fzf`, `cava`, GTK3/4, Qt, **VS Code**, **Obsidian**, **Chrome**, **Vencord**, **Spicetify**, and **`sddm/noxflow`**.
  2. Configure native vector **`hyprcursor`** (`HYPRCURSOR_THEME`, size `24`) + accent-synced icon theme (`Papirus-Dark`/`Tela`) across Hyprland/GTK/Qt/XWayland; audit `fontconfig/fonts.conf`.
  3. Audit the ~28 unreferenced `hypr/scripts/` candidates + `cliphist-ipc.py`/`cliphist-ui.py` and delete confirmed dead scripts.

### Wave 2 Gate
```bash
./setup/check-shell.sh --all && hyprctl configerrors && (command -v qmllint >/dev/null && qmllint shell/noxflow/shell.qml || true)
```

---

## 5. Wave 3 — Rust Core (`noxd`), `noxctl` CLI, `scx_lavd`, `mise`, `mergiraf`, Voice Dictation & Flagship DX

### W3.1 — `noxd` Real Actions, Error Propagation & IPC Hardening
- **Files:** `core/noxd/src/main.rs`, `core/noxflow-ipc/src/lib.rs`, `core/noxd/src/lib.rs`
- **Changes:** Implement `Lock` (triggers native NoxFlow PAM Lockscreen via IPC/session), `Suspend`/`Reboot`/`PowerOff` (`org.freedesktop.login1` D-Bus with inhibitor awareness), `RefreshProviders`, `SetProfile`; propagate `audio.send` errors; reject protocol version `> u32::MAX`; return `UnknownProvider`; preserve partial frames across read timeouts; recover from mutex poisoning; cap connections/subscriptions; downgrade normal disconnects to `debug`; replace 50ms accept sleep with blocking/poll.

### W3.2 — `noxd` Zero-Copy EventBus, RSS Reduction & Full Native Providers (Single Source of Truth)
- **Files:** `core/noxd/src/lib.rs`, `core/noxd/src/providers/{media,network,pipewire,session_lock,dev_resources,activity}.rs`, `systemd/user/noxd.service`
- **Changes:**
  1. Zero-copy `Arc<ProviderState>` envelopes + explicit `SubscriptionLagged` notice + `Environment=MALLOC_ARENA_MAX=2` in `noxd.service`.
  2. Sender-filtered MPRIS D-Bus rule + async artwork fetch worker.
  3. Native D-Bus (`iwd`/`networkd`) replacing 2s `iwctl`/`ip` shelling (delete dead NetworkManager code).
  4. Native **PipeWire provider** exposing master + **per-app audio streams** (Chrome/Spotify/Discord) + **active mic/camera/screen-share privacy state** for the pulsing amber dot.
  5. Native **media-aware session-lock/idle-inhibitor**, **Live Agent/Build Activity** (`omp`/`opencode`/`cargo`/`pnpm` running state + Tmux pane target), and on-demand **Dev Resources** (`PORTS.md` + Docker + sparklines) providers.

### W3.3 — Strongly-Typed Settings Migration (Legacy Shell CLI Hard Cutover)
- **Files:** `core/noxflow-config/src/`, `core/noxd/src/settings.rs`, `core/noxd/src/main.rs:837-893`, `cli/noxctl/src/main.rs`; delete the legacy `hypr/scripts` settings CLI
- **Changes:** Strongly-typed Rust structs in `core/noxflow-config` with enum/range validation + JSON Schema export (covering Live Hyprland Tuner, Bar layout, Liquid/Frosted/Solid, Matugen variant/Dark-Light, soundscape, `lockedPalette`, Flow State); seed `"settings"` on startup; atomic `0600` saves; add `noxctl settings {get,set,list,reset,schema,validate}`; **hard cutover** updating every caller in `dotfiles`, fixing `docs/NOXFLOW_CONFIG.md` & `settings/defaults.json`, and deleting the legacy shell settings script.

### W3.4 — Flagship `noxctl` CLI, Dynamic Completions (`CompleteEnv`), Ricing Loop & Telemetry
- **Files:** `cli/noxctl/src/`, `cli/noxctl/Cargo.toml`, `setup/refresh-completions.sh` (new); delete nested `Cargo.lock`s
- **Changes:** Fix `logs --follow` streaming; `--json` everywhere (including structured errors); single surface table; add `watch`, `power`, `ai`, `work <project>` (4-window Tmux `nvim/agent/dev/git` + worktrees), `bridge`, `snapshot`, `brief`, `theme {apply,preview,variant,mode,lock}`, `shell reload`, `demo`, `studio {verify-sync,doctor}`, and unified `doctor [--full] [--json] [--perf] [--fix]` (benchmarking Zsh <100ms, stack RSS <250 MiB, idle wakeups, `scx_lavd` active, NVIDIA `D3cold`); wire `clap_complete` dynamic `CompleteEnv` + `setup/refresh-completions.sh` caching completions for `noxctl`, `gh`, `just`, `cargo`, `rustup`, `pnpm`, `docker`, `kubectl`, `tailscale`, `omp`, `mise`, `rg`.

### W3.5 — Modular Zsh (`zsh/conf.d/`), `mise`, `mergiraf`, `long-cmd-notify`, `gwt` 2.0, Starship & Zero-Drift Docs
- **Files:** `zshrc`, `zsh/conf.d/{00-env,10-path,20-history,30-plugins,40-completions,50-tools,60-prompt,90-local}.zsh`, `zsh/startup.zsh`, `aliases.zsh`, `bashrc`, `starship.toml`, `git/`, `setup/generate-keybind-docs.py`, `SHELL_CHEATSHEET.md`; delete `zsh/git-functions.zsh`
- **Changes:**
  1. Split 920-line `zshrc` into `zsh/conf.d/*.zsh`; deduplicate `PATH` via `typeset -U path`; **replace `nvm` + scattered version managers with `mise`** (honoring `.nvmrc`/`.python-version`/`.mise.toml` in <1ms; align `bashrc` too).
  2. Configure **`mergiraf`** as syntax-aware AST git merge driver (Rust/TS/JS/JSON/YAML/TOML) alongside `delta` & `lazygit`.
  3. Keep `zsh-autocomplete`, remove `fzf-tab`, drop `zsh-vi-mode` if conflicting, guard `terminfo[kcbt]`, prepend `~/.cache/zsh/completions` to `fpath`.
  4. Disable duplicate zsh `RPROMPT`; polish `starship.toml` (hide local `user@host`, red `error_symbol = "✗"`, trim unused languages, sync Matugen palette).
  5. Async weekly `dev-doctor`; on-demand `zsh-history-repair`; cached `gh extension list`; add `long-cmd-notify` (>10s unfocused command -> click-to-focus NoxFlow notification + gentle chime + live Island activity hook); upgrade `gwt` 2.0 (`.env*`, shared `CARGO_TARGET_DIR`/`pnpm`, `noxctl work`, `gwt clean`, `gwtp`).
  6. Delete `zsh/git-functions.zsh`, remove `grep=rg` footgun, add `v`/`vim -> nvim`, `y -> yazi`, `${EDITOR:-nvim}`, guard `$SCRIPTS_BIN`, and auto-generate `docs/KEYBINDS.md` + `SHELL_CHEATSHEET.md` from source (verified in `make verify`).

### W3.6 — Kitty & Tmux Flagship Cohesion
- **Files:** `kitty/kitty.conf`, `kitty/kitty-dashboard.zsh`, `tmux/tmux.conf`, `tmux/{tmux-project-cockpit,tmux-sessions,tmux-help}`
- **Changes:**
  1. **Kitty:** Dashboard (`noxctl brief`) only on `Ctrl+Shift+D`; `[[ -z "${TMUX:-}" ]]` guards; `confirm_os_window_close 2`; `/usr/bin/zsh -l` in quick-action tabs; align cursor blink & fallback palette; Kitty hints (`Ctrl+Shift+E` URLs, `Ctrl+Shift+P` `file:line` -> Neovim); **semantic command-block navigation** (`Ctrl+Shift+Z`/`X` jump between outputs + 1-key copy last output, without AI auto-pipe); ANSI Neovim scrollback pager; `inactive_text_alpha 0.78`.
  2. **Tmux:** Refined Glass status pills (synced accent, compact lengths, zero CPU/battery forks); prune overlapping TPM plugins; `@resurrect-capture-pane-contents 'off'`; prefix-only `h/l`; OSC 52 clipboard & `Ctrl+h/j/k/l` smart-splits with Neovim; `tmux-project-cockpit` via `zoxide` + `git worktree list` + `noxctl work`; `#{pane_current_path}` in `tmux-sessions`.

### W3.7 — IDE-Grade Neovim (`colors/noxflow.lua` Live Reload, `smear-cursor`, `diffview`, `noice`, AI Side-Pane)
- **Files:** `nvim/colors/noxflow.lua` (new), `nvim/lua/noxflow/core/{init,keymaps}.lua`, `nvim/lua/noxflow/plugins/{ui,syntax,lsp,editor,agents,testing}.lua`, `nvim/GUIDE.md`
- **Changes:** `colors/noxflow.lua` transparent + synced `lualine` + `SIGUSR1` live reload; activate `qmljs`/`gitcommit`/`diff`/`regex`/`markdown_inline` Treesitter; `exepath("qmlls")` fallback; `conform` 3000ms; Python (`pyright`/`ruff`) + Go (`gopls`) LSPs; `js-debug-adapter`; `trouble.nvim`; `:NoxHealth`; add **`smear-cursor.nvim`** + smooth scrolling, `diffview.nvim`, glass `noice.nvim`, branch/worktree auto-session restore, `smart-splits.nvim`, and `<leader>aa` AI/OMP side-pane toggle; consolidate duplicate `snacks.nvim` specs & fix `<leader>?`/`<C-p>`.

### W3.8 — VS Code, MIME Defaults, Arch `scx_lavd` & Global Push-to-Talk Voice Dictation
- **Files:** `code/{vscode-user-settings.json,code-flags.conf}`, `mime/mimeapps.list`, `setup/install-scx-lavd.sh` (new), `system/ai/nox-whisper` (revived)
- **Changes:**
  1. VS Code: managed `/usr/bin/zsh -l` terminal + `JetBrainsMono Nerd Font` + dynamic `workbench.colorCustomizations`; remove obsolete `UseOzonePlatform`.
  2. MIME: reconcile `codex`/`antigravity`/`munderdifflin`; `image/*` -> `loupe`, PDF -> `zathura`/`evince`, keep `dolphin` + `yazi` (`y`).
  3. **`scx_lavd` (`sched-ext`):** Install & configure `scx-scheds` + `scx_loader` (`scx_lavd`) cleanly via `setup/install-scx-lavd.sh` (verifying kernel `sched_ext` support) so heavy Rust/Docker/LLM builds never stutter desktop or audio.
  4. **Global Push-to-Talk Local Voice Dictation (`nox-whisper` 2.0):** Revive `system/ai/nox-whisper` using PipeWire + local `whisper.cpp`/`faster-whisper` + `wtype` injection -> bound to `Super+Alt+V` (preserving `Super+V` for Clipboard!) -> pulses live waveform pill in Dynamic Island while held.

### Wave 3 Gate
```bash
cargo test --workspace && cargo clippy --workspace --all-targets && zsh -n zshrc aliases.zsh zsh/conf.d/*.zsh && zsh -i -c exit && noxctl doctor --json --perf
```

---

## 6. Wave 4 — Systemd, Studio Automation, Unified AI Skills & Dotfiles Hygiene

- **W4.1 — Failing Systemd Units & Studio Drift:** Disable `noxctl-docs-sync.timer`; manage `nox-playbook@.{service,timer}` with bridge-reachability pre-check (clean info log + subtle NoxFlow notification + exit 0 when offline); reconcile `noxorigin-growth-os.service` & add `noxorigin-social-autopilot.{service,timer}`; `chmod +x scripts/verify-*`, JSON-escape `scripts/verify`, harden `scheduled-sync.sh` & `social-autopilot.py`.
- **W4.2 — Studio Git Hooks + Git-LFS + Secret Guard:** Wire all repo hooks into `~/.config/git/hooks/` chaining Git-LFS seamlessly; keep studio branch/snapshot protections scoped to `noxorigin`/`dotfiles`/`noxloops`; add fast `pre-commit` secret-leak guard.
- **W4.3 — `system/` Scripts & `llama-router`:** Clean/restore broken `local-docs-refresh.sh` & orphan `.pyc`s; guard `AI_PYTHON` in `nox-ai-health.sh`; replace blind `sleep 2` in `llama-router.sh` with HTTP `/health` readiness polling; fix `usage()` slicing; validate `SHARED_MARKER` & `--template` in `render-preset.py`.
- **W4.4 — Flat Canonical Skills Catalog & AI Truth Table:** Consolidate ALL skills into flat `ai/skills/<skill-name>/SKILL.md` (convert loose `ai/skills/*.md`, deduplicate `configs/claude/skills/`, include `omp-offload` & Expo skills); create `setup/sync-skills.sh` linking into `$HOME/.agents/skills`, `$HOME/.config/opencode/skills`, `$HOME/.claude/skills`, `$HOME/.omp/agent/skills` without mutating repo; delete 4 tracked absolute symlinks; delete stray `.opencode/opencode.json`, untrack `configs/omp/config.yml.lock`, retire orphaned OpenCode instructions/specs, create `ai/README.md` + unified `setup/test-ai-config.sh`.
- **W4.5 — Full Hygiene Sweep, Disk Reclaim & `make verify`:** Delete 205 `.bak.*`, stale `.ai/state.md`, `.agent/` placeholders, dead `tests/rag/` & `system/rag/`, `.ruff_cache/`, `.headroom/`, `.codegraph/`, `.opencode/node_modules/` (62 MB), clean `target/` (4.3 GB — rebuild release binaries at end); fix root-owned `logs/`; harden `.gitignore`; add `make verify` running `check-shell.sh --all`, `test-installed-defaults.sh`, `test-ai-config.sh`, isolated `test-bootstrap-safety.sh`, doc-freshness (`KEYBINDS.md` + `SHELL_CHEATSHEET.md`), `cargo test --workspace`, and `qmllint`.

### Wave 4 Gate
```bash
make verify && systemctl --user --failed
```

---

## 7. Wave 5 — Sibling Codebases Cleanup & Cross-Repo Standardization (`~/Documents/code/`)

> **Reminder:** Never push, force-push, create remotes, or rewrite history without explicit user sign-off. Prepare clean verified local state, audit with `noxctl studio doctor`, and pause before remote mutations.

- **W5.1 — `pmtc/pmtc-website`:** Verify `pnpm build`, fold `wip/checkpoint-2026-12-26` onto `main`, add canonical `justfile` (`dev`/`check`/`test`), queue `gh repo create pmtc-website --private --source=. --remote=origin --push`.
- **W5.2 — `trackMe`:** Untrack `.idea/`, `backups/*.sql.gz`, `chat-export.json`, `frontend/logs.txt` + `.gitignore` (`.codegraph/`); **keep `frontend/android/app/debug.keystore` tracked**; fix hardcoded `ROOT` in `justfile`; tag old `main` as `archive/pre-web-console`, promote `web-console` to `main`, prune stale `worktree-agent-*` branches; queue deleting 244 MB local APKs & push.
- **W5.3 — `noxflow-dojo`:** Verify & commit 23 dirty files, untrack `playwright-report/` & `test-results/`, replace no-op `lint` with real linting, add `README.md` & `justfile`.
- **W5.4 — `noxplate`, `noxplay`, `nox-colors`:** Pin `nox-colors` deps (remove `"latest"` & dual lockfile, commit 3 dirty SW fixes); verify & commit `noxplate` staged HTTP policies; verify `noxplay` & update `STATE.md`; standardize `scripts/verify*` via `noxctl studio verify-sync` and run `noxctl studio doctor`.
- **W5.5 — `hypr-phone`, `author-clipboard`, `threadhawk`, `BLOCKERS.md`:** Reconcile `hypr-phone` onto `main` + `./install-global.sh`; save `author-clipboard` 3,209-line July stash onto `archive/wayland-command-center-spec` + merge `dev` into `main` + queue deleting stale dependabot branch; add GitHub Actions CI to `threadhawk` + queue push; archive completed `~/Documents/code/BLOCKERS.md`.
- **W5.6 — `archive-code` (Disk Reclaim Only):** Strip ONLY regenerable build dirs (`node_modules`, `.venv`, `.turbo`, `dist`) inside `~/Documents/code/archive-code/`. **Do NOT touch git branches, commits, worktrees, `.env` files, or `ARCHIVE-MANIFEST.md`.**

---

## 8. Parallel `omp-offload` Dispatch Cookbook

- **Wave 1:** Parallel A (W1.1+W1.2 `zshrc`), B (W1.4 portability gates), C (W1.5 `omp-offload/SKILL.md`) -> sequential W1.3 (`bootstrap.sh`, `Makefile`, isolated safety tests).
- **Wave 2:** Parallel A (W2.1+W2.2+W2.3 `Tokens`, `NoxLiquidGlass`/`.qsb`, `NoxMotion`, `NoxSound`, dead QML), B (W2.7 `hypr/conf/*.lua`, `hypr/shaders/`, `uwsm`), C (W2.8 Matugen `theme-sync.sh` full GUI+TUI fan-out, `sddm`, `hyprcursor`, `fontconfig`, `hypr/scripts` prune) -> sequential W2.4+W2.5+W2.6 (lazy modals, native PAM Lockscreen, `ScreencopyView` Overview/`Alt+Tab`, Power Overlay, Launcher 2.0, Clipboard 2.0, Capture 2.0, Carousel, Scratchpad, `Atlas`, switchable Bar, Island OSDs/Activity/Waveform/Mixer, Flow State, Live Hyprland Tuner, Dev Dashboard).
- **Wave 3:** Parallel A (W3.1–W3.4 `core/` + `cli/noxctl/`), B (W3.5 `zsh/conf.d/`, `mise`, `mergiraf`, `long-cmd-notify`, `gwt` 2.0, `starship.toml`, auto-gen docs), C (W3.6 `kitty/`, `tmux/`), D (W3.7 `nvim/` + W3.8 `code/`, `mime/`, `scx_lavd`, `nox-whisper` 2.0).
- **Wave 4:** Parallel A (W4.1 `systemd/studio/`, `scripts/` + W4.2 `git/hooks/`), B (W4.3 `system/`), C (W4.4 `ai/skills/`, `setup/sync-skills.sh`, `configs/{opencode,omp,claude}/`) -> sequential W4.5 (hygiene sweep + `make verify`).
- **Wave 5:** Parallel one `omp -p --cwd "$HOME/Documents/code/<repo>"` per independent sibling repo.

---

## 9. Visual, UX & Performance Acceptance Checklist (Mandatory Final Gate)

- [ ] **Automated Gates:** `make verify` 100% PASS; `systemctl --user --failed` = 0 units; `hyprctl configerrors` empty.
- [ ] **Performance Targets (`noxctl doctor --perf`):**
  - [ ] Zsh cold start `< 100ms` with `mise` active and zero stderr warnings.
  - [ ] Combined `quickshell` + `noxd` idle RSS `< 250 MiB` (down from ~583 MiB baseline).
  - [ ] `scx_lavd` active and zero frame/audio drops under a parallel `cargo build`.
  - [ ] Zero idle `pw-dump` / `node` / `iwctl` / `cava` CPU wakeups when silent; NVIDIA dGPU reaches `D3cold` on battery.
- [ ] **Visual & Workflow Showcase (verify live + screenshot captures):**
  - [ ] **Liquid Glass & Bar:** Refractive `ShaderEffect` Liquid Glass behind Island/Bar/Lockscreen + instant Liquid/Frosted/Solid & Top Floating/Vertical Rail toggles; live `ScreencopyView` 60fps window previews on Bar workspace hover & `Alt+Tab` & Workspace Overview.
  - [ ] **Hyprland 0.57 Native Features:** Native Lua scrolling layout + Spatial Workspace Worlds (`hl.on`), Matugen Gradient Window Glow, 0.57 Blur Variants, floating-only Window Wobble, `disable_when_only` Groupbars, `noscreenshare` privacy shield + Demo Workspace, `hyprcursor` vector cursor.
  - [ ] **Matugen Full-Ecosystem Sync:** Switch wallpaper via `Super+W` Carousel -> zero-flash 250ms cross-fade across NoxFlow, Hyprland, Kitty, Tmux, Starship, open Neovim (`SIGUSR1` + `smear-cursor`), `delta`, `bat`, `lazygit`, `btop`, `yazi`, `fzf`, `cava`, GTK/Qt, VS Code, Obsidian, Chrome, and Dark/Light toggle.
  - [ ] **Flagship Flows:** Native keystroke-reactive PAM Lockscreen, `Super+V` Clipboard 2.0, `Super+Alt+V` Push-to-Talk Whisper dictation -> Island waveform -> `wtype`, `wayfreeze`+`satty` Capture 2.0 (+ Eyedropper/OCR/Translate/Ask AI), Live Agent/Build Island Pill, Per-App Audio Mixer + pulsing amber Privacy Dot, Flow State (`Super+Shift+F`), `Super+N` Scratchpad, `Super+Shift+P` PiP, `noxctl work`, and `Dashboard` Dev Ports/Docker drawer.

---

## 10. Manual User Sign-Off Checklist (Execute Only After User Approves)

1. Rotate `TINYFISH_API_KEY` at the provider and optionally run `git-filter-repo` history purge in `dotfiles`.
2. Approve `gh repo create` + initial push for `pmtc/pmtc-website`.
3. Approve `git push` across updated sibling repos (`trackMe`, `noxplay`, `threadhawk`, `noxflow-dojo`, `noxplate`, `nox-colors`, `hypr-phone`, `author-clipboard`) and remote branch cleanup.
4. Approve deleting the 244 MB ignored `.apk` files in `trackMe/` and `archive-code` build dirs (`node_modules`/`.venv`/`.turbo`/`dist`).
5. Merge `overhaul/2026-12` into `namik` in `dotfiles` after final `make verify`, `noxctl doctor --perf`, and Section 9 Visual Acceptance Checklist pass.
