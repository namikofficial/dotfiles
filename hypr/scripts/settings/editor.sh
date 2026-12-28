#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROFI="$SCRIPT_DIR/../lib/rofi.sh"
NOXCTL="${NOXCTL_BIN:-noxctl}"

prompt_value() {
  local title="$1" current="$2"
  printf '%s\n' "$current" | "$ROFI" -dmenu -p "$title" -theme "$HOME/.config/rofi/actions.rasi" || true
}

while true; do
  choice="$(
    cat <<MENU | "$ROFI" -dmenu -i -p 'Settings Editor' -theme "$HOME/.config/rofi/actions.rasi" || true
Toggle Shell Sounds|toggle|shell.sound_enabled
Toggle Reduced Motion|toggle|shell.reduced_motion
Toggle Island|toggle|island.enabled
Toggle Calendar Sync|toggle|calendar.sync_enabled
Toggle Soundscape|toggle|soundscape.enabled
Toggle Night Light|toggle|night_light.enabled
Toggle Battery Conservation|toggle|battery.conservation
Toggle Locked Palette|toggle|appearance.locked_palette
Toggle Flow Shader|toggle|flow.shader_enabled
Set Appearance Radius|set|appearance.radius
Set Appearance Density|set|appearance.density
Set Glass Mode|set|appearance.glass_mode
Set Bar Layout|set|bar.layout
Set Theme Mode|set|appearance.theme_mode
Set Theme Variant|set|appearance.theme_variant
Set AI Endpoint|set|ai.endpoint
Back|back|none
MENU
  )"

  [[ -n "$choice" ]] || exit 0
  label="${choice%%|*}"
  rest="${choice#*|}"
  action="${rest%%|*}"
  path="${choice##*|}"

  if [[ "$action" == "back" ]]; then
    exit 0
  fi

  if [[ "$action" == "toggle" ]]; then
    current="$("$NOXCTL" settings get "$path" 2>/dev/null || true)"
    if [[ "$current" == "true" ]]; then
      "$NOXCTL" settings set "$path" false
    else
      "$NOXCTL" settings set "$path" true
    fi
    continue
  fi

  if [[ "$action" == "set" ]]; then
    current="$("$NOXCTL" settings get "$path" 2>/dev/null || true)"
    value="$(prompt_value "$label" "$current")"
    [[ -n "$value" ]] || continue
    "$NOXCTL" settings set "$path" "$value"
  fi
done
