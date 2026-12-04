#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=setup/check-stale-references.sh
source "$repo_dir/setup/check-stale-references.sh"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

printf 'current file without retired text\n' >"$tmp_dir/present.md"
fail=0
check_absent "test present optional file" 'retired-marker' "$tmp_dir/present.md"
[[ "$fail" == 0 ]] || {
  echo "present file should pass an absent-reference check" >&2
  exit 1
}

check_absent "test missing optional file" 'retired-marker' "$tmp_dir/missing.md" 2>/dev/null
[[ "$fail" != 0 ]] || {
  echo "missing file must fail instead of passing with no matches" >&2
  exit 1
}

echo "stale-reference optional-file guard: ok"
