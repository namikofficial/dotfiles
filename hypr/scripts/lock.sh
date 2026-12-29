#!/usr/bin/env sh
# Single idempotent lock entry point for Super+Ctrl+L, hypridle and logind.
# hyprlock is the authoritative production locker. A running Quickshell or a
# successful IPC call is never treated as proof that the session is locked.
set -eu

runtime_dir="${XDG_RUNTIME_DIR:?lock.sh requires XDG_RUNTIME_DIR}"

# Serialize concurrent invocations (keybind + hypridle racing each other).
umask 077
exec 9>"$runtime_dir/noxflow-lock.lock"
if ! flock -n 9; then
  printf 'lock.sh: could not acquire the lock request guard\n' >&2
  exit 1
fi

if command -v hyprlock >/dev/null 2>&1; then
  config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
  if [ -f "$config_home/hypr/hyprlock.conf" ]; then
    hyprlock_conf="$config_home/hypr/hyprlock.conf"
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
    outer_color = rgba(d6a183ee)
    check_color = rgba(b7a3c7ee)
    fail_color = rgba(ff757fee)
    font_color = rgb(e8eefc)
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
  exec hyprlock --config "$hyprlock_conf" --immediate-render --grace 0
fi

if command -v swaylock >/dev/null 2>&1; then
  exec swaylock -f
fi

printf 'lock.sh: no screen locker available (install hyprlock)\n' >&2
exit 1
