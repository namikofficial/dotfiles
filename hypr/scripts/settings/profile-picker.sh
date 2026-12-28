#!/usr/bin/env bash
set -euo pipefail

NOXCTL="${NOXCTL_BIN:-noxctl}"

density="$(printf 'compact\ncomfortable\nspacious\n' | rofi -dmenu -i -p 'Appearance Density' -theme "$HOME/.config/rofi/actions.rasi" || true)"
[[ -n "$density" ]] || exit 0
"$NOXCTL" settings set appearance.density "$density"
