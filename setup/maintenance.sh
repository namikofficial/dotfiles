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
    printf 'AI runtime candidate directories (review manually; nothing is removed):\n'
    for root in "$HOME/.local/opt" "$HOME/.cache"; do
      [[ -d "$root" ]] || continue
      while IFS= read -r -d '' path; do
        case "$(basename "$path")" in
          *llama* | *ollama* | *kobold* | *lmstudio* | *local-ai* | *gpt4all*)
            du -sh -- "$path" 2>/dev/null || true
            ;;
        esac
      done < <(find "$root" -mindepth 1 -maxdepth 2 -type d -print0)
    done
    printf 'Sessions, credentials, model weights, and active runtimes are never selected.\n'
    ;;
  *)
    printf 'Usage: %s aur|gradle|pnpm|uv|docker|old-ai-runtimes\n' "$0" >&2
    exit 64
    ;;
esac
