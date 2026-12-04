#!/usr/bin/env bash
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profile_dir="$repo_dir/setup/package-profiles"
if ! command -v pacman >/dev/null 2>&1; then
  printf 'pacman is unavailable; cannot compare installed packages\n' >&2
  exit 2
fi
mapfile -t wanted < <(find "$profile_dir" -maxdepth 1 -type f -name '*.txt' ! -name '*-aur.txt' -print0 |
  xargs -0 cat | sed -E '/^[[:space:]]*(#|$)/d; s/\|.*//' | sort -u)
mapfile -t installed < <(pacman -Qq | sort -u)
printf '%s\n' '== declared but not installed =='
comm -23 <(printf '%s\n' "${wanted[@]}") <(printf '%s\n' "${installed[@]}")
printf '%s\n' '== installed but not declared (candidate review only) =='
comm -13 <(printf '%s\n' "${wanted[@]}") <(printf '%s\n' "${installed[@]}")
