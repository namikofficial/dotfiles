local ctx = assert(NOX_HYPR, "NOX_HYPR context missing")
local rule = ctx.rule
local home = ctx.home

-- Layer rules
-- Quickshell's major-panel layer spans the full monitor for morph geometry.
-- A blur rule therefore blurs the desktop outside the painted panels too.
-- Atelier surfaces use high-contrast, mostly opaque fills instead of backdrop
-- blur, so keep the whole shell layer crisp. MorphSurface uses its own
-- namespace so its animation rule can be targeted separately; keep it here.
hl.layer_rule({
  name = "noxflow-no-backdrop-blur",
  match = { namespace = "^(quickshell|noxflow-morph)$" },
  blur = false,
})

-- The full-screen screenshot selector must preserve the pixels it is framing.
-- Its own scrim provides contrast, so compositor blur is unnecessary here.
hl.layer_rule({
  name = "noxflow-capture-no-blur",
  match = { namespace = "^(noxflow-capture)$" },
  blur = false,
})

-- NoxFlow drives its own 144 Hz OutQuint panel morph in MorphSurface. Letting
-- Hyprland animate the same layer surface would double-animate every open,
-- close and swap (the compositor's popin applied on top of the QML geometry
-- animation), so only MorphSurface opts out of compositor animation.
hl.layer_rule({
  name = "noxflow-no-anim",
  match = { namespace = "^noxflow-morph$" },
  no_anim = true,
})

-- Spatial Workspace Worlds: named/dedicated 0.55+ workspaces.
hl.workspace_rule({ workspace = "1", default_name = "Docs", layout = "dwindle" })
hl.workspace_rule({ workspace = "2", default_name = "Code", layout = "scrolling", gaps_in = 6, gaps_out = 12 })
hl.workspace_rule({ workspace = "3", default_name = "AI", layout = "dwindle" })
hl.workspace_rule({ workspace = "4", default_name = "Comms", layout = "dwindle" })
hl.workspace_rule({ workspace = "5", default_name = "Demo", layout = "dwindle", persistent = true })

-- Smart gaps on single-window workspaces (including coding workspace 2).
hl.workspace_rule({ workspace = "w[tv1]", gaps_in = 0, gaps_out = 0 })
hl.workspace_rule({ workspace = "f[1]", gaps_in = 0, gaps_out = 0 })

-- Window rules
rule({
  name = "suppress-maximize-events",
  match = { class = ".*" },
  suppress_event = "maximize",
})

-- 0.57 Window Wobble is enabled globally in 10-general; tiled surfaces opt out
-- so only floating windows and PiP wobble.
rule({
  name = "no-wobble-tiled",
  match = { float = false },
  no_wobble = true,
})

rule({
  name = "smart-gaps-wtv1",
  match = { float = false, workspace = "w[tv1]" },
  border_size = 0,
  rounding = 0,
})

rule({
  name = "smart-gaps-f1",
  match = { float = false, workspace = "f[1]" },
  border_size = 0,
  rounding = 0,
})

-- App-aware per-workspace routing.
-- Specific AI-browser rules below intentionally appear later so they win for
-- the [NOX-AI-WINDOW] Chrome instance.
rule({
  name = "app-workspace-docs",
  match = { class = "^(google-chrome|google-chrome-stable|chromium|Chromium|zathura|evince|org\\.gnome\\.Evince|org\\.gnome\\.evince|obsidian)$" },
  workspace = "1",
})

rule({
  name = "app-workspace-code",
  match = { class = "^(kitty|nvim|neovide|org\\.neovide\\.neovide)$" },
  workspace = "2",
})

rule({
  name = "app-workspace-ai",
  match = { class = "^(opencode|OpenCode|codex|Codex|claude|Claude|antigravity|Antigravity|ChatGPT|chatgpt|com\\.openai\\.ChatGPT|Cursor|cursor)$" },
  workspace = "3",
})

rule({
  name = "app-workspace-comms",
  match = { class = "^(discord|Discord|vesktop|Vesktop|Signal|signal|org\\.telegram\\.desktop|TelegramDesktop|Slack|slack|Element|element|spotify|Spotify|com\\.spotify\\.Client|rhythmbox)$" },
  workspace = "4",
})

rule({
  name = "float-settings",
  match = { class = "^(pavucontrol|blueman-manager|nm-connection-editor|nm-applet|rofi|wlogout)$" },
  float = true,
})

rule({
  name = "clipboard-browser-float",
  match = { class = "^(dev.noxflow.ClipboardBrowser)$" },
  float = true,
  size = "76% 82%",
  center = true,
  animation = "popin 92%",
})

rule({
  name = "author-clipboard-picker-float",
  match = { class = "^(com.namikofficial.author-clipboard.popup)$" },
  float = true,
  size = "54% 58%",
  center = true,
  animation = "popin 90%",
})

rule({
  name = "rofi-motion",
  match = { class = "^(rofi)$" },
  animation = "popin 88%",
})

rule({
  name = "wlogout-motion",
  match = { class = "^(wlogout)$" },
  center = true,
  animation = "popin 92%",
})

rule({
  name = "utility-motion",
  match = { class = "^(pavucontrol|blueman-manager|nm-connection-editor|nm-applet)$" },
  animation = "popin 90%",
})

-- Centered, softly translucent floating dialogs and file pickers.
rule({
  name = "centered-modal-dialogs",
  match = { modal = true },
  float = true,
  center = true,
  size = "60% 68%",
  dim_around = true,
  opacity = "0.97 0.94",
  animation = "popin 92%",
})

rule({
  name = "centered-file-pickers",
  match = {
    class = "(?i)^(xdg-desktop-portal-gtk|xdg-desktop-portal-kde|xdg-desktop-portal-wlr|xdg-desktop-portal-hyprland|org\\.gtk\\.FileChooser|GtkFileChooserDialog|zenity|yad|kdialog)$",
  },
  float = true,
  center = true,
  size = "58% 66%",
  dim_around = true,
  opacity = "0.97 0.94",
  animation = "popin 92%",
})

rule({
  name = "centered-document-dialogs",
  match = {
    title = "(?i)^(open|save|choose|select|upload|export|import|pick) .*(file|folder|directory|document|image|photo|video|project).*$",
  },
  float = true,
  center = true,
  size = "58% 66%",
  dim_around = true,
  opacity = "0.97 0.94",
  animation = "popin 92%",
})

-- Native 0.57 privacy shield: these windows render black (and are excluded
-- from workspace capture) while screenshare/recording is active.
rule({
  name = "privacy-noscreenshare-titles",
  match = {
    title = "(?i).*(\\.env(\\..*)?|sops|secrets?\\.(env|ya?ml|json)|dotenv|passw(or)?d|passwd|vault|recovery codes|seed phrase|bank|banking|chase|wells fargo|citi|hdfc|icici|sbi|paypal|venmo|amex|american express|capital one|robinhood|fidelity|schwab|vanguard|stripe|wise).*",
  },
  no_screen_share = true,
})

rule({
  name = "privacy-noscreenshare-classes",
  match = {
    class = "(?i)^(obsidian|bitwarden|keepassxc|keepass|1password|seahorse|org\\.gnome\\.Secrets|gnome-passwords|enpass|protonpass|passwords)$",
  },
  no_screen_share = true,
})

rule({
  name = "privacy-noscreenshare-banking",
  match = { class = "(?i)^(.*bank.*|chase|paypal|venmo|.*finance.*|.*credit.*)$" },
  no_screen_share = true,
})

rule({
  name = "privacy-noscreenshare-obsidian",
  match = { class = "(?i)^obsidian$" },
  no_screen_share = true,
})

-- Cinema media presentation rules. Opening a media player also engages the
-- warm-reading shader through the guarded hl.on hook below.
rule({
  name = "cinema-media",
  match = { class = "(?i)^(mpv|vlc|org\\.videolan\\.vlc|celluloid|io\\.github\\.celluloid)$" },
  no_blur = true,
  no_shadow = true,
  no_glow = true,
  rounding = 0,
  border_size = 0,
  opacity = "1.0 1.0",
  idle_inhibit = "always",
})

rule({
  name = "move-hyprland-run",
  match = { class = "^hyprland%-run$" },
  move = { 20, "monitor_h-120" },
  float = true,
})

rule({
  name = "logs-workspace",
  match = { class = "^(noxflow%-logs)$" },
  workspace = "10",
})

rule({
  name = "nox-ai-chrome-workspace",
  match = {
    class = "^(google%-chrome|chromium)$",
    title = ".*\\[NOX%-AI%-WINDOW\\].*",
  },
  workspace = "9 silent",
  no_initial_focus = true,
  render_unfocused = true,
})

rule({
  name = "telemetry-workspace",
  match = { class = "^(noxflow%-telemetry)$" },
  workspace = "10",
})

rule({
  name = "hypr-phone-special",
  match = { title = "^(hypr-phone:.*)$" },
  workspace = "special:phone silent",
  float = true,
  size = "420 900",
  center = true,
})

rule({
  name = "calm-empty-xwayland-popups",
  match = {
    class = "^$",
    title = "^$",
    xwayland = true,
    float = true,
    fullscreen = false,
    pin = false,
  },
  no_initial_focus = true,
  border_size = 0,
  rounding = 0,
  animation = "none",
})

rule({
  name = "android-studio-main-stability",
  match = { class = "^(jetbrains%-studio|Android%-studio|android%-studio)$" },
  opacity = "1.0 1.0",
  border_size = 0,
  animation = "none",
})

rule({
  name = "android-studio-popup-stability",
  match = {
    class = "^(jetbrains%-studio|Android%-studio|android%-studio)$",
    float = true,
    fullscreen = false,
  },
  border_size = 0,
  rounding = 0,
  animation = "none",
})

rule({
  name = "tmux-scratch-quake",
  match = { class = "^(noxflow%-tmux%-scratch)$" },
  workspace = "special:scratch_tmux silent",
  float = true,
  size = "80% 45%",
  move = { "10%", 70 },
  animation = "popin",
})

rule({
  name = "scratch-dashboard",
  match = { title = "^(Spatial Scratchpad|Scratch Hub)$" },
  float = true,
  center = true,
  animation = "popin 88%",
})

-- Special scratchpads: term, ai, music, phone.
rule({
  name = "scratch-terminal",
  match = { class = "^(noxflow%-scratch%-term|noxflow%-scratch%-terminal)$" },
  workspace = "special:term silent",
  float = true,
  size = "68% 52%",
  center = true,
  animation = "popin 92%",
})

rule({
  name = "scratch-music",
  match = { class = "^(noxflow%-scratch%-music)$" },
  workspace = "special:music silent",
  float = true,
  size = "42% 72%",
  center = true,
  animation = "popin 92%",
})

rule({
  name = "scratch-ai",
  match = { class = "^(noxflow%-scratch%-ai)$" },
  workspace = "special:ai silent",
  float = true,
  size = "50% 82%",
  center = true,
  animation = "popin 92%",
})

rule({
  name = "scratch-notes",
  match = { class = "^(noxflow%-scratch%-notes)$" },
  workspace = "special:scratch_spatial silent",
  float = true,
  size = "32% 36%",
  move = "0% 36%",
  animation = "popin",
})

rule({
  name = "scratch-db",
  match = { class = "^(noxflow%-scratch%-db)$" },
  workspace = "special:scratch_spatial silent",
  float = true,
  size = "32% 36%",
  move = "32% 36%",
  animation = "popin",
})

rule({
  name = "scratch-logs",
  match = { class = "^(noxflow%-scratch%-logs)$" },
  workspace = "special:scratch_spatial silent",
  float = true,
  size = "100% 28%",
  move = "0% 72%",
  animation = "popin",
})

rule({
  name = "scratch-browser",
  match = { class = "^(noxflow%-scratch%-browser)$" },
  workspace = "special:scratch_spatial silent",
  float = true,
  size = "60% 68%",
  move = "4% 4%",
  animation = "popin",
})

rule({
  name = "sidepanel-default",
  match = { class = "^(noxflow%-sidepanel)$" },
  workspace = "special:sidepanel silent",
  float = true,
  size = "34% 92%",
  move = "65% 4%",
  animation = "slide",
})

rule({
  name = "tmux-projects-float",
  match = { class = "^(noxflow%-tmux%-projects)$" },
  float = true,
  size = "65% 62%",
  center = true,
})

rule({
  name = "lazygit-float",
  match = { class = "^(noxflow%-lazygit)$" },
  float = true,
  size = "90% 90%",
  center = true,
})

rule({
  name = "tool-large-float",
  match = { class = "^(noxflow%-tool%-large)$" },
  float = true,
  size = "82% 82%",
  center = true,
})

rule({
  name = "tool-small-float",
  match = { class = "^(noxflow%-tool%-small)$" },
  float = true,
  size = "48% 55%",
  center = true,
})

-- Native Lua automation hooks (0.57 events).
local share_sessions = 0
local dnd_for_share = false
local media_windows = {}
local media_previous_shader = nil

local function script_shader_path(name)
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
  for _, path in ipairs(candidates) do
    local handle = io.open(path, "rb")
    if handle then
      handle:close()
      return path
    end
  end
  return nil
end

local function is_media_window(window)
  if not window then
    return false
  end
  local class = string.lower(window.class or "")
  return class == "mpv" or class == "vlc" or class == "org.videolan.vlc" or class == "celluloid" or class == "io.github.celluloid"
end

if hl.on then
  -- Screen-share auto-DND. Privacy rules above keep noscreenshare surfaces
  -- black for the entire session regardless of which workspace is shared.
  hl.on("screenshare.state", function(active)
    if active then
      share_sessions = share_sessions + 1
    else
      share_sessions = math.max(0, share_sessions - 1)
    end
    if active and share_sessions == 1 and not dnd_for_share then
      dnd_for_share = true
      hl.exec_cmd(home .. "/.local/bin/noxctl panel toggle dnd")
    elseif not active and share_sessions == 0 and dnd_for_share then
      dnd_for_share = false
      hl.exec_cmd(home .. "/.local/bin/noxctl panel toggle dnd")
    end
  end)

  -- Media auto cinema/warm rules: static cinema rules apply on map; this hook
  -- coordinates the warm-reading shader only when the user has no other shader.
  hl.on("window.open", function(window)
    if not window or not is_media_window(window) then
      return
    end
    local address = window.address or ""
    media_windows[address] = true
    if media_previous_shader == nil then
      local current = hl.get_config("decoration.screen_shader") or ""
      if current == "" then
        local shader = script_shader_path("warm-reading.glsl")
        if shader then
          media_previous_shader = current
          hl.config({ decoration = { screen_shader = shader } })
        end
      end
    end
  end)

  hl.on("window.close", function(window)
    if not window then
      return
    end
    local address = window.address or ""
    if not media_windows[address] then
      return
    end
    media_windows[address] = nil
    if next(media_windows) == nil and media_previous_shader ~= nil then
      hl.config({ decoration = { screen_shader = media_previous_shader } })
      media_previous_shader = nil
    end
  end)
end
