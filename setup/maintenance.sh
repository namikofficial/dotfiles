#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  aur)
    command -v yay >/dev/null 2>&1 || {
      echo "yay is required" >&2
      exit 1
    }
    exec yay -Sc
    ;;
  gradle)
    command -v gradle >/dev/null 2>&1 || {
      echo "gradle is required" >&2
      exit 1
    }
    gradle --stop
    exec gradle cleanBuildCache
    ;;
  pnpm)
    command -v pnpm >/dev/null 2>&1 || {
      echo "pnpm is required" >&2
      exit 1
    }
    exec pnpm store prune
    ;;
  uv)
    command -v uv >/dev/null 2>&1 || {
      echo "uv is required" >&2
      exit 1
    }
    exec uv cache prune
    ;;
  docker)
    command -v docker >/dev/null 2>&1 || {
      echo "docker is required" >&2
      exit 1
    }
    exec docker image prune
    ;;
  old-ai-runtimes)
    printf 'Review old runtimes under %s/.local/opt and %s/.cache first.\n' "$HOME" "$HOME"
    printf 'No runtime was removed; choose exact paths explicitly.\n'
    ;;
  *)
    printf 'Usage: %s aur|gradle|pnpm|uv|docker|old-ai-runtimes\n' "$0" >&2
    exit 64
    ;;
esac
