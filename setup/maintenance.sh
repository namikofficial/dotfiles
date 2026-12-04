#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  gradle) exec gradle --stop && exec gradle cleanBuildCache ;;
  old-ai-runtimes)
    printf 'Review old runtimes under %s/.local/opt and %s/.cache first.\n' "$HOME" "$HOME"
    printf 'No runtime was removed; choose exact paths explicitly.\n'
    ;;
  *)
    printf 'Usage: %s gradle|old-ai-runtimes\n' "$0" >&2
    exit 64
    ;;
esac
