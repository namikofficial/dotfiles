#!/usr/bin/env bash
# Run rofi while dropping -theme arguments whose theme file does not exist.
# Missing or retired theme files therefore fall back to Rofi's built-in
# defaults instead of failing the menu.
set -euo pipefail

args=()
while (($#)); do
  if [[ "$1" == "-theme" ]]; then
    if (($# >= 2)) && [[ -f "$2" ]]; then
      args+=("-theme" "$2")
    fi
    shift 2 || true
    continue
  fi
  args+=("$1")
  shift
done

exec "${ROFI_BIN:-rofi}" "${args[@]}"
