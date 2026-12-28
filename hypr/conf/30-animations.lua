assert(NOX_HYPR, "NOX_HYPR context missing")

-- 144Hz-calibrated luxury motion: expo deceleration for arrivals, quintic
-- ease-out for workspaces/layers, and a short crisp spring for organic pops.
hl.curve("fluidOut", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.0 } } })
hl.curve("smoothSnap", { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })
hl.curve("softExit", { type = "bezier", points = { { 0.3, 0.0 }, { 0.8, 0.15 } } })
hl.curve("springPop", { type = "spring", mass = 1, stiffness = 420, damping = 32 })
hl.curve("linear", { type = "bezier", points = { { 0.0, 0.0 }, { 1.0, 1.0 } } })

-- Legacy curve names are still referenced by the generated animation overlay
-- and hypr/scripts/settings/apply.sh; alias them to the new 144Hz curves so
-- those persisted overlays stay valid and never fall back to flat exits.
hl.curve("windowIn", { type = "spring", mass = 1, stiffness = 420, damping = 32 })
hl.curve("windowMove", { type = "spring", mass = 1, stiffness = 420, damping = 32 })
hl.curve("layerIn", { type = "spring", mass = 1, stiffness = 420, damping = 32 })
hl.curve("workspaceFlow", { type = "spring", mass = 1, stiffness = 420, damping = 32 })
hl.curve("windowOut", { type = "bezier", points = { { 0.3, 0.0 }, { 0.8, 0.15 } } })
hl.curve("layerOut", { type = "bezier", points = { { 0.3, 0.0 }, { 0.8, 0.15 } } })
hl.curve("workspaceExit", { type = "bezier", points = { { 0.3, 0.0 }, { 0.8, 0.15 } } })
hl.curve("ui", { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })

hl.animation({ leaf = "windows", enabled = true, speed = 3.2, bezier = "fluidOut", style = "popin 88%" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.2, bezier = "fluidOut", style = "popin 88%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.2, bezier = "softExit", style = "popin 92%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.0, spring = "springPop" })
hl.animation({ leaf = "layers", enabled = true, speed = 2.4, bezier = "smoothSnap", style = "popin 94%" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.4, bezier = "smoothSnap", style = "popin 94%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.8, bezier = "softExit", style = "fade" })
hl.animation({ leaf = "fade", enabled = true, speed = 2.2, bezier = "smoothSnap" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 2.2, bezier = "smoothSnap" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 2.2, bezier = "smoothSnap" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 2.2, bezier = "smoothSnap" })
hl.animation({ leaf = "border", enabled = true, speed = 4.0, bezier = "smoothSnap" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 6.0, bezier = "smoothSnap" })
hl.animation({ leaf = "glowangle", enabled = true, speed = 6.0, bezier = "smoothSnap" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 3.4, bezier = "smoothSnap", style = "slidefade 16%" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 3.4, bezier = "smoothSnap", style = "slidefade 16%" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.6, bezier = "softExit", style = "slidefade 16%" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 3.0, bezier = "smoothSnap", style = "slidefadevert 12%" })
hl.animation({ leaf = "specialWorkspaceIn", enabled = true, speed = 3.0, bezier = "smoothSnap", style = "slidefadevert 12%" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 2.2, bezier = "softExit", style = "slidefadevert 12%" })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = 3.0, bezier = "smoothSnap" })

-- Wallpaper transitions are handled by the wallpaper scripts through
-- swww/awww (`awww img <path> --transition-type grow --transition-duration 0.25
-- --transition-fps 144` or the swww equivalent) so palette sync and the cross-fade
-- stay transactional. Optional battery/fullscreen-aware mpvpaper hook:
-- pause an existing live wallpaper with `pkill -STOP -x mpvpaper` when
-- fullscreen media starts or /sys/class/power_supply/AC*/online becomes 0, and
-- resume with `pkill -CONT -x mpvpaper` when fullscreen/battery ends. Keep it
-- opt-in and guarded by `command -v mpvpaper`; hyprpaper remains the default.

hl.on("hyprland.start", function()
  hl.exec_cmd(string.format(
    "sh -lc %q",
    'nohup "$HOME/.config/hypr/scripts/session-critical.sh" >/dev/null 2>&1 &'
  ))
end)
