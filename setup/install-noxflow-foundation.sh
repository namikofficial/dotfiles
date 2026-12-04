#!/usr/bin/env bash
# Compatibility entrypoint. The shared bootstrap is the sole owner of the
# NoxFlow binary, unit, launcher, and QML installation paths.
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$repo_dir/setup/bootstrap.sh" \
  --noxflow-only --install-noxflow --no-ssh-config \
  --no-zsh-plugins --no-tmux-plugins --no-local-ai "$@"
