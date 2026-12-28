assert(NOX_HYPR, "NOX_HYPR context missing")

-- A cinematic motion system with tighter springs (higher stiffness/damping
-- settles faster with less overshoot), snappy exits, and a deeper workspace
-- glide. The child animations below keep opening, closing, moving, and
-- switching focus from collapsing into one generic effect.
hl.curve("windowIn", { type = "spring", mass = 1, stiffness = 280, damping = 26 })
hl.curve("windowOut", { type = "bezier", points = { { 0.78, 0.0 }, { 0.94, 0.0 } } })
hl.curve("windowMove", { type = "spring", mass = 1, stiffness = 230, damping = 25 })
hl.curve("layerIn", { type = "spring", mass = 1, stiffness = 310, damping = 26 })
hl.curve("layerOut", { type = "bezier", points = { { 0.72, 0.0 }, { 0.95, 0.0 } } })
hl.curve("ui", { type = "bezier", points = { { 0.22, 0.90 }, { 0.18, 1.0 } } })
hl.curve("workspaceFlow", { type = "spring", mass = 1, stiffness = 220, damping = 24 })
hl.curve("workspaceExit", { type = "bezier", points = { { 0.62, 0.0 }, { 0.92, 0.0 } } })

hl.animation({ leaf = "windows", enabled = true, speed = 8, spring = "windowIn", style = "popin 88%" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 8, spring = "windowIn", style = "popin 84%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 6, bezier = "windowOut", style = "popin 94%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 8, spring = "windowMove" })
hl.animation({ leaf = "layers", enabled = true, speed = 9, spring = "layerIn", style = "popin 82%" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 9, spring = "layerIn", style = "popin 76%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 6, bezier = "layerOut", style = "fade" })
hl.animation({ leaf = "fade", enabled = true, speed = 6, bezier = "ui" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 8, spring = "windowIn" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 5, bezier = "windowOut" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 3, bezier = "ui" })
hl.animation({ leaf = "border", enabled = true, speed = 14, bezier = "ui" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 12, spring = "workspaceFlow" })
hl.animation({ leaf = "glowangle", enabled = true, speed = 12, spring = "workspaceFlow" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 9, spring = "workspaceFlow", style = "slidefade 30%" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 9, spring = "workspaceFlow", style = "slidefade 30%" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 6, bezier = "workspaceExit", style = "slidefade 30%" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 9, spring = "windowIn", style = "slidefadevert 30%" })
hl.animation({ leaf = "specialWorkspaceIn", enabled = true, speed = 9, spring = "windowIn", style = "slidefadevert 36%" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 7, bezier = "workspaceExit", style = "slidefadevert 36%" })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = 8, bezier = "ui" })

-- Wallpaper transitions are handled by the wallpaper scripts through
-- swww/awww (`awww img <path> --transition-type grow --transition-duration 0.25
-- --transition-fps 60` or the swww equivalent) so palette sync and the cross-fade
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
