-- Runtime NoxFlow palette.
--
-- hypr/scripts/theme-sync.sh writes ~/.cache/hypr/theme-nvim.lua with
-- `vim.g.noxflow_*` and `vim.g.terminal_color_*` assignments. Reading the
-- assignments as text (instead of executing the file) keeps palette loading
-- pure and side-effect free; the built-in defaults match a dark NoxFlow
-- palette so Neovim looks right before the first theme-sync run.
local M = {}

local cache_home = vim.env.XDG_CACHE_HOME or ((vim.env.HOME or "") .. "/.cache")
M.path = cache_home .. "/hypr/theme-nvim.lua"

local defaults = {
  noxflow_mode = "dark",
  noxflow_variant = "tonal-spot",
  noxflow_surface_canvas = "#010200",
  noxflow_surface = "#020804",
  noxflow_surface1 = "#07100a",
  noxflow_surface2 = "#101b13",
  noxflow_surface3 = "#1b271e",
  noxflow_surface_float = "#213226",
  noxflow_primary = "#528851",
  noxflow_secondary = "#638f92",
  noxflow_tertiary = "#8670c0",
  noxflow_neutral = "#031207",
  noxflow_text = "#f2f2f2",
  noxflow_text_muted = "#959595",
  noxflow_outline = "#031207",
  noxflow_outline_subtle = "#020803",
  noxflow_outline_strong = "#031e0d",
  noxflow_success = "#00a513",
  noxflow_warning = "#c58000",
  noxflow_danger = "#ec192d",
  noxflow_accent_hover = "#61975f",
  noxflow_accent_pressed = "#417640",
  noxflow_accent_focus = "#579655",
  terminal_color_0 = "#010200",
  terminal_color_1 = "#ec192d",
  terminal_color_2 = "#00a513",
  terminal_color_3 = "#c58000",
  terminal_color_4 = "#4e7bb3",
  terminal_color_5 = "#95669f",
  terminal_color_6 = "#638f92",
  terminal_color_7 = "#f2f2f2",
  terminal_color_8 = "#959595",
  terminal_color_9 = "#ff2b3b",
  terminal_color_10 = "#00be22",
  terminal_color_11 = "#e19400",
  terminal_color_12 = "#5e90cf",
  terminal_color_13 = "#ad79b8",
  terminal_color_14 = "#75a5a9",
  terminal_color_15 = "#f2f2f2",
}

local function normalized(value, fallback)
  if type(value) ~= "string" then
    return fallback
  end
  local hex = value:match("^#(%x%x%x%x%x%x)$")
  if not hex then
    return fallback
  end
  return "#" .. hex:lower()
end

local function channel(value)
  value = value / 255
  if value <= 0.03928 then
    return value / 12.92
  end
  return ((value + 0.055) / 1.055) ^ 2.4
end

function M.luminance(hex)
  local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
  if not r then
    return 0
  end
  return 0.2126 * channel(tonumber(r, 16)) + 0.7152 * channel(tonumber(g, 16)) + 0.0722 * channel(tonumber(b, 16))
end

function M.readable_on(hex)
  return M.luminance(hex) > 0.45 and "#000000" or "#ffffff"
end

local state = {
  mtime = nil,
  available = false,
  colors = nil,
}

local function mtime()
  local stat = vim.uv.fs_stat(M.path)
  if not stat then
    return nil
  end
  return (stat.mtime.sec or 0) * 1e9 + (stat.mtime.nsec or 0)
end

local function read_raw()
  local raw = vim.deepcopy(defaults)
  local ok, lines = pcall(vim.fn.readfile, M.path)
  if not ok or type(lines) ~= "table" then
    return raw, false
  end
  local parsed = false
  for _, line in ipairs(lines) do
    local key, value = line:match("^%s*vim%.g%.([%w_]+)%s*=%s*[\"']([^\"']+)[\"']")
    if key and value then
      raw[key] = value
      parsed = true
    end
  end
  return raw, parsed
end

local function build(raw)
  local colors = {
    mode = raw.noxflow_mode == "light" and "light" or "dark",
    variant = raw.noxflow_variant or "tonal-spot",
    canvas = normalized(raw.noxflow_surface_canvas, defaults.noxflow_surface_canvas),
    surface = normalized(raw.noxflow_surface, defaults.noxflow_surface),
    surface1 = normalized(raw.noxflow_surface1, defaults.noxflow_surface1),
    surface2 = normalized(raw.noxflow_surface2, defaults.noxflow_surface2),
    surface3 = normalized(raw.noxflow_surface3, defaults.noxflow_surface3),
    float = normalized(raw.noxflow_surface_float, defaults.noxflow_surface_float),
    accent = normalized(raw.noxflow_primary, defaults.noxflow_primary),
    accent2 = normalized(raw.noxflow_secondary, defaults.noxflow_secondary),
    accent3 = normalized(raw.noxflow_tertiary, defaults.noxflow_tertiary),
    neutral = normalized(raw.noxflow_neutral, defaults.noxflow_neutral),
    text = normalized(raw.noxflow_text, defaults.noxflow_text),
    muted = normalized(raw.noxflow_text_muted, defaults.noxflow_text_muted),
    outline = normalized(raw.noxflow_outline, defaults.noxflow_outline),
    outline_subtle = normalized(raw.noxflow_outline_subtle, defaults.noxflow_outline_subtle),
    outline_strong = normalized(raw.noxflow_outline_strong, defaults.noxflow_outline_strong),
    success = normalized(raw.noxflow_success, defaults.noxflow_success),
    warning = normalized(raw.noxflow_warning, defaults.noxflow_warning),
    danger = normalized(raw.noxflow_danger, defaults.noxflow_danger),
    accent_hover = normalized(raw.noxflow_accent_hover, defaults.noxflow_accent_hover),
    accent_pressed = normalized(raw.noxflow_accent_pressed, defaults.noxflow_accent_pressed),
    accent_focus = normalized(raw.noxflow_accent_focus, defaults.noxflow_accent_focus),
    term = {},
    none = "NONE",
  }
  for index = 0, 15 do
    local key = "terminal_color_" .. index
    colors.term[index] = normalized(raw[key], defaults[key])
  end
  colors.on_accent = M.readable_on(colors.accent)
  colors.on_accent2 = M.readable_on(colors.accent2)
  colors.on_success = M.readable_on(colors.success)
  colors.on_warning = M.readable_on(colors.warning)
  colors.on_danger = M.readable_on(colors.danger)
  colors.on_accent3 = M.readable_on(colors.accent3)
  return colors
end

-- Load the palette. With `force`, re-read even when the file did not change.
function M.load(force)
  local current = mtime()
  if not force and state.colors and state.mtime == current then
    return state.colors
  end
  local raw, parsed = read_raw()
  state.available = parsed
  state.mtime = current
  state.colors = build(raw)
  return state.colors
end

function M.reload()
  return M.load(true)
end

-- True when the runtime file changed since the last load (or disappeared).
function M.refresh()
  if state.colors and mtime() == state.mtime then
    return false
  end
  M.load(true)
  return true
end

function M.available()
  if state.colors == nil then
    M.load(false)
  end
  return state.available
end

return M
