#!/usr/bin/env bash
# Compatibility entrypoint. setup/bootstrap.sh owns NoxFlow installation,
# rollback manifests, service links, and optional activation.
set -euo pipefail
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec "$repo_dir/setup/bootstrap.sh" \
  --noxflow-only --install-noxflow --start-noxflow --no-ssh-config \
  --no-zsh-plugins --no-tmux-plugins --no-local-ai "$@"
