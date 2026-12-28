local ctx = assert(NOX_HYPR, "NOX_HYPR context missing")

hl.config({
  general = {
    gaps_in = 6,
    gaps_out = 12,
    border_size = 1,
    resize_on_border = false,
    allow_tearing = false,
    layout = "dwindle",
    col = {
      active_border = "rgba(d6a083dd)",
      inactive_border = "rgba(4a3d4966)",
    },
  },
  decoration = {
    rounding = 14,
    rounding_power = 2.4,
    active_opacity = 1.0,
    inactive_opacity = 0.95,
    dim_inactive = true,
    dim_strength = 0.05,
    dim_special = 0.18,
    dim_around = 0.32,
    shadow = {
      enabled = true,
      range = 28,
      render_power = 3,
      offset = { 0, 4 },
      color = "rgba(00000058)",
      color_inactive = "rgba(00000030)",
    },
    -- 0.56 Matugen-synced Gradient Window Glow. The generated theme file
    -- overrides active_border/inactive_border; 95-plugins derives the final
    -- glow gradient from those border colors after 90-generated loads.
    glow = {
      enabled = true,
      range = 14,
      render_power = 3,
      color = {
        colors = { "rgba(d6a0832a)", "rgba(b7a3c722)" },
        angle = 45,
      },
      color_inactive = "rgba(00000000)",
    },
    -- Smooth Kawase blur (variant 0) with high-craft frosted-glass tuning.
    blur = {
      enabled = true,
      variant = 0,
      size = 7,
      passes = 3,
      vibrancy = 0.24,
      vibrancy_darkness = 0.1,
      noise = 0.014,
      contrast = 0.96,
      brightness = 0.92,
      popups = true,
      new_optimizations = true,
      ignore_opacity = true,
    },
    motion_blur = {
      enabled = false,
      samples = 8,
    },
    -- 0.57 Window Wobble disabled for crisp, jello-free motion.
    wobble = {
      enabled = false,
      mesh = 12,
      stiffness = 260,
      damping = 16,
      mass = 1,
      intensity = 0.08,
      value_epsilon = 0.25,
      velocity_epsilon = 2,
    },
  },
  group = {
    groupbar = {
      enabled = true,
      disable_when_only = true,
      gradients = true,
      render_titles = true,
      height = 24,
      rounding = 8,
      gaps_in = 3,
      gaps_out = 6,
      col = {
        active = {
          colors = { "rgba(528851cc)", "rgba(638f92cc)" },
          angle = 45,
        },
        inactive = "rgba(4a3d4988)",
      },
    },
  },
  dwindle = {
    preserve_split = true,
  },
  master = {
    mfact = 0.60,
    new_status = "slave",
    new_on_top = true,
    new_on_active = "after",
    orientation = "left",
  },
  scrolling = {
    fullscreen_on_one_column = true,
    column_width = 0.5,
    focus_fit_method = 1,
    follow_focus = 1,
    follow_min_visible = 0.4,
    explicit_column_widths = "0.333, 0.5, 0.667, 1.0",
    direction = "right",
    wrap_focus = true,
    wrap_swapcol = true,
  },
  render = {
    new_render_scheduling = true,
    direct_scanout = 2,
  },
  misc = {
    force_default_wallpaper = -1,
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    vrr = 2,
  },
  gestures = {
    workspace_swipe_distance = 320,
    workspace_swipe_touch = true,
    workspace_swipe_invert = true,
    workspace_swipe_cancel_ratio = 0.45,
    workspace_swipe_create_new = false,
    workspace_swipe_forever = false,
    workspace_swipe_min_speed_to_force = 30,
    workspace_swipe_direction_lock = true,
    workspace_swipe_direction_lock_threshold = 10,
    close_max_timeout = 350,
    scrolling = {
      move_snap_to_grid = true,
      move_snap_cursor = false,
    },
  },
  cursor = {
    no_hardware_cursors = false,
    warp_on_monitor_change = true,
    warp_on_change_workspace = true,
    warp_on_toggle_special = true,
  },
  input = {
    kb_layout = "us",
    follow_mouse = 1,
    sensitivity = 0,
    accel_profile = "adaptive",
    natural_scroll = false,
    -- 0.57 focus-click swallowing: clicking an inactive window focuses it
    -- without forwarding the click to the application.
    swallow_focus_click = true,
    touchpad = {
      natural_scroll = true,
      tap_to_click = true,
      drag_lock = true,
      scroll_factor = 0.95,
    },
  },
})
