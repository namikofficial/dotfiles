#!/usr/bin/env bash
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
for app in wayle rofi; do
  if path="$(command -v "$app" 2>/dev/null)"; then
    [[ -x "$path" ]] && printf 'PASS executable %-6s %s\n' "$app" "$path" || {
      printf 'FAIL %s is not executable: %s\n' "$app" "$path" >&2
      fail=1
    }
  else
    printf 'FAIL missing executable: %s\n' "$app" >&2
    fail=1
  fi
done
for script in hypr/scripts/panel-switch.sh hypr/scripts/launcher.sh; do
  if [[ -x "$repo_dir/$script" ]]; then printf 'PASS recovery entry %s\n' "$script"; else
    printf 'FAIL recovery entry missing/not executable: %s\n' "$script" >&2
    fail=1
  fi
done
exit "$fail"
