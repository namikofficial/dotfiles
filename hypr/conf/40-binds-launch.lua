local ctx = assert(NOX_HYPR, "NOX_HYPR context missing")
local bind = ctx.bind
local exec = ctx.exec
local home = ctx.home
local mainMod = ctx.mainMod

-- AI browser bridge CLI (P2.5)
local ctl = "node " .. home .. "/Documents/code/nox-browser-bridge/dist/server/ctl.js"

local scratchpad_cmd = "sh -lc 'if ! \""
  .. home
  .. "/.local/bin/noxctl\" panel toggle scratchpad >/dev/null 2>&1; then exec \""
  .. home
  .. "/.config/hypr/scripts/scratchpad-manager.sh\" launch notes; fi'"
local power_cmd = "sh -lc 'if ! \""
  .. home
  .. "/.local/bin/noxctl\" panel toggle power >/dev/null 2>&1; then exec \""
  .. home
  .. "/.config/hypr/scripts/power-menu.sh\"; fi'"
local atlas_hud_cmd = "sh -lc 'if ! \""
  .. home
  .. "/.local/bin/noxctl\" panel toggle atlas-hud >/dev/null 2>&1; then exec \""
  .. home
  .. "/.local/bin/noxctl\" panel toggle atlas; fi'"
local whisper_cmd = "sh -lc 'p=\"$HOME/.local/bin/nox-whisper\"; if [ ! -x \"$p\" ]; then p=\"$HOME/Documents/code/dotfiles/system/ai/nox-whisper\"; fi; if [ -x \"$p\" ]; then exec \"$p\"; fi'"

-- Launch / session
exec(mainMod .. " + Return", ctx.terminal)
exec(mainMod .. " + Space", home .. "/.local/bin/noxctl panel toggle launcher")

-- AI browser bridge controls. SUPER+Escape (power menu) stays reserved.
exec(mainMod .. " + CTRL + Escape", ctl .. " kill-all")
exec(mainMod .. " + ALT + 9", ctl .. " peek-ws9")
exec(mainMod .. " + ALT + A", ctl .. " send-active-tab")
exec(mainMod .. " + ALT + P", ctl .. " pull-ai-tab")
exec(mainMod .. " + ALT + R", ctl .. " resume")
exec(mainMod .. " + ALT + O", home .. "/.local/bin/noxctl panel toggle ai-bridge")

-- NoxFlow feature keybinds (canonical)
-- SUPER+TAB (overview) is owned by hypr/conf/95-plugins.lua (Nox Atlas).
-- SUPER+SPACE (launcher) above. SUPER+C → control centre, SUPER+M → media,
-- SUPER+V → Author Clipboard picker (strictly preserved),
-- SUPER+W → wallpaper carousel, SUPER+N → quick scratchpad,
-- SUPER+X → power overlay, SUPER+SHIFT+SLASH = SUPER+? → Atlas HUD,
-- SUPER+SHIFT+D → Demo Workspace preset.
exec(mainMod .. " + C", home .. "/.local/bin/noxctl panel toggle control")
exec(mainMod .. " + N", scratchpad_cmd)
exec(mainMod .. " + CTRL + N", home .. "/.local/bin/noxctl panel toggle notifications")
exec(mainMod .. " + M", home .. "/.local/bin/noxctl panel toggle media")
exec(mainMod .. " + V", home .. "/.config/hypr/scripts/cliphist-rofi.sh")
exec(mainMod .. " + W", home .. "/.local/bin/noxctl panel toggle wallpaper")
exec(mainMod .. " + X", power_cmd)
exec(mainMod .. " + SHIFT + slash", atlas_hud_cmd)
exec(mainMod .. " + SHIFT + D", "hyprctl eval '_G.NOX_HYPR_DEMO()'")
exec(mainMod .. " + SHIFT + S", home .. "/.local/bin/noxctl panel toggle capture")
exec(mainMod .. " + comma", home .. "/.local/bin/noxctl panel toggle settings")
exec(mainMod .. " + D", home .. "/.local/bin/noxctl panel toggle dashboard")
exec(mainMod .. " + SHIFT + C", home .. "/.local/bin/noxctl panel toggle calendar")
exec(mainMod .. " + SHIFT + B", home .. "/.local/bin/noxctl panel toggle control")

-- Developer: panel-engine switcher (undocumented, debug only)

exec(mainMod .. " + CTRL + SHIFT + Y", home .. "/.config/hypr/scripts/theme-pass.sh")

-- Settings hub (terminal TUI) — distinct from QML panel on Super+,
exec(mainMod .. " + SHIFT + comma", home .. "/.config/hypr/scripts/settings-hub.sh")
exec(mainMod .. " + ALT + M", home .. "/.config/hypr/scripts/minimize-window.sh restore")
-- Re-register windows parked in the hidden workspace without a state entry,
-- so `restore` can reach them again.
exec(mainMod .. " + CTRL + ALT + M", home .. "/.config/hypr/scripts/minimize-window.sh recover")
exec(mainMod .. " + CTRL + comma", home .. "/.config/hypr/scripts/settings-hub.sh quick")
exec(mainMod .. " + ALT + comma", home .. "/.config/hypr/scripts/settings/editor.sh")
exec(mainMod .. " + CTRL + ALT + comma", home .. "/.config/hypr/scripts/app-routing-apply-focused.sh")
exec(mainMod .. " + E", ctx.fileManager)
exec(mainMod .. " + B", ctx.browser .. " --ozone-platform-hint=auto")
exec(mainMod .. " + I", ctx.editor)
exec(mainMod .. " + CTRL + SHIFT + I", ctx.ide)
exec(mainMod .. " + CTRL + I", home .. "/.config/hypr/scripts/android-dev.sh menu")
exec(mainMod .. " + ALT + I", home .. "/.config/hypr/scripts/android-dev.sh logcat")
exec(mainMod .. " + G", home .. "/.config/hypr/scripts/layout-switcher.sh cycle")
exec(mainMod .. " + ALT + G", home .. "/.config/hypr/scripts/layout-switcher.sh toggle")
exec(mainMod .. " + P", home .. "/.config/hypr/scripts/monitor-control.sh menu")
exec(mainMod .. " + H", home .. "/.local/bin/hypr-phone menu")
exec(mainMod .. " + SHIFT + H", home .. "/.local/bin/hypr-phone mirror --profile default")
exec(mainMod .. " + CTRL + H", home .. "/.config/hypr/scripts/syncthing-control.sh open-ui")
exec(mainMod .. " + CTRL + S", home .. "/.local/bin/noxctl panel toggle sync")
bind(mainMod .. " + ALT + H", hl.dsp.workspace.toggle_special("phone"))
exec(mainMod .. " + Escape", home .. "/.config/hypr/scripts/power-menu.sh")
exec(mainMod .. " + CTRL + L", home .. "/.config/hypr/scripts/lock.sh")
exec(mainMod .. " + CTRL + ALT + L", home .. "/.config/hypr/scripts/screensaver-awake.sh")
exec(mainMod .. " + backslash", home .. "/.config/hypr/scripts/scratchpad-manager.sh menu")
exec(mainMod .. " + SHIFT + backslash", home .. "/.config/hypr/scripts/scratchpad-manager.sh toggle scene")
exec(mainMod .. " + ALT + backslash", home .. "/.config/hypr/scripts/scratchpad-manager.sh launch ai")
exec(mainMod .. " + CTRL + backslash", home .. "/.config/hypr/scripts/scratchpad-manager.sh launch logs")
exec(mainMod .. " + CTRL + ALT + backslash", home .. "/.config/hypr/scripts/scratchpad-manager.sh launch db")
exec(mainMod .. " + grave", home .. "/.config/hypr/scripts/sidepanel.sh toggle")
exec(mainMod .. " + SHIFT + grave", home .. "/.config/hypr/scripts/sidepanel.sh send")
exec(mainMod .. " + CTRL + grave", home .. "/.config/hypr/scripts/sidepanel.sh stash")
exec(mainMod .. " + ALT + grave", home .. "/.config/hypr/scripts/sidepanel.sh toggle")
exec(mainMod .. " + O", home .. "/.config/hypr/scripts/set-wallpaper.sh --pick")
exec(mainMod .. " + SHIFT + O", home .. "/.config/hypr/scripts/set-wallpaper.sh --next")
exec(mainMod .. " + ALT + N", home .. "/.local/bin/noxctl panel toggle dnd")
exec(mainMod .. " + SHIFT + N", home .. "/.config/hypr/scripts/open-notes.sh")
exec(mainMod .. " + ALT + E", home .. "/.config/hypr/scripts/open-notes.sh")
-- Push-to-talk local dictation. Super+V stays Clipboard Manager.
exec(mainMod .. " + ALT + V", whisper_cmd)
bind(mainMod .. " + SHIFT + Q", hl.dsp.window.close())
exec(mainMod .. " + SHIFT + M", home .. "/.config/hypr/scripts/minimize-window.sh minimize")
exec(mainMod .. " + F", home .. "/.config/hypr/scripts/float-toggle-smart.sh")
-- Maximized fullscreen lives on SUPER+SHIFT+F; true fullscreen on SUPER+CTRL+F.
bind(mainMod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "maximized" }))
bind(mainMod .. " + CTRL + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
-- Flow State lives on SUPER+CTRL+SHIFT+F through the NoxFlow shell.
exec(mainMod .. " + CTRL + SHIFT + F", home .. "/.local/bin/noxctl panel toggle flow")
-- SUPER+M is media panel (canonical).
-- 1-key Picture-in-Picture (floating, pinned, bottom-right 16:9); pseudo moved to SUPER+SHIFT+U.
bind(mainMod .. " + SHIFT + P", hl.dsp.exec_cmd("hyprctl eval '_G.NOX_HYPR_TOGGLE_PIP()'"))
bind(mainMod .. " + SHIFT + U", hl.dsp.window.pseudo())
-- SUPER+C is control centre (canonical). Window center moved to SUPER+CTRL+C.
bind(mainMod .. " + CTRL + C", hl.dsp.window.center())
