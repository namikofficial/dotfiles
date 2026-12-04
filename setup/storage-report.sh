#!/usr/bin/env bash
set -euo pipefail
home="${HOME:?HOME must be set}"
roots=(
  /var/cache/pacman/pkg
  "$home/.cache/yay"
  "$home/.cache/pnpm"
  "$home/.cache/uv"
  "$home/.gradle/caches"
  "$home/.local/share/containers"
  "$home/.docker"
  "$home/.cache/Google"
  "$home/Android/Sdk"
  "$home/.local/opt"
  "$home/llama-models"
  "$home/.local/share/opencode"
)
printf '%-12s %s\n' SIZE PATH
for path in "${roots[@]}"; do
  [[ -e "$path" ]] || continue
  du -sh -- "$path" 2>/dev/null || true
done
if command -v docker >/dev/null 2>&1; then
  printf '\nDocker daemon storage (read-only):\n'
  docker system df 2>&1 || printf '  daemon is unavailable; skipped\n'
fi
printf '\nMaintenance commands (run only when wanted):\n'
printf '  yay -Sc                 review and prune package caches\n'
printf '  pnpm store prune        prune unused pnpm store entries\n'
printf '  uv cache prune          prune uv cache\n'
printf '  ./setup/maintenance.sh aur|gradle|pnpm|uv|docker\n'
printf '  docker image prune      remove dangling images only\n'
printf '  ./setup/maintenance.sh old-ai-runtimes  list runtime candidates for manual review\n'
printf 'No databases, sessions, credentials, SDKs, model weights, or volumes are selected.\n'
