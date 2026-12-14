#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profiles="$repo_dir/setup/package-profiles"
declare -A owner=()
while IFS= read -r entry; do
  [[ "$entry" =~ ^[[:space:]]*($|#) ]] && continue
  IFS='|' read -r -a alternatives <<<"$entry"
  for package in "${alternatives[@]}"; do
    if [[ -n "${owner[$package]:-}" ]]; then
      printf 'duplicate package declaration: %s in %s and %s\n' \
        "$package" "${owner[$package]}" "$entry" >&2
      exit 1
    fi
    owner["$package"]="$entry"
  done
done < <(cat "$profiles"/*.txt)

[[ "${owner[tldr]:-}" == tldr ]]
[[ -z "${owner[tealdeer]:-}" && -z "${owner[avizo]:-}" ]]

echo "package profile declarations: ok"
