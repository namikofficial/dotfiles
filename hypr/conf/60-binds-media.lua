local ctx = assert(NOX_HYPR, "NOX_HYPR context missing")
local bind = ctx.bind
local exec = ctx.exec
local home = ctx.home
local mainMod = ctx.mainMod

local function file_exists(path)
  local handle = io.open(path, "r")
  if not handle then
    return false
  end
  handle:close()
  return true
end

-- Clipboard / screenshots
exec(mainMod .. " + CTRL + V", home .. "/.config/hypr/scripts/cliphist-rofi.sh")
exec(mainMod .. " + SHIFT + V", home .. "/.config/hypr/scripts/cliphist-toggle.sh")
exec(mainMod .. " + CTRL + SHIFT + S", home .. "/.config/hypr/scripts/screenshot.sh full")
exec(mainMod .. " + SHIFT + T", home .. "/.config/hypr/scripts/ocr-capture.sh")
local kage = home .. "/.config/hypr/scripts/kage"
if file_exists(kage) then
  exec(mainMod .. " + CTRL + SHIFT + C", kage .. " ai commit-msg")
  exec(mainMod .. " + SHIFT + R", kage .. " ai review")
  exec(mainMod .. " + SHIFT + E", kage .. " ai explain")
end
exec(mainMod .. " + CTRL + R", home .. "/.config/hypr/scripts/screen-record-toggle.sh")
-- SUPER+ALT+P belongs to the AI tab pull (40-binds-launch).
bind(mainMod .. " + CTRL + SHIFT + P", hl.dsp.exec_cmd("hyprpicker -a"))
exec(mainMod .. " + SHIFT + I", home .. "/.config/hypr/scripts/night-light-toggle.sh")

-- Mouse drag actions
bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Media keys
exec("XF86AudioRaiseVolume", home .. "/.config/hypr/scripts/volume-control.sh up", { locked = true, repeating = true })
exec("XF86AudioLowerVolume", home .. "/.config/hypr/scripts/volume-control.sh down", { locked = true, repeating = true })
exec("XF86AudioMute", home .. "/.config/hypr/scripts/volume-control.sh mute", { locked = true, repeating = true })
exec("XF86AudioMicMute", home .. "/.config/hypr/scripts/volume-control.sh mic-mute", { locked = true, repeating = true })
exec("XF86MonBrightnessUp", home .. "/.config/hypr/scripts/brightness-control.sh up", { locked = true, repeating = true })
exec("XF86MonBrightnessDown", home .. "/.config/hypr/scripts/brightness-control.sh down", { locked = true, repeating = true })
exec("XF86AudioNext", home .. "/.config/hypr/scripts/media-control.sh next", { locked = true })
exec("XF86AudioPause", home .. "/.config/hypr/scripts/media-control.sh play-pause", { locked = true })
exec("XF86AudioPlay", home .. "/.config/hypr/scripts/media-control.sh play-pause", { locked = true })
exec("XF86AudioPrev", home .. "/.config/hypr/scripts/media-control.sh previous", { locked = true })
