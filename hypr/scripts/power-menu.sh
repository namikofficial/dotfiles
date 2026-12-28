#!/usr/bin/env sh
# Power menu: prefer the NoxFlow power overlay, then fall back to a plain
# Rofi dmenu styled only by Rofi's built-in defaults.
set -eu

script_dir="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
noxctl_bin="${NOXCTL_BIN:-$HOME/.local/bin/noxctl}"

if [ -x "$noxctl_bin" ] && "$noxctl_bin" panel toggle power >/dev/null 2>&1; then
  exit 0
fi

if ! command -v rofi >/dev/null 2>&1; then
  printf 'power-menu: noxctl panel is unavailable and rofi is not installed\n' >&2
  exit 1
fi

choice="$(
  printf '%s\n' \
    "Lock" \
    "Sleep" \
    "Hibernate" \
    "Firmware" \
    "Reboot" \
    "Shutdown" \
    "Logout" \
    "Restore Panel" |
    rofi -dmenu -i -p "Power" || true
)"

case "$choice" in
  "Lock") "$script_dir/lock.sh" ;;
  "Sleep") systemctl suspend ;;
  "Hibernate") systemctl hibernate ;;
  "Firmware") systemctl reboot --firmware-setup ;;
  "Reboot") systemctl --no-block reboot ;;
  "Shutdown") systemctl --no-block poweroff ;;
  "Logout")
    if command -v uwsm >/dev/null 2>&1; then
      uwsm stop
    else
      hyprctl dispatch exit
    fi
    ;;
  "Restore Panel") "$script_dir/panel-switch.sh" show ;;
  *) exit 0 ;;
esac
