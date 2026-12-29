# NoxFlow desktop UX and reliability audit

2026-12-30 · `overhaul/2026-12` · desktop sources reviewed at `f920686`

## Where to start

1. **Repair locking.** The running shell failed to load the lockscreen, and the lock wrapper can report success while the desktop is still unsecured. Fix that before relying on idle lock or suspend.
2. **Make ordinary controls dependable.** The live smoke run hit a shell-to-daemon disconnect. The display panel and clipboard have code paths that can silently do nothing or act on the wrong state. Follow each action from intent to confirmed result.
3. **Make the desktop readable and predictable.** The first thing the bar shows is a dense mix of system state and studio telemetry. The first Control Centre page has weather, agenda, automation and display cards, while audio and network sit behind short tab labels. Simplify the hierarchy, then validate keyboard, mouse and touchpad together.

macOS and GNOME are useful references for the experience to aim for. The switcher previews the action before committing it. Core settings are easy to find. Changes have visible consequences, and display mistakes can be reversed. Text and controls stay usable across backgrounds, scaling and input modes. NoxFlow can meet those expectations with its existing tiling model and visual identity.

## What actually ran

| Status | Check | Result |
| --- | --- | --- |
| OBSERVED | `hyprctl configerrors` and `hyprctl -j monitors all` | Hyprland 0.57.2 had no reported configuration errors. One active `eDP-1`, 1920×1080, 144 Hz, scale 1. The panel layer was 44 pixels high. |
| OBSERVED | `systemctl --user --failed`, `noxctl provider list`, `busctl --user list` | Zero failed user units. Shell and daemon active with zero restarts. Twelve daemon providers reported available at the instant queried. Quickshell owned `org.freedesktop.Notifications`. The GTK and Hyprland portals, PipeWire and WirePlumber were running. |
| OBSERVED | `./setup/check-noxflow-load.sh` | Failed on the running invocation. It reported the lock component failure and a loader binding loop, recurrent heartbeat warnings and ping timeouts, a TextField Escape handler warning, a weather fetch error, and a Qt host-portal registration warning. |
| OBSERVED | `bash tests/smoke/test-noxflow-surfaces.sh` | **33 passes, 1 failure.** All thirteen open/close command pairs returned success. A notification layer survived close and immediate reopen. Two new journal warnings showed a missed heartbeat and socket disconnect. The script closed the test surfaces and found no remaining full-screen shell layer. |
| OBSERVED | `./setup/release-gate.sh verify-static` | Passed all six checks. |
| OBSERVED | `./setup/release-gate.sh verify-integration` | Failed the Rust stage at formatting. All fifteen other subchecks passed, including QML lint, shell test suites, unit validation, bootstrap safety and keybind documentation. The Rust stage stops before Clippy and its test loop when formatting fails. See QA-02. |
| OBSERVED | Live bar and Control Centre capture | The bar drew workspace and window context, clock, connectivity, temperature, audio and battery, AI, notifications and updates. This capture showed a red `92°` without a visible sensor label, `AI 4`, a bell with `25`, and `UP 18` in the same row. The rendered Control Centre showed unavailable weather, a one-monitor layout card and an enabled-looking Mirror action. |
| UNVERIFIED | Interactive hardware and workload matrix | Lock and suspend were not triggered. HDMI, mixed DPI, physical keyboard and touchpad, app/chooser interaction, a real screen-share session, audio routing, pairing and actual capture outputs were outside the live sample. No persistent diagnostic artifacts or desktop changes were made. |

**Evidence labels.** `OBSERVED` includes direct runtime observation and explicitly labeled source traces. A source trace can establish a control-flow defect while leaving its visible failure unverified. `UNVERIFIED` marks behavior that needs a reproduction. `RECOMMENDED` marks a design change or a future acceptance gate.

## P0 · Session safety

### SYS-01 · Lock failure can be reported as success

**OBSERVED, runtime and source.** Quickshell 0.3.2 with Qt 6.12.1 logged `LockSurface is not a type`, `LockScreen surface unavailable`, and an `active` binding loop. The component file exists in the checkout. Its underlying type-resolution failure still needs diagnosis. In `lock.sh`, the IPC command's exit status is discarded. If the lock-state check never succeeds, the function can still return success merely because a Quickshell process exists. This can skip the installed `hyprlock` fallback. Manual lock and the five-minute idle lock share this wrapper. The suspend path goes through `loginctl lock-session` and this lock machinery also needs to prove it acquires the compositor lock before sleep.

**Repair.** Use one lock orchestrator with an explicit compositor-secure acknowledgement and a verified fallback. Establish a reliable `hyprlock` path first. Qualify the custom PAM surface separately. Move wallpaper and palette preparation out of the lock-critical path. Handle the Loader error without assigning its own activation inputs synchronously. Keep the redaction default when lock state is unknown.

**Acceptance.** From a disposable session, verify manual lock, idle lock, lid/suspend and wake. Test shell absent, loader rejection, missing fallback, incorrect password and multi-output. Confirm that each output is covered, sleep waits for lock acquisition, and success is emitted only after secure state is confirmed. Verify that Escape and ordinary panel-close commands leave any secured session locked.

[Lock wrapper](../../hypr/scripts/lock.sh#L55) · [Idle policy](../../hypr/hypridle.conf#L1) · [Shell loader](../../shell/noxflow/shell.qml#L1186) · [Compositor lock surface](../../shell/noxflow/surfaces/lockscreen/LockScreen.qml#L42) · [Redaction state](../../shell/noxflow/SessionSecurityModel.qml#L15)

## P1 · Make daily workflows reliable

### SYS-02 · A running daemon does not guarantee responsive controls

**OBSERVED, runtime.** During the smoke run the shell missed a heartbeat by 43 seconds and disconnected. The current invocation also contains repeated 30–35 second misses, one approximately 2,026 second miss and timed-out pings. `noxctl` returned healthy provider statuses afterward. These observations leave several possible causes, including suspend/resume time accounting, a late event-loop timer, a stuck write, and a slow provider action. The shell resets privacy state during reconnect, so this path can also change what the user sees in notifications.

**Repair and verify.** Record timer lateness, connection phase, ping send/reply latency and queue depth together with daemon request and writer timing. Correlate against suspend and load. Ensure reconnect requests a fresh snapshot, restores subscriptions once, and never replays an unconfirmed mutation. Prove this with an idle session, a suspend/resume cycle, representative build load and controlled daemon restart. While disconnected, controls should explain which action failed and what can be retried.

[Heartbeat and reconnect](../../shell/noxflow/NoxdClient.qml#L87) · [Daemon request and writer loops](../../core/noxd/src/main.rs#L635) · [Privacy reset](../../shell/noxflow/shell.qml#L224)

### DISP-01 · Display changes have two implementations and no confirmation timer in the card

**OBSERVED, runtime and source.** The Control Centre offered Mirror on the only connected display. Its mirror branch builds no commands without an external output and exits silently. The card probes the normal monitor list, emits `hyprctl keyword monitor` with scale hardcoded to `1`, and has no persistence or rollback. Startup and `Super+P` use a separate `monitor-control.sh` path, which maintains layout state and uses Hyprland's Lua monitor API. A successful card operation and a saved login layout are different code paths. Live `keyword` compatibility and behavior with an actual external output remain **UNVERIFIED**.

**Repair and verify.** Route the card and shortcut through one display backend with a read-only topology API, applicability checks, saved profiles and a timed preview that automatically rolls back. Discover both connected and disabled outputs. Test laptop-only → extend, mirror, different scales and refresh rates, cable removal mid-preview, then login/resume. When Mirror is unavailable, show the reason beside the disabled action.

[Control Centre monitor card](../../shell/noxflow/surfaces/controlcenter/tabs/MonitorLayoutCard.qml#L43) · [Persistent display backend](../../hypr/scripts/monitor-control.sh#L35) · [Startup restore](../../hypr/scripts/startup.sh#L190) · [Display shortcut](../../hypr/conf/40-binds-launch.lua#L82)

### WIN-01 · The visual switcher exists in source while Alt+Tab still cycles windows directly

**OBSERVED, source and active binding registration.** `Alt+Tab` and `Alt+Shift+Tab` invoke `cyclenext` and raise the selected client. `Super+Tab` toggles Atlas. The `WorkspaceOverview` file has a separate `alttab` mode with preview tiles and selection, but the normal Alt+Tab binding does not call it. Its keyboard handlers commit with Enter; the reviewed surface has no modifier-release commit. There are separate Atlas, workspace-overview and switcher paths, each with different interaction semantics.

**Repair and verify.** Give window switching one MRU interaction across workspaces, with forward and reverse cycling, commit on modifier release, and Escape preserving the original focus. Keep a distinct workspace-management view with labeled monitors and stable spatial order. Verify release with one, two and many windows, a window closing mid-switch, fullscreen and special workspaces, and losing a monitor during overview. Preview unavailable windows with an app icon and title.

[Active binding source](../../hypr/conf/50-binds-layout.lua#L42) · [Atlas binding](../../hypr/conf/95-plugins.lua#L196) · [Overview and switcher handlers](../../shell/noxflow/surfaces/overview/WorkspaceOverview.qml#L182)

### INPUT-01 · Escape behavior depends on which child currently owns focus

**OBSERVED, runtime and source.** The shared TextField traps Escape to release its own focus. The journal reports deprecated injected `event` use in that handler. The launcher also has an ancestor Escape close handler. `MorphSurface` manually moves active focus after loading the panel, while external full-screen overlays have their own lifecycle. The exact key sequence across search, password fields, menus and settings remains **UNVERIFIED**.

**Repair and verify.** Define one key hierarchy. Escape closes the innermost transient first, then dismisses the surface and restores the prior app. A plain search field needs its own Escape behavior only when it owns a clearable query or a transient. Make the handler argument explicit. Test open → type → Escape with empty and populated queries, arrow/Tab navigation, rapid panel switches, click outside, closing from the second monitor and reopening without a mouse.

[TextField Escape](../../shell/noxflow/components/TextField.qml#L156) · [Launcher Escape](../../shell/noxflow/surfaces/launcher/Launcher.qml#L267) · [Morph focus handoff](../../shell/noxflow/core/MorphSurface.qml#L292)

### CLIP-01 · Clipboard paste has ambiguous focus and request ownership

**OBSERVED, source.** The Super+V picker uses Author Clipboard through Rofi. The QML clipboard panel and launcher expose another interaction path to the same history backend. In the QML panel, Enter requests paste, Space requests copy, and a click requests copy. The copy completion can send synthetic Ctrl+V while the panel still owns focus. `pendingPaste` is global to the panel, and the panel ignores `copyEntry()` returning false when a copy is busy, so a second selection can change how the first completion is handled. Paste error reporting handles missing commands but ignores other nonzero exits. This is a source finding. No private clipboard content was read and no paste was sent.

**Repair and verify.** Associate copy completion with the selected item and one request. Close the panel and confirm that the original app regained focus before auto-paste. Report a failed paste separately from a successful copy. Test rapid double selection, text and image clipboard through a disposable editor, no original app, a denied input injector and a missing backend. Make the keyboard and mouse equivalents discoverable in both entry points while preserving the established Super+V behavior. Give the existing Clear action a confirmation or undo, and give pinned snippets a visible retention policy.

[Dedicated picker](../../hypr/scripts/cliphist-rofi.sh#L9) · [Model copy guard](../../shell/noxflow/ClipboardModel.qml#L37) · [Panel copy and paste](../../shell/noxflow/surfaces/clipboard/ClipboardPanel.qml#L115) · [Keyboard actions](../../shell/noxflow/surfaces/clipboard/ClipboardPanel.qml#L455)

### CTRL-01 · Slider movement and confirmed system state are separate

**OBSERVED, source.** Control Centre debounces brightness and output volume, sends each change without local completion/error callbacks, and immediately clears pending values. Disconnect discards pending writes. Network, Bluetooth and audio have other action-state code, so a single click can feel materially different depending on the control. The live smoke run opened the controls but did not change hardware state.

**Repair and verify.** Build on the existing action callbacks and provider state. Show the requested value while pending, reconcile against observed value, and show the reason for rejection or offline state. Define what happens if hardware keys alter a value during a drag. Verify fast drag and close, reconnect during drag, unavailable brightness backend, and default sink changes. Repeat the same matrix for keyboard OSD and Island affordances.

[Control Centre slider path](../../shell/noxflow/surfaces/controlcenter/ControlCentreState.qml#L73) · [Hardware binds](../../hypr/conf/60-binds-media.lua#L37) · [Island audio and power](../../shell/noxflow/island/bodies/AudioPowerBody.qml)

### CAP-01 · Screenshot previews and saving need a reliable result contract

**OBSERVED, source.** Region selection has separate `slurp` and manual overlay paths. The `slurp` path checks if Grim starts and unwinds its hidden/freezer state. The manual path calls Grim without checking its return and plays a shutter before confirmation. Save names have one-second resolution and use `install`, which can overwrite an existing destination. The success banner hardcodes `~/Pictures/Screenshots` even when the capture used a different configured location. Opening and closing the Capture surface passed the command smoke. Capture output and annotation remain **UNVERIFIED**.

**Repair and verify.** Make both region paths share one capture job and one cleanup path. Use unique save names, report the actual destination and make Copy, Save, Annotate and Cancel explicit. Verify empty drag, Escape before/during selection, two fast saves, a read-only target, missing annotation tools, multi-monitor negative coordinates, fractional scale and that the overlay is absent from the output.

[Slurp and Grim cleanup](../../shell/noxflow/surfaces/capture/Capture.qml#L223) · [Manual capture](../../shell/noxflow/surfaces/capture/Capture.qml#L300) · [Save command](../../shell/noxflow/surfaces/capture/Capture.qml#L362)

### NOTIF-01 · Toast, unread, history and privacy state need one definition

**OBSERVED, source.** Quickshell owns notification ingress and the bridge manages timeout, hover and D-Bus actions. The model separately decides which entries appear in the centre, enter history, are seen or are suppressed by DND and privacy. Its dismissed/expired history lives in memory. The bridge documents a Quickshell expiry limitation and implements its own toast sweep, so notification lifetime and visual toast lifetime may differ. No claim is made that persistent history is required without a retention decision.

**Repair and verify.** Define the badge count as one named quantity and verify it across arrival, read, replace, expire and dismissal. Specify which actions survive in history, and what redaction and DND do to counts and preview content. Prove this with synthetic notifications, including replace-ID, actions, grouped bursts, critical DND and lock/screen-share transitions. Make retained content and Clear History behavior deliberate.

[Notification bridge](../../shell/noxflow/services/NotificationBridge.qml#L34) · [Seen and history state](../../shell/noxflow/NotificationModel.qml#L281) · [Notification Centre](../../shell/noxflow/surfaces/notifications/NotificationCentre.qml)

### PORTAL-01 · The desktop has portal processes, but app journeys still need qualification

**OBSERVED, runtime.** Hyprland and GTK portal services were active. The configured routing assigns screen capture and global shortcuts to Hyprland and file chooser to GTK. Quickshell reported a host-portal application-ID registration warning. That warning alone does not establish a broken picker or screen share.

**Repair and verify.** Reproduce the registration warning in isolation before altering portal configuration. On real clients, check Firefox/Chromium screen share, XWayland/Electron where used, native and sandboxed file chooser, cancellation, share-end clearing and screen privacy indicator behavior. Use the existing checklist and add which app, backend and output was exercised. Confirm privileged GUI prompts return focus to the original application.

[Portal routing](../../xdg-desktop-portal/hyprland-portals.conf) · [Existing screen-share checklist](../SCREEN_SHARE_CHECKLIST.md)

## P2 · Make the interface feel like a finished desktop

| ID and evidence | Change to make | Acceptance |
| --- | --- | --- |
| **VIS-01 · Bar hierarchy. OBSERVED, visual.** The small bar gives temperature, AI, notification and update counters similar prominence. Glyph-only connectivity is easy to miss and `92°` has no visible sensor context. [Bar](../../shell/noxflow/bar/Bar.qml) | Put workspaces, clock and immediate system state in stable positions. Put studio work and update counts behind an intentional reveal or profile. Give thermal warnings a unit, sensor label and actionable detail. Let genuine alerts stand out from everyday info. | First-time users can locate Wi-Fi, volume, battery and notifications without trying each pill. Compare idle, maximized, do-not-disturb, warning, long workspace labels and 125–200% scale. |
| **VIS-02 · Quick controls vs system pages. OBSERVED, visual and source.** The Control Centre starts with mixed cards and short labels such as `Net`, `BT` and `Input`. Settings also has a substantial appearance and maintenance surface. [Control Centre](../../shell/noxflow/surfaces/controlcenter/ControlCentre.qml) · [Tabs](../../shell/noxflow/surfaces/controlcenter/ControlTabBar.qml) · [Settings](../../shell/noxflow/surfaces/settings/SettingsPanel.qml) | Put audio, brightness, Wi-Fi, Bluetooth, DND and battery immediately within reach. Use Settings for named system areas and persistent configuration, with links from quick actions. Keep Dashboard as a deliberate destination for developer telemetry. Keep optional cards from pushing everyday controls below the fold. | From a clean session, find the current Wi-Fi network, volume, DND and display setup in two actions or fewer. Confirm the layout with zero optional providers and with the populated studio profile. |
| **VIS-03 · Real accessibility across glass and wallpaper. RECOMMENDED.** Shared components have some accessible roles and Settings has density/reduced motion. A template with these properties alone does not establish accessible reading order, contrast, target size or keyboard focus on every screen. [Tokens](../../shell/noxflow/theme/Tokens.qml) · [Shared controls](../../shell/noxflow/components) | Use a clear text hierarchy, visible focus, named controls, status text alongside color and an opaque high-contrast mode. Audit raw handlers and custom delegates as well as shared controls. Measure rendered contrast over bright and busy wallpapers. | Keyboard-only and screen-reader passes for launcher, quick controls, notifications, settings, lock and power. Test focus order, reduced motion, scaling, larger text and narrow output layouts. |
| **VIS-04 · One predictable panel model. OBSERVED, source.** `MorphSurface` handles shared quick panels while the Island hosts Launcher and the shell has separate modal and closing-state machinery for capture, overview, scratchpad, power and lock. [Shell composition](../../shell/noxflow/shell.qml#L210) · [Panel coordination](../../shell/noxflow/core/PanelController.qml#L247) · [Morph layer](../../shell/noxflow/core/MorphSurface.qml#L117) | Document and standardize open, focus, close, recovery and screen targeting. Keep specialized rendering where the compositor requires it. Avoid invisible input interception and ensure failure to load gives the user a clear response. | One reusable live test runs every open/close trigger through cold open, rapid reopen, panel-to-panel switch, outside click, Escape, fullscreen and monitor unplug. Check the real layer and original app focus. |
| **FIND-01 · Launcher makes advanced modes prominent. OBSERVED, source.** Its default placeholder advertises eight symbolic prefixes in addition to apps/screenshots. It uses several independent scans, a default desktop list and a command history. [Launcher modes](../../shell/noxflow/surfaces/launcher/Launcher.qml#L589) · [App scan](../../shell/noxflow/surfaces/launcher/Launcher.qml#L1081) | Keep app, setting and open-window search obvious. Put AI, tmux, browser tabs and specialist commands behind discoverable modes with names. Show source failure, loading and empty results separately. Preserve quick prefixes for people who use them. | App, setting and windows can be found from ordinary queries on a fresh install. Opening immediately after login, repeated launch, no match and a slow optional provider leave the default search usable. Measure cold/warm time to first correct result. |
| **THEME-01 · Palette application can be partial. OBSERVED, source.** Core palette output is checked. SDDM, Kitty and GTK integration include best-effort paths, so the desktop can have mixed theme generations after one apply. [Theme fan-out](../../hypr/scripts/theme-sync.sh#L344) · [Theme target scope](../WALLPAPER_THEMING.md#toolkit-scope-clarification) | Define essential vs optional theme targets, track the generation that each applied, keep the previous valid palette, and show target failures in Settings. Audit SDDM, Qt, GTK, Kitty, VS Code and notification colors before expanding the theme surface. | Move from light to dark and back using static and video wallpapers. Compare target generations, unavailable targets, rollback and next-login consistency. |
| **OPT-01 · Optional providers occupy valuable space when unavailable. OBSERVED, visual and runtime.** The quick panel showed `Weather unavailable`, and the journal recorded a transient fetch failure. Weather already has a bounded backoff and should stay optional. [Weather retry](../../shell/noxflow/WeatherModel.qml#L44) | Keep optional data out of the primary controls. Show last successful update when stale, distinguish disabled from error and support a specific Retry where appropriate. | Cold offline, transient error and recovery leave primary settings consistent. Stale weather and calendar results are labeled with the time of the last usable snapshot. |

## Maintenance and verification debt

### QA-01 · Command acknowledgements are counted as open panels

**OBSERVED, source and runtime.** The smoke script loops through thirteen surface aliases and increments its pass count based on CLI exit status. It checks a real layer for the notification reopen regression and for cleanup, but most toggles have no individual layer, content or focus assertion. Cleanup matches the text `xywh: 0 40` on the `quickshell` namespace, which can miss an orphan at a different position or in `noxflow-morph`. The printed instructions say `Super+N` opens notifications. The binding source assigns `Super+N` to scratchpad and `Super+Ctrl+N` to notifications.

**Repair.** Inventory the normal entry points and attach a panel identity, monitor, lifecycle phase and focus assertion to each. Include clipboard and power with harmless paths, and cover lock separately in a disposable session. Generate the human shortcut list from the same definitions exercised by live tests. Use screenshots for visual checks and compositor state for focus and input region checks.

[Smoke surface cases](../../tests/smoke/test-noxflow-surfaces.sh#L26) · [Smoke layer assertion](../../tests/smoke/test-noxflow-surfaces.sh#L143) · [Manual shortcut list](../../tests/smoke/test-noxflow-surfaces.sh#L240) · [Canonical Lua bindings](../../hypr/conf/40-binds-launch.lua#L39)

### QA-02 · Gate output hides diagnostics and passing static checks miss lazy QML failures

**OBSERVED, runtime and source.** The integration gate's Rust stage failed. `cargo fmt --manifest-path cli/noxctl/Cargo.toml --all -- --check` reported formatting drift, including `cli/noxctl/src/doctor.rs`. The gate emits stderr from a failed subcheck while discarding stdout, where `cargo fmt` prints its diff. The active shell has a lazy lockscreen load failure despite the static pass. The live gate tests whether the log ever contained a successful subscription during that service invocation. A later disconnect can still leave the old success line present.

**Repair.** Print bounded stdout and stderr on failure and name the exact subcommand. Add isolated construction for lazy QML surfaces and current-session probes for rendered state and subscription freshness. Keep syntax, action tests, session smoke and hardware acceptance separate so a pass at one level stays meaningful.

[Gate output handling](../../setup/release-gate.sh#L70) · [Rust and QML integration tiers](../../setup/release-gate.sh#L193) · [Live IPC assertion](../../setup/release-gate.sh#L294)

### OPS-01 · Session ownership and health should be legible from one place

**OBSERVED, source.** Bootstrap installs launcher links and user services. `noxflow-session-optional.service` is a oneshot that delegates to `startup.sh`, which launches session dependencies including idle handling and authentication agents. An active/exited oneshot is not a health signal for each of those child services. NoxFlow spans systemd units, direct processes, compositor startup, a settings cache and local provider integrations. Existing setup ownership notes record prior cleanup and are useful for avoiding parallel mechanisms again.

**Repair.** Publish the effective owner and current prerequisite for shell, idle/lock, portals, notification ingress, clipboard, polkit, wallpaper, display settings and audio. Extend the existing diagnostics with actual child status, stale provider state and recovery command. Qualify first login and broken optional providers in a disposable home. Keep public and private workstation integration separate and preserve Syncthing.

[Session unit](../../systemd/user/noxflow-session-optional.service) · [Startup dependencies](../../hypr/scripts/startup.sh#L228) · [Bootstrap links](../../setup/bootstrap.sh#L480) · [Previous ownership audit](../SETUP_OWNERSHIP_AUDIT.md)

## Order of work and proof to keep

| Pass | Close these findings | Evidence to save |
| --- | --- | --- |
| 1 · Secure session | SYS-01 and the lock-specific part of QA-01 | Lock backend/acknowledgement for manual, idle and resume. Deliberate broken-QML/fallback test. Wrong-password and multi-output tests. |
| 2 · Reliable input and controls | SYS-02, DISP-01, INPUT-01, CLIP-01, CTRL-01, CAP-01 | A live task matrix with the trigger, requested operation, observed result and returned focus. Record journal timestamps and before/after compositor/provider state. |
| 3 · Daily flow | WIN-01, NOTIF-01, PORTAL-01, VIS-01–04, FIND-01 | Before/after captures on the same display and wallpaper, a short keyboard-only walkthrough, and real app tests for settings, switching and sharing. |
| 4 · Maintainability | THEME-01, OPT-01, QA-01, QA-02, OPS-01 | Fresh install and re-login evidence, target generations, exact verification receipts, and failure/recovery tests for optional services. |

**RECOMMENDED measurements.** On the same hardware, record time from shortcut to visible layer and to first accepted keystroke, cold and warm. Capture p50/p95 and failures for launcher, switcher and controls. Record input mistakes and recovery time alongside animation measurements. A one-off process snapshot in this session was about 49 MiB RSS for Quickshell and 15 MiB for `noxd`; memory and render performance need repeated measurements under a declared workload before setting optimization targets.

**UNVERIFIED scope.** This is a desktop-focused repository audit. The reviewed cross-cutting areas include bootstrap, session services, settings, theme hooks and release checks. Editor plugins, shell tooling, agent configurations, studio automation and private integrations were not exhaustively reviewed. Multi-output, real suspend/resume, screen sharing and accessibility with assistive technology still need an interactive acceptance pass.

Use the earlier [workstation overhaul plan](../WORKSTATION_OVERHAUL_PLAN.md) for design intent and the [shell architecture](../shell-architecture.md) for component ownership. Historical milestones and screenshots provide context. Use the dated observations and acceptance checks here when deciding what is ready today.

## Implementation follow-up

The follow-up used bounded `omp` sessions in a detached worktree, then integrated reviewed changes on `overhaul/2026-12`. A fresh shell invocation subscribed successfully. The expanded live smoke test passed **60 checks** with real compositor layer assertions for all thirteen tested surfaces and no new QML warnings. The pre-fix tab handler was rejected by Quickshell despite passing lint. The committed handler uses the supported generic key event, and the shell restarted successfully.

| Findings | Committed progress | Acceptance still open |
| --- | --- | --- |
| SYS-01 | Standalone Hyprlock takes the production lock path with zero authentication grace. The wrapper serializes launches and reports missing locker or guard failures. Idle config asks Hypridle to wait for the compositor lock event. | Actual authentication, lock-before-suspend, multi-output coverage and idle daemon startup on the updated config. |
| SYS-02 | Heartbeat sends one bounded probe at a time, preserves real missed-probe counts across pauses and keeps the subscription handshake. Current subscription is checked through IPC. | Long-running idle/load and suspend/reconnect measurements. |
| DISP-01 | Control Centre uses the persistent display controller. Disabled outputs can be discovered. Failed applications restore the previous saved layout and attempt recovery. Mirror requires an external display. | Timed confirmation and automatic revert when the user cannot see the display. Real HDMI, mixed scale and cable-removal tests. |
| INPUT-01, CLIP-01 | Launcher Escape is explicit. Clipboard reports accepted copies and shows a clear-history confirmation. Enter copies and closes for manual paste, removing ambiguous synthetic input from the QML panel. The Author Clipboard picker retains its existing entry point. | Keyboard focus return through real applications and per-panel keyboard coverage. |
| CTRL-01, CAP-01, NOTIF-01 | Brightness and volume show acknowledgement or failure. Screenshot paths distinguish rapid saves and show the destination. Notification history, seen and unread labels refer to the displayed collection. | Actual hardware values, screenshot saving at different scales, and synthetic notification replacement, history actions and privacy runs. |
| VIS-01–04, FIND-01, OPT-01 | System controls come first, tabs have full labels and keyboard navigation, thermal status has a unit and sensor context, named launcher modes are discoverable, and weather indicates stale data. Shell smoke checks real layer state after every toggle. | Contrast measurements, screen-reader and touchpad passes, mixed-DPI design, calendar freshness, and focus/input-region coverage across all routes. |
| THEME-01, QA-01–02, OPS-01 | The theme script emits a per-target receipt. Gates surface a failed subcheck's output and report the live daemon subscription, idle handler and portals. Lock and display controller checks use isolated mocks. | Rollback across all theme targets and first-login/re-login acceptance with a disposable profile. |
| WIN-01, PORTAL-01 | Atlas and Workspace Overview rendered in the live smoke, and portal services were active. | Alt+Tab still needs a visual MRU path with verified modifier-release and cancel behavior. Real application share, chooser and authorization prompts still need hands-on coverage. |
