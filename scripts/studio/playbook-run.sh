#!/usr/bin/env bash
set -euo pipefail

playbook="${1:?usage: playbook-run.sh <playbook>}"
bridge_dir="${NOX_BROWSER_BRIDGE_DIR:-$HOME/Documents/code/nox-browser-bridge}"
config_path="${NOX_BRIDGE_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/nox-browser-bridge/config.json}"

bridge_reachable() {
  python3 - "$config_path" <<'PY'
import json
import os
import socket
import sys
from pathlib import Path

config_path = Path(sys.argv[1]).expanduser()
try:
    config = json.loads(config_path.read_text(encoding="utf-8"))
except (OSError, ValueError):
    sys.exit(1)
if not isinstance(config, dict):
    sys.exit(1)
socket_path = config.get("agentSocketPath") or config.get("socketPath")
if not isinstance(socket_path, str) or not socket_path:
    sys.exit(1)
try:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(1.0)
        client.connect(os.path.expanduser(socket_path))
except OSError:
    sys.exit(1)
PY
}

notify_offline() {
  if command -v notify-send >/dev/null 2>&1; then
    notify-send --app-name=NoxFlow --urgency=low --expire-time=4000 \
      "Playbook deferred" "Nox Browser Bridge is offline; ${playbook} will run later." \
      >/dev/null 2>&1 || true
  fi
}

if ! bridge_reachable; then
  printf 'Playbook %s skipped: Nox Browser Bridge is offline.\n' "$playbook"
  notify_offline
  exit 0
fi

if [[ ! -f "$bridge_dir/dist/server/ctl.js" ]]; then
  printf 'Playbook %s skipped: Nox Browser Bridge build is missing at %s.\n' \
    "$playbook" "$bridge_dir/dist/server/ctl.js"
  notify_offline
  exit 0
fi

cd "$bridge_dir"
exec node dist/server/ctl.js playbook run "$playbook"
