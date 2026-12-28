local ctx = assert(NOX_HYPR, "NOX_HYPR context missing")
local home = ctx.home

local function file_readable(path)
  local handle = io.open(path, "rb")
  if not handle then
    return false
  end
  handle:close()
  return true
end

-- 0.55+ FP16 Color Management pipeline. "auto" enables the FP16 internal
-- buffer only when the GPU/backend supports it, and ICC VCGT ramps are passed
-- to KMS when a display profile is configured.
hl.config({
  render = {
    cm_enabled = true,
    cm_auto_hdr = 1,
    send_content_type = true,
    use_fp16 = 2,
    icc_vcgt_enabled = true,
    keep_unmodified_copy = 2,
  },
})

-- Guarded ICC profile discovery. Set HYPR_ICC_PROFILE or drop a profile at
-- one of the conventional paths; without one, let Hyprland auto-select its
-- color-management preset from the output capabilities/EDID.
local icc_candidates = {}
local env_icc = os.getenv("HYPR_ICC_PROFILE")
if env_icc and env_icc ~= "" then
  icc_candidates[#icc_candidates + 1] = env_icc
end
icc_candidates[#icc_candidates + 1] = home .. "/.config/hypr/icc-profile.icc"
icc_candidates[#icc_candidates + 1] = home .. "/.config/hypr/icc-profile.icm"
icc_candidates[#icc_candidates + 1] = home .. "/.local/share/icc/default.icc"
icc_candidates[#icc_candidates + 1] = home .. "/.local/share/icc/default.icm"

local icc_profile = nil
for _, candidate in ipairs(icc_candidates) do
  if file_readable(candidate) then
    icc_profile = candidate
    break
  end
end

-- Do not bind the shell to a connector name. monitor-control.sh applies the
-- user's persisted laptop/external layout after startup and can choose the
-- correct per-monitor scale.
local monitor = {
  output = "",
  mode = "preferred",
  position = "auto",
  scale = 1,
}
if icc_profile then
  monitor.icc = icc_profile
else
  monitor.cm = "auto"
end

hl.monitor(monitor)
