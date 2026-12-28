#!/usr/bin/env sh
# Single idempotent lock entry point for Super+Ctrl+L and hypridle.
# Prefers the NoxFlow PAM lockscreen (Quickshell/WlSessionLock); falls back to
# hyprlock with an explicit config so the deleted ~/.config/hypr/hyprlock.conf
# is not required.
set -eu

script_dir="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
runtime_dir="${XDG_RUNTIME_DIR:-/tmp}"
runtime_shell="${XDG_CONFIG_HOME:-$HOME/.config}/noxflow/shell"
lock_state_helper="$script_dir/session-lock-state.sh"

# Serialize concurrent invocations (keybind + hypridle racing each other).
exec 9>"$runtime_dir/noxflow-lock.lock" 2>/dev/null || true
if command -v flock >/dev/null 2>&1; then
  flock -n 9 || exit 0
fi

session_locked() {
  [ -x "$lock_state_helper" ] || return 1
  [ "$("$lock_state_helper" 2>/dev/null || true)" = "yes" ]
}

if session_locked; then
  exit 0
fi
if command -v pgrep >/dev/null 2>&1 && pgrep -x hyprlock >/dev/null 2>&1; then
  exit 0
fi

wall=""
if [ -f "$HOME/.cache/current-wallpaper" ]; then
  wall="$(cat "$HOME/.cache/current-wallpaper" 2>/dev/null || true)"
fi

# Refresh the lockscreen wallpaper before either backend paints it.
if [ -x "$script_dir/sync-lock-wallpaper.sh" ]; then
  if [ -n "$wall" ] && [ -f "$wall" ]; then
    "$script_dir/sync-lock-wallpaper.sh" "$wall" || true
  else
    "$script_dir/sync-lock-wallpaper.sh" || true
  fi
fi

# Keep palette caches in sync with the latest wallpaper without blocking lock.
if [ -x "$script_dir/theme-sync.sh" ] && [ -n "$wall" ] && [ -f "$wall" ]; then
  timeout 3 "$script_dir/theme-sync.sh" "$wall" >/dev/null 2>&1 || true
fi

quickshell_running() {
  command -v pgrep >/dev/null 2>&1 || return 1
  pgrep -x quickshell >/dev/null 2>&1
}

wait_for_lock_state() {
  attempts=0
  while [ "$attempts" -lt 10 ]; do
    if session_locked; then
      return 0
    fi
    sleep 0.05
    attempts=$((attempts + 1))
  done
  return 1
}

quickshell_lock() {
  quickshell_running || return 1
  for bin in quickshell qs; do
    command -v "$bin" >/dev/null 2>&1 || continue
    for target in shell noxctl; do
      output="$(timeout 2 "$bin" ipc -p "$runtime_shell" call "$target" openLockScreen 2>&1 || true)"
      case "$output" in
        *"not found"* | *"Not found"*) continue ;;
      esac
      if wait_for_lock_state; then
        return 0
      fi
      # Quickshell's WlSessionLock may not publish logind's LockedHint; a
      # successful handler call against a live shell confirms the lock.
      if quickshell_running; then
        return 0
      fi
    done
  done
  return 1
}

if quickshell_lock; then
  exit 0
fi

if command -v hyprlock >/dev/null 2>&1; then
  if [ -f "$HOME/.config/hypr/hyprlock.conf" ]; then
    hyprlock_conf="$HOME/.config/hypr/hyprlock.conf"
  elif [ -f /usr/share/hypr/hyprlock.conf ]; then
    hyprlock_conf="/usr/share/hypr/hyprlock.conf"
  else
    mkdir -p "$runtime_dir/noxflow"
    hyprlock_conf="$runtime_dir/noxflow/hyprlock.conf"
    cat >"$hyprlock_conf" <<'EOF'
general {
    hide_cursor = false
}

background {
    monitor =
    path = screenshot
    blur_passes = 3
}

input-field {
    monitor =
    size = 20%, 5%
    outline_thickness = 3
    inner_color = rgba(0, 0, 0, 0.0)
    outer_color = rgba(214, 160, 131, 0.9)
    check_color = rgba(183, 163, 199, 0.9)
    fail_color = rgba(255, 117, 127, 0.9)
    font_color = rgb(232, 238, 252)
    fade_on_empty = false
    rounding = 15
    placeholder_text = Password...
    fail_text = Incorrect password
    position = 0, -20
    halign = center
    valign = center
}
EOF
  fi
  exec hyprlock --config "$hyprlock_conf" --immediate-render --grace 2
fi

if command -v swaylock >/dev/null 2>&1; then
  exec swaylock -f
fi

exec loginctl lock-session
