#!/usr/bin/env bash
set -euo pipefail

NOXCTL="${NOXCTL_BIN:-noxctl}"

path="${1:-}"
opts_csv="${2:-}"

[[ -n "$path" && -n "$opts_csv" ]] || {
  echo "Usage: cycle.sh <path> <opt1,opt2,...>" >&2
  exit 1
}

IFS=',' read -r -a opts <<<"$opts_csv"
current="$("$NOXCTL" settings get "$path")"
idx=-1
for i in "${!opts[@]}"; do
  if [[ "${opts[$i]}" == "$current" ]]; then
    idx="$i"
    break
  fi
done

if [[ "$idx" -lt 0 ]]; then
  next="${opts[0]}"
else
  next_idx=$(((idx + 1) % ${#opts[@]}))
  next="${opts[$next_idx]}"
fi

"$NOXCTL" settings set "$path" "$next"
