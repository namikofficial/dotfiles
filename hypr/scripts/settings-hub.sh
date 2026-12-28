#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
ROOT_DIR="$(cd "$(dirname "$SCRIPT_PATH")/../.." && pwd)"
ROFI="$ROOT_DIR/hypr/scripts/lib/rofi.sh"
NOXCTL="${NOXCTL_BIN:-noxctl}"
KEYCHECK="$ROOT_DIR/hypr/scripts/settings/keybind-check.sh"

menu_items() {
  cat <<MENU
Validate Settings|validate|none
Show Settings|list|none
Reset Settings|reset|none
Theme Preview|preview|none
Open Quick Editor (Rofi)|editor|none
Open App Routing Editor|routing|none
Pick Appearance Density|density|none
Doctor Report|doctor|none
Keybind Conflict Check|keycheck|none
MENU
}

mode="${1:-menu}"

if [[ "$mode" == "last" ]]; then
  "$NOXCTL" settings validate
  exit 0
fi

if [[ "$mode" == "quick" ]]; then
  current="$("$NOXCTL" settings get shell.sound_enabled 2>/dev/null || printf 'false')"
  if [[ "$current" == "true" ]]; then
    "$NOXCTL" settings set shell.sound_enabled false
  else
    "$NOXCTL" settings set shell.sound_enabled true
  fi
  exit 0
fi

choice="$(menu_items | "$ROFI" -dmenu -i -p 'Settings Hub' -theme "$HOME/.config/rofi/actions.rasi" || true)"
[[ -n "$choice" ]] || exit 0

label="${choice%%|*}"
rest="${choice#*|}"
action="${rest%%|*}"

case "$action" in
  validate)
    "$NOXCTL" settings validate
    ;;
  list)
    "$NOXCTL" settings list
    ;;
  reset)
    "$NOXCTL" settings reset
    ;;
  preview)
    "$NOXCTL" theme preview
    ;;
  editor)
    "$ROOT_DIR/hypr/scripts/settings/editor.sh"
    ;;
  routing)
    "$ROOT_DIR/hypr/scripts/settings/app-routing-editor.sh"
    ;;
  density)
    "$ROOT_DIR/hypr/scripts/settings/profile-picker.sh"
    ;;
  doctor)
    kitty -e sh -lc "$NOXCTL doctor --full; read -r -p 'Press enter to close'"
    ;;
  keycheck)
    kitty -e sh -lc "'$KEYCHECK'; read -r -p 'Press enter to close'"
    ;;
  *)
    echo "Unknown action: $label" >&2
    ;;
esac
