#!/usr/bin/env bash
set -euo pipefail

NOXCTL="${NOXCTL_BIN:-noxctl}"

path="${1:-}"
delta="${2:-}"

[[ -n "$path" && -n "$delta" ]] || {
  echo "Usage: adjust.sh <path> <delta>" >&2
  exit 1
}

current="$("$NOXCTL" settings get "$path")"

if [[ "$current" =~ ^-?[0-9]+$ ]] && [[ "$delta" =~ ^-?[0-9]+$ ]]; then
  next=$((current + delta))
else
  next="$(awk -v c="$current" -v d="$delta" 'BEGIN { printf "%.2f", c + d }')"
fi

"$NOXCTL" settings set "$path" "$next"
