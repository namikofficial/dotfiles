#!/usr/bin/env bash
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
manifest="$repo_dir/setup/pacman-packages.txt"
if ! command -v pacman >/dev/null 2>&1; then
  printf 'pacman is unavailable; cannot compare installed packages\n' >&2
  exit 2
fi
mapfile -t wanted < <(sed -E '/^[[:space:]]*(#|$)/d; s/\|.*//' "$manifest" | sort -u)
mapfile -t installed < <(pacman -Qq | sort -u)
printf '%s\n' '== declared but not installed =='
comm -23 <(printf '%s\n' "${wanted[@]}") <(printf '%s\n' "${installed[@]}")
printf '%s\n' '== installed but not declared (candidate review only) =='
comm -13 <(printf '%s\n' "${wanted[@]}") <(printf '%s\n' "${installed[@]}")
