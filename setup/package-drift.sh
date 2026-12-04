#!/usr/bin/env bash
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profile_dir="$repo_dir/setup/package-profiles"
if ! command -v pacman >/dev/null 2>&1; then
  printf 'pacman is unavailable; cannot compare installed packages\n' >&2
  exit 2
fi
mapfile -t declared < <(find "$profile_dir" -maxdepth 1 -type f -name '*.txt' -print0 |
  xargs -0 cat | sed -E '/^[[:space:]]*(#|$)/d' | sort -u)
mapfile -t installed < <(pacman -Qqe | sort -u)
declare -A installed_set=() declared_set=()
for package in "${installed[@]}"; do installed_set["$package"]=1; done
missing=()
for entry in "${declared[@]}"; do
  IFS='|' read -r -a alternatives <<<"$entry"
  found=0
  for package in "${alternatives[@]}"; do
    declared_set["$package"]=1
    if [[ -n "${installed_set[$package]:-}" ]]; then found=1; fi
  done
  ((found)) || missing+=("$entry")
done
unlisted=()
for package in "${installed[@]}"; do
  [[ -n "${declared_set[$package]:-}" ]] || unlisted+=("$package")
done
printf '%s\n' '== declared but not installed =='
printf '%s\n' "${missing[@]}"
printf '%s\n' '== explicitly installed but not declared (candidate review only) =='
printf '%s\n' "${unlisted[@]}"
