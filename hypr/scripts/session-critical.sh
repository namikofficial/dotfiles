#!/usr/bin/env sh
set -eu

# UWSM owns the session. Finalize its environment before optional UI starts.
if command -v uwsm >/dev/null 2>&1; then
  uwsm finalize
fi

# Publish the Wayland/session contract to systemd and D-Bus activation before
# portals or the shell connect. This avoids portal registration races on login.
session_env="WAYLAND_DISPLAY XDG_RUNTIME_DIR XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP XDG_SESSION_TYPE"
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
  session_env="$session_env HYPRLAND_INSTANCE_SIGNATURE"
fi
if [ -n "${DISPLAY:-}" ]; then
  session_env="$session_env DISPLAY"
fi
# shellcheck disable=SC2086
systemctl --user import-environment $session_env 2>/dev/null || true
if command -v dbus-update-activation-environment >/dev/null 2>&1; then
  # shellcheck disable=SC2086
  dbus-update-activation-environment --systemd $session_env 2>/dev/null || true
fi

# Bring the portal up before the optional UI/shell needs it.
systemctl --user start xdg-desktop-portal-hyprland.service 2>/dev/null || true
systemctl --user start xdg-desktop-portal.service 2>/dev/null || true

if command -v hyprpolkitagent >/dev/null 2>&1 && ! pgrep -x hyprpolkitagent >/dev/null 2>&1; then
  hyprpolkitagent >/dev/null 2>&1 &
elif [ -x /usr/lib/hyprpolkitagent/hyprpolkitagent ] && ! pgrep -x hyprpolkitagent >/dev/null 2>&1; then
  /usr/lib/hyprpolkitagent/hyprpolkitagent >/dev/null 2>&1 &
fi

# Prime the wallpaper daemon before the shell paints its first frame so the
# desktop never flashes a bare background while startup.sh applies the palette.
if command -v hyprpaper >/dev/null 2>&1 && ! pgrep -x hyprpaper >/dev/null 2>&1; then
  hyprpaper >/dev/null 2>&1 &
fi

# Cosmetic and developer conveniences can fail without affecting Hyprland.
if ! systemctl --user start noxflow-session-optional.service 2>/dev/null; then
  "$HOME/.config/hypr/scripts/startup.sh" >/dev/null 2>&1 &
fi
