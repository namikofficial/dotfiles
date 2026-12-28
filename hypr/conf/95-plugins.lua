local ctx = assert(NOX_HYPR, "NOX_HYPR context missing")
local exec = ctx.exec
local home = ctx.home
local mainMod = ctx.mainMod

local function file_readable(path)
  if not path or path == "" then
    return false
  end
  local handle = io.open(path, "rb")
  if not handle then
    return false
  end
  handle:close()
  return true
end

local function first_existing(paths)
  for _, path in ipairs(paths) do
    if file_readable(path) then
      return path
    end
  end
  return nil
end

local function shader_path(name)
  local info = debug.getinfo(1, "S")
  local source = info and info.source or ""
  if source:sub(1, 1) == "@" then
    source = source:sub(2)
  end
  local dir = source:match("(.+)/[^/]+$")
  local candidates = {}
  if dir then
    candidates[#candidates + 1] = dir .. "/../shaders/" .. name
  end
  candidates[#candidates + 1] = home .. "/Documents/code/dotfiles/hypr/shaders/" .. name
  return first_existing(candidates)
end

-- 90-generated is loaded after the core files; enforce the native 0.56/0.57
-- visual defaults after any persisted generated animation overlay.
hl.config({
  decoration = {
    inactive_opacity = 0.96,
    dim_inactive = true,
    dim_strength = 0.06,
    motion_blur = {
      enabled = false,
      samples = 8,
    },
    wobble = {
      enabled = true,
      mesh = 12,
      stiffness = 260,
      damping = 16,
      mass = 1,
      intensity = 0.08,
      value_epsilon = 0.25,
      velocity_epsilon = 2,
    },
  },
})

-- Matugen-synced Gradient Window Glow (0.56): derive the glow gradient from
-- the generated active/inactive border colors rather than a hardcoded palette.
local function glow_gradient(value, alpha)
  local colors = {}
  local raw = {}
  if type(value) == "table" and type(value.colors) == "table" then
    raw = value.colors
  elseif type(value) == "string" then
    raw = { value }
  end
  for _, item in ipairs(raw) do
    local text = tostring(item)
    local hex
    if text:sub(1, 2) == "0x" then
      -- get_config() exposes CHyprColor as ARGB hex.
      local argb = text:match("0x(%x%x%x%x%x%x%x%x)")
      if argb then
        hex = argb:sub(3, 8)
      end
    else
      local rgba = text:match("rgba?%((%x%x%x%x%x%x%x?%x?)%)")
      if rgba then
        hex = rgba:sub(1, 6)
      end
    end
    if hex then
      colors[#colors + 1] = "rgba(" .. hex .. alpha .. ")"
    end
  end
  if #colors == 0 then
    return nil
  end
  local angle = type(value) == "table" and value.angle or 45
  return { colors = colors, angle = angle }
end

local active_glow = glow_gradient(hl.get_config("general.col.active_border"), "55")
local inactive_glow = glow_gradient(hl.get_config("general.col.inactive_border"), "22")
if active_glow then
  hl.config({
    decoration = {
      glow = {
        enabled = true,
        range = 18,
        render_power = 3,
        color = active_glow,
        color_inactive = inactive_glow or active_glow,
      },
    },
  })
end

-- Minimal high-value optional plugins. Every path is existence-checked and
-- every plugin config section is only written once the plugin has registered
-- its values, so a missing or stale plugin never breaks the Hyprland config.
local user = os.getenv("USER") or ""
local hyprpm_cache = user ~= "" and ("/var/cache/hyprpm/" .. user) or nil

local dynamic_cursors_path = first_existing({
  os.getenv("HYPR_DYNAMIC_CURSORS_SO") or "",
  home .. "/.local/share/hypr/plugins/hypr-dynamic-cursors/dynamic-cursors.so",
  home .. "/.local/share/hypr/plugins/hypr-dynamic-cursors/hypr-dynamic-cursors.so",
  home .. "/.local/share/hypr/plugins/dynamic-cursors/dynamic-cursors.so",
  home .. "/.config/hypr/plugins/libhypr-dynamic-cursors.so",
  home .. "/.config/hypr/plugins/dynamic-cursors.so",
  "/usr/lib/hyprland-plugins/dynamic-cursors.so",
  "/usr/lib/hyprland/plugins/dynamic-cursors.so",
  hyprpm_cache and (hyprpm_cache .. "/dynamic-cursors/dynamic-cursors.so") or "",
})

if dynamic_cursors_path then
  hl.plugin.load(dynamic_cursors_path)
end

if hl.plugin and hl.plugin.dynamic_cursors and hl.get_config("plugin.dynamic_cursors.enabled") ~= nil then
  hl.config({
    plugin = {
      dynamic_cursors = {
        enabled = true,
        mode = "tilt",
        threshold = 2,
        tilt = {
          limit = 4200,
          activation = "negative_quadratic",
          window = 100,
          full = 24,
        },
        shake = {
          enabled = true,
          threshold = 6.0,
          base = 3.0,
          speed = 3.0,
          influence = 0.0,
          limit = 0.0,
          timeout = 1500,
          effects = false,
          ipc = false,
        },
        hyprcursor = {
          enabled = true,
          nearest = 1,
          fallback = "clientside",
          resolution = -1,
        },
      },
    },
  })
end

local hyprfocus_path = first_existing({
  os.getenv("HYPR_FOCUS_SO") or "",
  home .. "/.local/share/hypr/plugins/hyprfocus/hyprfocus.so",
  home .. "/.local/share/hypr/plugins/hyprland-plugins/hyprfocus/hyprfocus.so",
  home .. "/.config/hypr/plugins/libhyprfocus.so",
  home .. "/.config/hypr/plugins/hyprfocus.so",
  "/usr/lib/hyprland-plugins/hyprfocus.so",
  "/usr/lib/hyprland/plugins/hyprfocus.so",
  hyprpm_cache and (hyprpm_cache .. "/hyprland-plugins/hyprfocus.so") or "",
})

if hyprfocus_path then
  hl.plugin.load(hyprfocus_path)
end

if hl.get_config("plugin.hyprfocus.enable") ~= nil then
  hl.config({
    plugin = {
      hyprfocus = {
        enable = true,
        animate_floating = true,
        only_on_monitor_change = false,
        keyboard_focus_animation = "flash",
        mouse_focus_animation = "none",
        group_focus_animation = "none",
        fade_opacity = 0.90,
        shrink_percentage = 0.97,
        slide_height = 12,
      },
    },
  })
end

-- Native picture-in-picture toggle (bound to SUPER+SHIFT+P).
-- Saved geometry lets the same key restore tiled or floating placement.
function _G.NOX_HYPR_TOGGLE_PIP()
  local window = hl.get_active_window()
  if not window then
    return false
  end
  local address = window.address or ""
  if address == "" then
    return false
  end
  local selector = "address:" .. address
  _G.NOX_HYPR_PIP = _G.NOX_HYPR_PIP or {}
  local saved = _G.NOX_HYPR_PIP[address]

  if saved then
    if not saved.pinned then
      hl.dispatch(hl.dsp.window.pin({ action = "disable", window = selector }))
    end
    if saved.floating then
      hl.dispatch(hl.dsp.window.resize({ x = saved.size.x, y = saved.size.y, window = selector }))
      hl.dispatch(hl.dsp.window.move({ x = saved.at.x, y = saved.at.y, window = selector }))
    else
      hl.dispatch(hl.dsp.window.float({ action = "disable", window = selector }))
    end
    _G.NOX_HYPR_PIP[address] = nil
    return true
  end

  local monitor = window.monitor
  if not monitor then
    return false
  end
  local monitor_width = monitor.width or 1920
  local monitor_height = monitor.height or 1080
  local monitor_x = monitor.x or 0
  local monitor_y = monitor.y or 0

  local pip_width = math.max(320, math.floor(monitor_width * 0.30))
  local pip_height = math.max(180, math.floor(pip_width * 9 / 16))
  if pip_height > monitor_height * 0.45 then
    pip_height = math.floor(monitor_height * 0.45)
    pip_width = math.floor(pip_height * 16 / 9)
  end
  local pip_x = monitor_x + monitor_width - pip_width - 24
  local pip_y = monitor_y + monitor_height - pip_height - 24

  _G.NOX_HYPR_PIP[address] = {
    floating = window.floating,
    pinned = window.pinned,
    size = { x = window.size.x, y = window.size.y },
    at = { x = window.at.x, y = window.at.y },
  }

  if not window.floating then
    hl.dispatch(hl.dsp.window.float({ action = "enable", window = selector }))
  end
  if not window.pinned then
    hl.dispatch(hl.dsp.window.pin({ action = "enable", window = selector }))
  end
  hl.dispatch(hl.dsp.window.resize({ x = pip_width, y = pip_height, window = selector }))
  hl.dispatch(hl.dsp.window.move({ x = pip_x, y = pip_y, window = selector }))
  return true
end

-- One-key Demo Workspace preset (SUPER+SHIFT+D).
function _G.NOX_HYPR_DEMO()
  local workspace = hl.get_active_workspace()
  if workspace and workspace.id == 5 then
    hl.dispatch(hl.dsp.focus({ workspace = "1" }))
  else
    hl.dispatch(hl.dsp.focus({ workspace = "5" }))
  end
  return true
end

-- Native fallback for Flow State when the shell IPC command is unavailable.
-- The shell-side Flow State (W2.6) takes precedence via `noxctl panel toggle flow`.
function _G.NOX_HYPR_FLOW()
  _G.NOX_HYPR_FLOW_ACTIVE = not _G.NOX_HYPR_FLOW_ACTIVE
  if _G.NOX_HYPR_FLOW_ACTIVE then
    local shader = shader_path("grayscale-focus.glsl")
    local current = hl.get_config("decoration.screen_shader") or ""
    if shader and current == "" then
      _G.NOX_HYPR_FLOW_SHADER_PREV = current
      hl.config({ decoration = { screen_shader = shader } })
    end
    hl.exec_cmd(home .. "/.local/bin/noxctl panel toggle dnd")
  else
    if _G.NOX_HYPR_FLOW_SHADER_PREV ~= nil then
      hl.config({ decoration = { screen_shader = _G.NOX_HYPR_FLOW_SHADER_PREV } })
      _G.NOX_HYPR_FLOW_SHADER_PREV = nil
    end
    hl.exec_cmd(home .. "/.local/bin/noxctl panel toggle dnd")
  end
  return true
end

-- Nox Atlas owns the window/workspace overview. Keeping the bind in Hyprland
-- preserves the compositor-level shortcut while the shell owns presentation,
-- keyboard selection, focus, and drag-to-move.
exec(mainMod .. " + Tab", home .. "/.local/bin/noxctl panel toggle atlas")
