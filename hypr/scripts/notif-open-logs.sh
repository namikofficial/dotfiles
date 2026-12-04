#!/usr/bin/env bash
set -euo pipefail

script_path="$(readlink -f "${BASH_SOURCE[0]}")"
dotfiles_root="$(cd "$(dirname "$script_path")/../.." && pwd)"

if [ -x "$HOME/.config/hypr/scripts/logs-workspace.sh" ]; then
  "$HOME/.config/hypr/scripts/logs-workspace.sh" open
  exit 0
fi

if command -v kitty >/dev/null 2>&1; then
  kitty -e /usr/bin/zsh -lic "cd '$dotfiles_root/logs' && ls -lah && echo && read -r -p 'Press enter to close'"
fi
