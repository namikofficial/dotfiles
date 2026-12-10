#!/usr/bin/env bash
set -euo pipefail

root="${NOX_BROWSER_BRIDGE_ROOT:-$HOME/Documents/code/nox-browser-bridge}"
cli="$root/dist/server/cli.js"

if [ ! -f "$cli" ]; then
  printf 'nox-browser-bridge is not built: %s missing\n' "$cli" >&2
  exit 127
fi

# Default to the compact schema profile; set NOX_BRIDGE_TOOL_PROFILE=full for
# the advanced toolset.
export NOX_BRIDGE_TOOL_PROFILE="${NOX_BRIDGE_TOOL_PROFILE:-core}"
exec node "$cli" "$@"
