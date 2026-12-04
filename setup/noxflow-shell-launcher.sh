#!/usr/bin/env bash
set -euo pipefail

if ! command -v quickshell >/dev/null 2>&1; then
  echo "quickshell is required to start NoxFlow" >&2
  exit 127
fi

NOXFLOW_DOTFILES_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
export NOXFLOW_DOTFILES_ROOT
exec quickshell --no-duplicate --path "${XDG_CONFIG_HOME:-$HOME/.config}/noxflow/shell"
