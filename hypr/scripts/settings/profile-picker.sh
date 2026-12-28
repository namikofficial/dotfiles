#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROFI="$SCRIPT_DIR/../lib/rofi.sh"
NOXCTL="${NOXCTL_BIN:-noxctl}"

density="$(printf 'compact\ncomfortable\nspacious\n' | "$ROFI" -dmenu -i -p 'Appearance Density' -theme "$HOME/.config/rofi/actions.rasi" || true)"
[[ -n "$density" ]] || exit 0
"$NOXCTL" settings set appearance.density "$density"
